import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_illustration_field.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _SampleImage extends XFile {
  _SampleImage(this.testName) : super('fixture.png');

  final String testName;

  @override
  String get name => testName;

  @override
  Future<int> length() async => 2;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([1, 2]);
}

void main() {
  for (final width in [390.0, 768.0, 1366.0]) {
    testWidgets('Editor uploads, describes and removes an image at $width', (
      tester,
    ) async {
      Json? image;
      var uploads = 0;
      var previews = 0;
      final longName = List.filled(18, 'ten-anh-hoc-lieu').join('-') + '.png';
      final file = _SampleImage(longName);
      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path == '/v1/admin/learning-images') {
          uploads++;
          expect(request.headers['idempotency-key'], isNotEmpty);
          expect(
            request.headers['content-type'],
            startsWith('multipart/form-data'),
          );
          return http.Response(
            jsonEncode({'media_id': 'sample', 'width': 16, 'height': 16}),
            200,
          );
        }
        if (request.method == 'GET' &&
            path == '/v1/admin/learning-images/sample') {
          previews++;
          return http.Response(
            jsonEncode({
              'code': 'NOT_FOUND',
              'message': 'Preview unavailable.',
            }),
            404,
          );
        }
        fail('Unexpected request $path');
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.binding.setSurfaceSize(Size(width, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, update) => AdminIllustrationField(
                  api: api,
                  value: image,
                  pickImage: () async => file,
                  onChanged: (value) => update(() => image = value),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.byType(OutlinedButton), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(longName), findsOneWidget);
      final upload = find.text('Tải ảnh lên');
      expect(
        tester.getTopLeft(upload).dy,
        greaterThan(tester.getBottomLeft(find.text(longName)).dy),
      );
      await tap(upload);
      expect(uploads, 1);
      expect(previews, 1);
      await tap(find.text('Tải lại ảnh'));
      expect(previews, 2);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'Một chiếc ô màu đỏ');
      await tester.enterText(fields.last, 'Ảnh biên soạn nội bộ');
      expect(image?['alt'], 'Một chiếc ô màu đỏ');
      expect(image?['source'], 'Ảnh biên soạn nội bộ');
      await tap(find.text('Gỡ ảnh'));
      await tap(find.text('Hủy'));
      expect(image?['media_id'], 'sample');
      await tap(find.text('Gỡ ảnh'));
      await tap(find.text('Xác nhận'));
      expect(image, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
