import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<String> sent;
  late int failures;
  late String token;
  late LearnerApi api;

  setUp(() {
    sent = [];
    failures = 0;
    token = 'first';
    final client = MockClient((request) async {
      sent.add('${request.method} ${request.url.path}');
      if (failures > 0) {
        failures--;
        return http.Response('{"code":"DOWN","message":"x"}', 503);
      }
      return http.Response(jsonEncode({'n': sent.length}), 200);
    });
    addTearDown(client.close);
    api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => token,
      refreshToken: (_) async => null,
    );
  });

  test('a prefetched read is used once, then asked again', () async {
    api.prefetch(['/v1/dashboard']);
    await pumpEventQueue();
    expect(await api.get('/v1/dashboard', reuseTab: true), {'n': 1});
    expect(sent.length, 1);
    expect(await api.get('/v1/dashboard'), {'n': 2});
  });

  test('a screen that opens early shares the request', () async {
    api.prefetch(['/v1/study/today']);
    expect(await api.get('/v1/study/today'), {'n': 1});
    expect(sent.length, 1);
  });

  test('a failed prefetch is retried by the screen', () async {
    failures = 1;
    api.prefetch(['/v1/study/today']);
    await pumpEventQueue();
    expect(await api.get('/v1/study/today'), {'n': 2});
  });

  test('another account or a write never sees prefetched data', () async {
    api.prefetch(['/v1/study/today']);
    await pumpEventQueue();
    token = 'second';
    expect(await api.get('/v1/study/today'), {'n': 2});
    api.prefetch(['/v1/dashboard']);
    await pumpEventQueue();
    await api.write('/v1/me', 'key', {});
    expect(await api.get('/v1/dashboard'), {'n': 5});
  });
}
