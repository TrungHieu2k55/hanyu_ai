import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/exam/hsk3/exam.dart';
import 'package:doanchuyennganh2/features/exam/hsk3/progress_sync.dart';

void main() {
  test(
    'legacy import, offline retry, device handoff, scoring and owner guard',
    () async {
      final server = <String, Json>{};
      bool online = true;
      String user = 'alice';
      final client = MockClient((req) async {
        expect(req.url.path, '/v1/hsk-progress');
        if (!online) throw http.ClientException('offline');
        if (req.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'attempts': server.values.toList()})),
            200,
          );
        }
        final row = jsonDecode(utf8.decode(req.bodyBytes)) as Json;
        server[row['attempt_id']] = row;
        return http.Response.bytes(req.bodyBytes, 200);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://example.test'),
        client: client,
        accessToken: () => user,
        refreshToken: (_) async => null,
      );
      Future<HskProgress> boot(Map<String, Object> initial) async {
        SharedPreferences.setMockInitialValues(initial);
        final prefs = await SharedPreferences.getInstance();
        return HskProgress(prefs, api, user, () => user, () {})..load();
      }

      final a = Attempt(6, false, 3000, 87)..index = 3;
      a.answers[2] = a.items[2].key;
      final device = await boot({
        'hanyu.hsk3.v1.alice': jsonEncode([a.json()]),
      });
      await device.sync(pull: true);
      expect(server.length, 1);
      final another = await boot({});
      await another.sync(pull: true);
      final resumed = another.attempts().single;
      expect(resumed.index, 3);
      expect(resumed.credit(2), 1);
      online = false;
      resumed.index = 15;
      await another.save(resumed);
      await another.sync();
      expect(another.offline, true);
      online = true;
      await another.sync();
      await device.sync(pull: true);
      expect(device.attempts().single.index, 15);
      final done = device.attempts().single..end = 13000;
      done.marks['80'] = 80;
      done.feedback['80'] = 'Nhận xét';
      await device.save(done);
      await device.sync();
      await another.sync(pull: true);
      expect(another.attempts().single.end, 13000);
      expect(another.attempts().single.feedback['80'], 'Nhận xét');
      user = 'other';
      await another.save(done, discard: true);
      await another.sync();
      expect(another.dirty, isNotEmpty);
      expect(server.values.single['state']['discarded'], isNull);
      device.flush();
      another.flush();
    },
  );
}
