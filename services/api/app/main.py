import logging
import os
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from starlette.exceptions import HTTPException
from starlette.middleware.cors import CORSMiddleware
from starlette.requests import ClientDisconnect

from app.core.auth import SupabaseJwtVerifier, authenticate, authorize
from app.backend import PostgresBackend, postgres_backend_from_env
from app.infrastructure.health import dev_checks, ready
from app.core.contract import CONTRACT, parse_call, validator
from app.features.accounts.deletions import receipt_token
from app.core.errors import ApiError, error_response, invalid_input, request_id
from app.core.ports import Backend, Identity, Result, TokenVerifier, recorded_access

logger = logging.getLogger(__name__)


def create_app(
    *,
    verifier: TokenVerifier | None = None,
    backend: Backend | None = None,
) -> FastAPI:
    verifier = (
        verifier if verifier is not None else SupabaseJwtVerifier.from_environment()
    )
    owns_backend = backend is None
    backend = backend if backend is not None else postgres_backend_from_env()

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        if owns_backend and isinstance(backend, PostgresBackend):
            async with backend.db.pooled(min_size=4, max_size=8):
                yield
        else:
            yield

    app = FastAPI(title=CONTRACT["info"]["title"], version="1.0.0", redoc_url=None, lifespan=lifespan)

    origins = [
        origin.strip()
        for origin in os.getenv("HANYU_CORS_ORIGINS", "").split(",")
        if origin.strip()
    ]
    if "*" in origins:
        raise ValueError("HANYU_CORS_ORIGINS must explicitly list allowed origins")
    if origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=origins,
            allow_methods=["GET", "POST", "PATCH", "PUT", "DELETE"],
            allow_headers=["Authorization", "Idempotency-Key", "Content-Type"],
            expose_headers=[
                "X-Request-ID",
                "X-Schema-Version",
                "Idempotency-Replayed",
                "Retry-After",
            ],
            # Browsers otherwise repeat the preflight request every ten minutes.
            max_age=7200,
        )

    @app.middleware("http")
    async def apply_response_headers(request: Request, call_next):
        key = request_id(request)
        try:
            response = await call_next(request)
        except ClientDisconnect:
            response = error_response(request, invalid_input())
        except Exception:  # noqa: BLE001 - HTTP boundary protects error details.
            logger.error("request_id=%s code=INTERNAL_ERROR", key)
            response = error_response(request, internal_error())
        response.headers["X-Request-ID"] = key
        response.headers["X-Schema-Version"] = "1"
        response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(ApiError)
    async def api_error(request: Request, error: ApiError) -> JSONResponse:
        return error_response(request, error)

    @app.exception_handler(RequestValidationError)
    async def validation_error(
        request: Request, _: RequestValidationError
    ) -> JSONResponse:
        return error_response(request, invalid_input())

    @app.exception_handler(HTTPException)
    async def http_error(request: Request, error: HTTPException) -> JSONResponse:
        code = "NOT_FOUND" if error.status_code == 404 else "INVALID_INPUT"
        return error_response(
            request,
            ApiError(error.status_code, code, "Đường dẫn hoặc thao tác không hợp lệ."),
        )

    def schema() -> dict:
        return CONTRACT

    app.openapi = schema

    async def read(
        request: Request, operation: dict[str, Any], identity: Identity
    ) -> Result:
        """Run a GET whose handler checks access in the transaction it reads in.

        Checking before the handler as well doubled the database round trips. A
        handler that did not pass the check for this scope gets it here, before
        its result or its error leaves the server.
        """
        failure = result = None
        with recorded_access() as passed:
            try:
                call = await parse_call(request, operation, identity)
                result = await backend.execute(call)
            except ApiError as error:
                if error.status >= 500:
                    raise
                failure = error
        scope = operation["x-access"]
        if (identity, scope) not in passed:
            await authorize(identity, backend, scope)
        if failure is not None:
            raise failure
        return result

    def endpoint(operation: dict[str, Any], method: str):
        scope = operation["x-access"]
        response_schemas = {
            int(status): validator(schema)
            for status, response in operation["responses"].items()
            if status.startswith("2")
            if (
                schema := response.get("content", {})
                .get("application/json", {})
                .get("schema")
            )
        }

        async def run(request: Request) -> Response:
            if operation["operationId"] == "health":
                details = {}
                if isinstance(backend, PostgresBackend):
                    checks = await backend.health.checks()
                    checks["jwt"] = "configured" if verifier.configured else "missing"
                    if getattr(app.state, "dev_health", False):
                        checks.update(dev_checks())
                        checks.update(getattr(app.state, "dev_failures", {}))
                        details["checks"] = checks
                    healthy = ready(checks)
                else:
                    healthy = verifier.configured and await backend.healthy()
                return JSONResponse(
                    {"status": "ok" if healthy else "degraded", "api_version": "1", **details},
                    headers={"Cache-Control": "no-store"},
                )

            name = operation["operationId"]
            identity = None
            key = None
            if scope == "receipt":
                token = receipt_token(request.headers.getlist("authorization"))
                result = await backend.deletion_status(token)
            elif (
                method == "get"
                and isinstance(backend, PostgresBackend)
                and name not in {"getMe", "currentPolicies"}
            ):
                identity = await authenticate(request, verifier)
                result = await read(request, operation, identity)
            else:
                identity = await authenticate(request, verifier)
                access = await authorize(
                    identity,
                    backend,
                    scope,
                    allow_unprovisioned=name in {"currentPolicies", "bootstrapMe"},
                )
                call = await parse_call(request, operation, identity)
                key = call.idempotency_key
                # GET /me needs exactly the profile already obtained while
                # authorizing this request. Still validate its schema and owner below.
                if name == "getMe" and access.profile is not None:
                    result = Result(200, access.profile)
                else:
                    result = await backend.execute(call)
            if (
                result.status == 204
                and "204" in operation["responses"]
                and result.body is None
            ):
                response = Response(status_code=204)
            elif (
                (output := response_schemas.get(result.status))
                and result.body is not None
                and output.is_valid(result.body)
                and (
                    name not in {"getMe", "bootstrapMe", "updateMe", "updateAvatar"}
                    or (
                        identity is not None
                        and result.body.get("id") == str(identity.user_id)
                    )
                )
            ):
                response = JSONResponse(result.body, status_code=result.status)
            else:
                logger.error(
                    "request_id=%s code=INVALID_BACKEND_RESPONSE", request_id(request)
                )
                raise internal_error()
            if result.replayed and key is not None:
                response.headers["Idempotency-Replayed"] = "true"
            return response

        return run

    for path, operations in CONTRACT["paths"].items():
        for method, operation in operations.items():
            app.add_api_route(
                path,
                endpoint(operation, method),
                methods=[method.upper()],
                name=operation["operationId"],
            )
    return app


def internal_error() -> ApiError:
    return ApiError(500, "INTERNAL_ERROR", "Máy chủ chưa hoàn tất thao tác.")


app = create_app()
