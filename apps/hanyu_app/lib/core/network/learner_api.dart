import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

typedef Json = Map<String, dynamic>;

class LearnerApiError implements Exception {
  const LearnerApiError(this.code, this.message, {this.retryable = false});
  final String code;
  final String message;
  final bool retryable;
}

class LearnerApi {
  LearnerApi({
    required this.origin,
    required this.client,
    required this.accessToken,
    required this.refreshToken,
  });
  final Uri origin;
  final http.Client client;
  final String? Function() accessToken;
  final Future<String?> Function(String rejected) refreshToken;

  Future<Json> get(String path, {Map<String, String>? query}) => _request(
    () =>
        http.Request('GET', origin.replace(path: path, queryParameters: query)),
  );

  Future<Json> write(
    String path,
    String key,
    Json body, {
    String method = 'POST',
  }) => _request(
    () => http.Request(method, origin.replace(path: path))
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..bodyBytes = utf8.encode(jsonEncode(body)),
    key: key,
  );

  Future<Json> change(
    String method,
    String path,
    String key, {
    Map<String, String>? query,
  }) => _request(
    () => http.Request(
      method,
      origin.replace(path: path, queryParameters: query),
    ),
    key: key,
  );

  Future<Json> upload(
    String path,
    String key, {
    required String field,
    required List<int> bytes,
    required String mime,
    required String filename,
    Map<String, String> fields = const {},
  }) => _request(
    () => http.MultipartRequest('POST', origin.replace(path: path))
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          field,
          bytes,
          contentType: MediaType.parse(mime),
          filename: filename,
        ),
      ),
    key: key,
  );

  Future<Json> deletionStatus(String receipt) => _request(
    () => http.Request(
      'GET',
      origin.replace(path: '/v1/account-deletions/status'),
    ),
    receipt: receipt,
  );

  Future<Json> _request(
    http.BaseRequest Function() build, {
    String? key,
    String? receipt,
  }) async {
    final token = receipt ?? accessToken();
    if (token == null) {
      throw const LearnerApiError(
        'UNAUTHORIZED',
        'Phiên đã hết hạn. Hãy đăng nhập lại.',
      );
    }
    try {
      try {
        return await _send(build(), token, key);
      } on LearnerApiError catch (error) {
        if (receipt != null || error.code != 'UNAUTHORIZED') rethrow;
        final refreshed = await refreshToken(token);
        if (refreshed == null || refreshed == token) rethrow;
        return await _send(build(), refreshed, key);
      }
    } on TimeoutException {
      throw const LearnerApiError(
        'TIMEOUT',
        'Máy chủ phản hồi chậm. Hãy thử lại.',
        retryable: true,
      );
    } on http.ClientException {
      throw const LearnerApiError(
        'NETWORK',
        'Chưa kết nối được máy chủ. Kiểm tra mạng rồi thử lại.',
        retryable: true,
      );
    } on FormatException {
      throw const LearnerApiError(
        'INVALID_RESPONSE',
        'Máy chủ trả dữ liệu không hợp lệ.',
      );
    }
  }

  Future<Json> _send(
    http.BaseRequest request,
    String token,
    String? key,
  ) async {
    request
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (key != null) request.headers['Idempotency-Key'] = key;
    final response = await (() async => http.Response.fromStream(
      await client.send(request),
    ))().timeout(const Duration(seconds: 18));
    if (response.statusCode == 204) return {};
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Json) throw const FormatException();
    if (response.statusCode >= 200 && response.statusCode < 300) return decoded;
    throw LearnerApiError(
      decoded['code'] as String? ?? 'HTTP_${response.statusCode}',
      decoded['message'] as String? ?? 'Thao tác chưa hoàn tất.',
      retryable: decoded['retryable'] == true,
    );
  }
}

String onlineError(Object error) => error is LearnerApiError
    ? error.message
    : 'Thao tác chưa hoàn tất. Hãy thử lại.';

List<Json> jsonRows(Json data, [String key = 'items']) =>
    (data[key] as List).cast<Json>();
