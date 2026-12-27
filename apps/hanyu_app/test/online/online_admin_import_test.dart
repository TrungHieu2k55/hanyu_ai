import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/exam_audio_batch.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Picker extends FileSelectorPlatform {
  _Picker(this.files);
  final List<XFile> files;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => files.first;

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => files;
}

XFile _file(String name, String text) => XFile.fromData(
  Uint8List.fromList(utf8.encode(text)),
  name: name,
  path: name,
);

void _pick(List<XFile> files) {
  final original = FileSelectorPlatform.instance;
  addTearDown(() => FileSelectorPlatform.instance = original);
  FileSelectorPlatform.instance = _Picker(files);
}

LearnerApi _api(Future<http.Response> Function(http.Request) handler) {
  final client = MockClient(handler);
  addTearDown(client.close);
  return LearnerApi(
    origin: Uri.parse('https://example.test'),
    client: client,
    accessToken: () => 'token',
    refreshToken: (_) async => null,
  );
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

extension on WidgetTester {
  Future<void> go(Finder element) async {
    await ensureVisible(element);
    await pumpAndSettle();
    await tap(element);
    await pumpAndSettle();
  }
}

void main() {
  for (final width in [390.0, 1366.0]) {
    testWidgets('Excel to drafts in two presses at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      _pick([
        _file(
          'tu-moi.csv',
          'Hán tự,Pinyin,Nghĩa\n安排,ānpái,sắp xếp\n好,hao,tốt\n',
        ),
      ]);
      Json batch(String status, int version) => {
        'id': 'batch',
        'status': status,
        'mapping_version': version,
        'validated_hash': status == 'validated' ? 'hash' : null,
        'total_rows': 2,
        'valid_rows': 2,
        'invalid_rows': status == 'invalid' ? 1 : 0,
        'inserted_rows': 2,
        'updated_rows': 0,
      };
      final calls = <String>[];
      final keys = <String>[];
      var uploads = '';
      var validations = 0;
      var opened = false;
      final api = _api((request) async {
        final path = request.url.path.replaceFirst('/v1/admin/', '');
        calls.add('${request.method} $path');
        if (request.method != 'GET') {
          keys.add('$path ${request.headers['Idempotency-Key']}');
        }
        switch (path) {
          case 'media':
            uploads = utf8.decode(request.bodyBytes, allowMalformed: true);
            return _json({'media_id': 'media'});
          case 'imports':
            return _json(batch('uploaded', 1), 201);
          case 'imports/batch/mapping':
            expect(jsonDecode(request.body)['expected_mapping_version'], 1);
            return _json(batch('mapped', 2));
          case 'imports/batch/validate':
            validations++;
            if (validations == 1) return http.Response('{}', 503);
            return _json(batch(validations == 2 ? 'invalid' : 'validated', 2));
          case 'imports/batch/source':
            return _json({
              'batch': batch('invalid', 2),
              'errors': [
                {
                  'line_number': 3,
                  'messages': ['Nguồn đã gắn với mục từ khác.'],
                },
              ],
            });
          case 'imports/batch/confirm':
            expect(jsonDecode(request.body)['validated_hash'], 'hash');
            return _json(batch('completed', 2));
        }
        throw StateError(path);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineAdminImport(
                api: api,
                openDrafts: () => opened = true,
              ),
            ),
          ),
        ),
      );
      await tester.go(find.text('Chọn file Excel'));
      expect(find.text('2 từ, 1 dòng cần sửa.'), findsOneWidget);
      expect(find.textContaining('chưa có dấu thanh'), findsOneWidget);
      expect(find.text('Dòng 2'), findsNothing);
      final check = find.widgetWithText(FilledButton, 'Kiểm tra 2 từ');
      expect(tester.widget<FilledButton>(check).onPressed, isNull);

      await tester.go(find.text('Sửa'));
      await tester.enterText(find.widgetWithText(TextField, 'Pinyin'), 'hao3');
      await tester.go(find.text('Lưu dòng'));
      expect(find.text('2 từ.'), findsOneWidget);
      expect(find.text('Dòng 2'), findsOneWidget);
      expect(calls, isEmpty);

      await tester.go(check);
      expect(uploads, contains('word:安排:an1pai2'));
      expect(uploads, contains('Hanyu AI biên soạn'));
      expect(uploads, contains('hǎo'));
      // The failed step is tried again alone, with the key it had.
      await tester.go(find.textContaining('Thử lại'));
      expect(calls.where((call) => call == 'POST media'), hasLength(1));
      expect(
        keys.where((key) => key.startsWith('imports/batch/validate')).toSet(),
        hasLength(1),
      );
      expect(keys.map((key) => key.split(' ').last).toSet(), hasLength(4));
      expect(find.text('Nguồn đã gắn với mục từ khác.'), findsOneWidget);
      expect(find.text('Dòng 3'), findsOneWidget);
      expect(find.text('Dòng 2'), findsNothing);

      await tester.go(find.text('Sửa'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Nghĩa tiếng Việt'),
        'tốt, khỏe',
      );
      await tester.go(find.text('Lưu dòng'));
      await tester.go(check);
      expect(uploads, contains('tốt, khỏe'));
      expect(find.text('2 từ đã kiểm tra, không có lỗi.'), findsOneWidget);
      await tester.go(find.text('Lưu 2 từ thành bản nháp'));
      await tester.go(find.byType(FilledButton).last);
      expect(
        find.text('Đã lưu bản nháp: 2 từ mới, 0 từ cập nhật.'),
        findsOneWidget,
      );
      await tester.go(find.text('Xem từ vựng bản nháp'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('resume 1000 records, show bad line, fix draft at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      const batch = {
        'id': 'ed08376f-4cb5-4eb3-9fe1-a819612a3fcc',
        'status': 'invalid',
        'mapping_version': 2,
        'valid_rows': 999,
        'invalid_rows': 1,
        'total_rows': 1000,
      };
      var attempts = 0;
      final api = _api((request) async {
        expect(request.method, 'GET');
        if (request.url.path.endsWith('/imports')) {
          attempts++;
          if (attempts == 1) return http.Response('{}', 503);
          return _json({
            'items': [batch],
          });
        }
        expect(request.url.path, '/v1/admin/imports/${batch['id']}/source');
        return _json({
          'batch': batch,
          // Headers from before the template, matched by the saved mapping.
          'columns': ['han', 'reading', 'display', 'meaning', 'code'],
          'mapping': {
            'han': 'hanzi',
            'reading': 'reading_key',
            'display': 'pinyin_display',
            'meaning': 'vietnamese',
            'code': 'source_external_id',
          },
          'rows': [
            for (var i = 0; i < 1000; i++) ['词', 'ci2', 'cí', 'từ $i', 'w$i'],
          ],
          'errors': [
            {
              'line_number': 1001,
              'messages': ['Nguồn cùng phiên bản có nội dung khác.'],
            },
          ],
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: OnlineAdminImport(api: api)),
          ),
        ),
      );
      await tester.go(find.text('Tiếp tục đợt nhập'));
      await tester.go(find.text('Thử lại'));
      expect(find.textContaining('ed08376f'), findsNothing);
      await tester.go(find.text('Có dòng cần sửa'));
      expect(find.text('1000 từ, 1 dòng cần sửa.'), findsOneWidget);
      expect(find.text('Dòng 1001'), findsOneWidget);
      expect(find.text('Dòng 2'), findsNothing);
      expect(find.textContaining('nội dung khác'), findsOneWidget);
      await tester.go(find.byType(FilterChip));
      expect(find.text('Dòng 2'), findsOneWidget);
      expect(find.text('Trang 1 / 100'), findsOneWidget);
      await tester.go(find.byType(FilterChip));
      await tester.go(find.text('Sửa'));
      await tester.go(find.text('Bỏ dòng này'));
      expect(find.text('999 từ.'), findsOneWidget);
      expect(find.text('Kiểm tra 999 từ'), findsOneWidget);
      expect(attempts, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Several audio files find their questions at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      _pick([
        _file('cau-2.mp3', 'two'),
        _file('cau-1.mp3', 'one'),
        _file('nhac-nen.mp3', 'music'),
      ]);
      final sent = <String>[];
      var fail = true;
      final api = _api((request) async {
        final body = utf8.decode(request.bodyBytes, allowMalformed: true);
        final name = RegExp('filename="([^"]+)"').firstMatch(body)![1]!;
        sent.add(name);
        if (name == 'cau-2.mp3' && fail) {
          fail = false;
          return http.Response('{}', 503);
        }
        return _json({'media_id': 'id-$name'});
      });
      Map<int, String>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showExamAudioBatch(
                context,
                api: api,
                listening: [
                  for (final (number, audio) in [(1, 'old'), (2, null)])
                    {
                      'position': number,
                      'prompt': 'Câu hỏi $number',
                      'audio_media_id': audio,
                    },
                ],
              ),
              child: const Text('Mở'),
            ),
          ),
        ),
      );
      await tester.go(find.text('Mở'));
      expect(find.text('1. Câu hỏi 1', findRichText: true), findsNothing);
      expect(find.text('Câu 1. Câu hỏi 1'), findsOneWidget);
      expect(find.text('Không dùng file này'), findsOneWidget);
      expect(find.textContaining('1 câu đã có audio'), findsOneWidget);
      await tester.go(find.text('Gắn 2 audio'));
      expect(result, isNull);
      expect(find.textContaining('cau-2.mp3: '), findsOneWidget);
      await tester.go(find.textContaining('Thử lại'));
      expect(sent, ['cau-1.mp3', 'cau-2.mp3', 'cau-2.mp3']);
      expect(result, {1: 'id-cau-1.mp3', 2: 'id-cau-2.mp3'});
      expect(tester.takeException(), isNull);
    });
  }
}
