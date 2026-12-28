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

  final _inflightReads = <(String, Uri), Future<Json>>{};

  // Only small, read-only tab summaries can survive a quick switch. Explicit
  // reads (including retry), writes and credential changes always take priority.
  final _tabReads = <String, ({String token, Json data, DateTime until})>{};

  // Reads started before the screen that needs them; each is used once.
  final _earlyReads = <(String, Uri), ({Future<Json> data, DateTime until})>{};

  /// Starts reads for a screen that is about to open.
  void prefetch(Iterable<String> paths) {
    final token = accessToken();
    if (token == null) return;
    for (final path in paths) {
      final data = get(path);
      _earlyReads[(token, origin.replace(path: path))] = (
        data: data,
        until: DateTime.now().add(const Duration(seconds: 10)),
      );
      // The screen asks again if this fails, and reports that error itself.
      data.ignore();
    }
  }

  Future<Json> get(
    String path, {
    Map<String, String>? query,
    bool reuseTab = false,
  }) {
    final uri = origin.replace(
      path: path,
      queryParameters: query == null
          ? null
          : Map.fromEntries(
              query.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
            ),
    );
    final token = accessToken();
    if (token == null) {
      _tabReads.clear();
      return _request(() => http.Request('GET', uri));
    }
    final key = (token, uri);
    final early = _earlyReads.remove(key);
    if (early != null && DateTime.now().isBefore(early.until)) {
      return early.data.then(
        _copy,
        onError: (_) => get(path, query: query, reuseTab: reuseTab),
      );
    }
    final existing = _inflightReads[key];
    if (existing != null) return existing.then(_copy);
    final tab =
        query == null &&
        (path == '/v1/dashboard' || path == '/v1/reviews/queue');
    if (tab) {
      final last = _tabReads[path];
      if (reuseTab &&
          last != null &&
          last.token == token &&
          DateTime.now().isBefore(last.until)) {
        return Future.value(_copy(last.data));
      }
      _tabReads.remove(path);
    }
    late final Future<Json> request;
    request = _request(() => http.Request('GET', uri), readToken: token)
        .then((data) {
          if (tab &&
              reuseTab &&
              identical(_inflightReads[key], request) &&
              accessToken() == token) {
            final now = DateTime.now();
            // The dashboard rolls over at midnight in Vietnam.
            final local = now.toUtc().add(const Duration(hours: 7));
            final midnight = DateTime.utc(
              local.year,
              local.month,
              local.day + 1,
            ).subtract(const Duration(hours: 7));
            final limit = now.add(const Duration(seconds: 12));
            _tabReads[path] = (
              token: token,
              data: data,
              until: limit.isBefore(midnight) ? limit : midnight,
            );
          }
          return data;
        })
        .whenComplete(() {
          if (identical(_inflightReads[key], request)) {
            _inflightReads.remove(key);
          }
        });
    _inflightReads[key] = request;
    return request.then(_copy);
  }

  // JSON trees only contain maps, lists and immutable scalar values.
  Json _copy(Json data) =>
      data.map((key, value) => MapEntry(key, _copyValue(value)));

  Object? _copyValue(Object? value) => switch (value) {
    Json object => _copy(object),
    List list => list.map(_copyValue).toList(),
    _ => value,
  };

  void _invalidateReads() {
    _inflightReads.clear();
    _tabReads.clear();
    _earlyReads.clear();
  }

  Future<Json> _mutate(
    http.BaseRequest Function() build, {
    required String key,
  }) {
    _invalidateReads();
    return _request(build, key: key).whenComplete(_invalidateReads);
  }

  Future<Json> write(
    String path,
    String key,
    Json body, {
    String method = 'POST',
  }) => _mutate(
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
  }) => _mutate(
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
  }) => _mutate(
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
    String? readToken,
  }) async {
    final token = receipt ?? readToken ?? accessToken();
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
