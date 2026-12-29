import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_exam_fields.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Picker extends FileSelectorPlatform {
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile.fromData(
    Uint8List.fromList([1, 2, 3]),
    name: 'cau-1.mp3',
    path: 'cau-1.mp3',
  );
}

void main() {
  const oldId = '11111111-1111-4111-8111-111111111111';
  const newId = '22222222-2222-4222-8222-222222222222';
  for (final action in ['attach', 'keep', 'remove', 'replace', 'failure']) {
    testWidgets('Question audio: $action without entering a UUID', (
      tester,
    ) async {
      final original = FileSelectorPlatform.instance;
      addTearDown(() => FileSelectorPlatform.instance = original);
      FileSelectorPlatform.instance = _Picker();
      final response = Completer<http.Response>();
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add(request.url.path);
        return response.future;
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      Json? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await showAdminQuestionEditor(
                    context,
                    api: api,
                    questions: [],
                    question: {
                      'position': 1,
                      'kind': 'listening',
                      'prompt': 'Câu nghe',
                      'options': ['a', 'b', 'c', 'd'],
                      'correct_index': 0,
                      'explanation': 'Giải thích',
                      'audio_media_id': action == 'attach' ? null : oldId,
                    },
                  );
                },
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final f = find.text(label);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap('Mở');
      expect(find.text('Mã audio học liệu'), findsNothing);
      expect(find.textContaining(oldId), findsNothing);
      expect(
        find.text('Nghe thử audio'),
        action == 'attach' ? findsNothing : findsOneWidget,
      );
      if (action == 'remove') {
        await tap('Gỡ audio khỏi câu');
        expect(find.text('Nghe thử audio'), findsNothing);
      } else if (action != 'keep') {
        await tap(action == 'attach' ? 'Chọn audio' : 'Thay audio');
        expect(requests, ['/v1/admin/media']);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Áp dụng vào bản soạn'),
              )
              .onPressed,
          isNull,
        );
        response.complete(
          action == 'failure'
              ? http.Response('{}', 500)
              : http.Response(jsonEncode({'media_id': newId}), 200),
        );
        await tester.pumpAndSettle();
        expect(find.text('Nghe thử audio'), findsOneWidget);
        expect(find.textContaining(newId), findsNothing);
        if (action != 'failure') expect(find.text('cau-1.mp3'), findsOneWidget);
      }
      await tap('Áp dụng vào bản soạn');
      expect(saved!['audio_media_id'], switch (action) {
        'remove' => null,
        'keep' || 'failure' => oldId,
        _ => newId,
      });
    });
  }
}
