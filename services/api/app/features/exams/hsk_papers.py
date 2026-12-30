"""Supabase-backed practice papers, submissions and per-user resume state."""
from uuid import uuid4
from psycopg.types.json import Jsonb

from app.core.errors import ApiError, invalid_input, missing
from app.core.ports import Result
from app.infrastructure.operations import fingerprint, lock_owner
from app.infrastructure.postgres import many, one

PARTS = [
    [[5, 5, 5, 5], [5, 5, 5, 5]],
    [[5, 10, 10], [5, 5, 10, 5], [5, 5]],
    [[10, 10, 10], [10, 10, 10], [5, 5]],
    [[14, 18], [10, 15, 7], [5, 1]],
    [[19, 16], [10, 10, 15], [1, 1]],
    [[8, 20, 12], [10, 10, 20], [1, 1]],
]
MINIMUM = [[], [0]*10, [0]*5+[1]*5, [1]*5+[80], [100, 200], [150, 300]]


def check_paper(body):
    level = body["level"] - 1
    parts = [[10], [10]] if body["quick"] else PARTS[level]
    layout = [(s, p) for s, sizes in enumerate(parts)
              for p, n in enumerate(sizes, 1) for _ in range(n)]
    questions = body["items"]
    if not body["title"].strip() or len(questions) != len(layout):
        raise invalid_input()
    seen = set()
    writing = 0
    for i, (q, (s, p)) in enumerate(zip(questions, layout), 1):
        opts = [v.strip() for v in q["options"]]
        identity = (s, q["passage"].strip(), q["prompt"].strip())
        valid = (q["skill"] == s and q["part"] == p and identity[2]
                 and q["key"].strip() and identity not in seen
                 and (s != 0 or identity[1]))
        seen.add(identity)
        if s < 2:
            valid = (valid and 2 <= len(opts) <= 4 and all(opts)
                     and len(set(opts)) == len(opts) and q["key"] in q["options"]
                     and q["minimum"] == 0)
        else:
            valid = valid and not opts and q["minimum"] == MINIMUM[level][writing]
            writing += 1
        if not valid:
            raise ApiError(422, "INVALID_INPUT", f"Kiểm tra câu {i}, phần thi, nội dung trùng và đáp án.")



_META = "id::text AS id,title,level,quick,status,revision"


class HskPapers:
    def __init__(self, db, accounts):
        self.db = db
        self.accounts = accounts

    async def run(self, call):
        op = call.operation
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=op.startswith("admin"))
            if op in ("adminHskList", "hskList"):
                condition = "" if op == "adminHskList" else " WHERE status='published'"
                rows = await many(tx, f"SELECT {_META} FROM app.hsk3_papers" + condition +
                                  " ORDER BY created_at DESC,id")
                return Result(200, {"papers": rows})
            if op == "adminHskRead":
                return Result(200, await self.get(tx, call.path["paper"], True))
            if op == "hskProgress":
                rows = await many(tx, """SELECT attempt_id,changed_ms,state
                    FROM app.hsk3_progress WHERE owner_id=%s
                    ORDER BY changed_ms DESC LIMIT 100""", (owner,))
                return Result(200, {"attempts": rows})
            await lock_owner(tx, owner)
            if op == "hskSave":
                return await self.save(tx, owner, call.body)
            digest = fingerprint(call, op, call.body)
            prior = await one(tx, """SELECT digest,response FROM app.hsk3_requests
                WHERE owner_id=%s AND request_id=%s""", (owner,call.idempotency_key))
            if prior:
                if prior["digest"] != digest:
                    raise ApiError(409,"IDEMPOTENCY_CONFLICT","Khóa thao tác đã dùng.")
                return Result(200,prior["response"],replayed=True)
            result = await self.write(tx, owner, op, call.body)
            await tx.execute("""INSERT INTO app.hsk3_requests(owner_id,request_id,digest,response)
                VALUES (%s,%s,%s,%s)""", (owner,call.idempotency_key,digest,Jsonb(result)))
            return Result(200,result)

    @staticmethod
    async def get(tx, paper, full=False):
        columns = _META + (",items" if full else "")
        row = await one(tx, f"SELECT {columns} FROM app.hsk3_papers WHERE id=%s", (paper,))
        if not row:
            raise missing()
        return row

    async def write(self, tx, owner, op, body):
        if op == "adminHskCreate":
            check_paper(body)
            pid = uuid4()
            await tx.execute("""INSERT INTO app.hsk3_papers(id,title,level,quick,status,revision,items)
               VALUES (%s,%s,%s,%s,'draft',1,%s)""",
               (pid,body["title"].strip(),body["level"],body["quick"],Jsonb(body["items"])))
            return await self.get(tx,pid)
        if op == "adminHskStatus":
            row = await one(tx, f"""UPDATE app.hsk3_papers SET status=%s, revision=revision+1
                WHERE id=%s AND revision=%s AND status=ANY(%s::text[]) RETURNING {_META}""",
                (body["status"],body["id"],body["revision"],
                 ["published"] if body["status"]=="withdrawn" else ["draft","withdrawn"]))
            if not row:
                raise ApiError(409,"VERSION_CONFLICT","Đề đã thay đổi. Hãy tải lại danh sách.")
            return row
        if op == "hskStart":
            paper = await self.get(tx,body["id"],True)
            if paper["status"] != "published":
                raise missing()
            ticket = uuid4()
            await tx.execute("""INSERT INTO app.hsk3_runs(owner_id,ticket,paper_id)
                VALUES (%s,%s,%s)""",(owner,ticket,body["id"]))
            for item in paper["items"]:
                del item["key"]
            return {**paper,"ticket":str(ticket)}
        if op == "hskSubmit":
            run = await one(tx,"""SELECT paper_id,answers FROM app.hsk3_runs
                WHERE owner_id=%s AND ticket=%s""",(owner,body["ticket"]))
            if not run:
                raise missing()
            paper = await self.get(tx,run["paper_id"],True)
            items = paper.pop("items")
            if len(body["answers"]) != len(items):
                raise invalid_input()
            if run["answers"] is not None and run["answers"] != body["answers"]:
                raise ApiError(409,"VERSION_CONFLICT","Lượt này đã nộp trên thiết bị khác.")
            if run["answers"] is None:
                await tx.execute("""UPDATE app.hsk3_runs SET submitted_at=now(),answers=%s
                   WHERE owner_id=%s AND ticket=%s""",(Jsonb(body["answers"]),owner,body["ticket"]))
            return {**paper,"keys":[q["key"] for q in items]}
        raise invalid_input()

    @staticmethod
    async def save(tx, owner, body):
        state = body["state"]
        aid = body["attempt_id"]
        if state != {"discarded": True}:
            level = state["level"]
            n = 20 if state["quick"] else sum(sum(p) for p in PARTS[level-1])
            stages = 1 if state["quick"] else len(PARTS[level-1])
            if (len(state["answers"]) != n or not 0 <= state["index"] < n
                    or not 0 <= state["stage"] < stages
                    or ("snapshot" in state and len(state["snapshot"]) != n)):
                raise invalid_input()
            if state.get("ticket"):
                if aid != state["ticket"] or not await one(tx,
                        "SELECT 1 FROM app.hsk3_runs WHERE owner_id=%s AND ticket=%s",
                        (owner,state["ticket"])):
                    raise missing()
            elif aid != f'{state["start"]}-{state["seed"]}':
                raise invalid_input()
        current = await one(tx,"""SELECT changed_ms,state FROM app.hsk3_progress
            WHERE owner_id=%s AND attempt_id=%s""",(owner,aid))
        if current:
            old = current["state"]
            if (current["changed_ms"] >= body["changed_ms"] or old.get("discarded")
                or (old.get("end") is not None and state.get("end") is None)
                or (old.get("ticket") and old.get("end") and old["snapshot"][0].get("key")
                    and not state.get("snapshot",[{}])[0].get("key"))):
                return Result(200,{"attempt_id":aid,**current})
        await tx.execute("""INSERT INTO app.hsk3_progress(owner_id,attempt_id,state,changed_ms)
            VALUES (%s,%s,%s,%s) ON CONFLICT(owner_id,attempt_id) DO UPDATE
            SET state=excluded.state,changed_ms=excluded.changed_ms,updated_at=now()""",
            (owner,aid,Jsonb(state),body["changed_ms"]))
        return Result(200,body)
