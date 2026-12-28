import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final width in [390.0, 768.0, 1366.0]) {
    testWidgets('Admin opens real workspace sections at width $width', (
      tester,
    ) async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        final Json body = switch (request.url.path) {
          '/v1/admin/overview' => {
            'draft': 602,
            'in_review': 0,
            'open_reports': 0,
          },
          '/v1/admin/tests' => {'items': [], 'next_cursor': null},
          _ => throw StateError('Unexpected request path'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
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
      await tester.pumpWidget(MaterialApp(home: OnlineAdminPage(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('602'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final examLink = find.byKey(const ValueKey('queue:tests:draft'));
      await tester.ensureVisible(examLink);
      await tester.tap(examLink);
      await tester.pumpAndSettle();
      expect(requests.last.path, '/v1/admin/tests');
      expect(requests.last.queryParameters['status'], 'draft');
      expect(find.text('Thêm đề thi'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Thêm đề thi'));
      await tester.pumpAndSettle();
      expect(find.text('Tên đề thi'), findsOneWidget);
      expect(find.text('Nguồn đề'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  for (final width in [390.0, 1366.0]) {
    testWidgets(
      'Admin edits, deletes and restores with spaced pagination at $width',
      (tester) async {
        var archived = false;
        final writes = <bool>[];
        Json exam() => {
          'test_id': 'exam',
          'title': 'Đề luyện thử',
          'hsk_level': 2,
          'archived': archived,
          'latest': {'id': 'draft', 'revision': 1, 'status': 'draft'},
          'content': {
            'source': 'Nội bộ',
            'license': 'Nội bộ',
            'duration_seconds': 1200,
            'questions': [],
          },
        };
        final client = MockClient((request) async {
          final path = request.url.path;
          if (path == '/v1/admin/catalog/tests/exam/archive') {
            archived = (jsonDecode(request.body) as Json)['archived'] as bool;
            writes.add(archived);
          }
          if (path == '/v1/admin/catalog/tests/exam') {
            expect(request.method, 'DELETE');
            archived = true;
            writes.add(archived);
          }
          final Json body = switch (path) {
            '/v1/admin/overview' => {
              'draft': 1,
              'in_review': 0,
              'open_reports': 0,
            },
            '/v1/admin/tests' => {
              'items': [exam()],
              'next_cursor': request.url.queryParameters.containsKey('cursor')
                  ? null
                  : 'page-two',
            },
            '/v1/admin/tests/exam' => exam(),
            '/v1/admin/catalog/tests/exam/archive' => {'archived': archived},
            '/v1/admin/catalog/tests/exam' => {'result': 'archived'},
            _ => throw StateError('Unexpected request $path'),
          };
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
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
        await tester.pumpWidget(MaterialApp(home: OnlineAdminPage(api: api)));
        await tester.pumpAndSettle();

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('queue:tests:draft')));
        final next = find.widgetWithText(OutlinedButton, 'Trang sau');
        expect(
          tester.getTopLeft(next).dy -
              tester.getBottomLeft(find.byTooltip('Quản lý Đề luyện thử')).dy,
          greaterThanOrEqualTo(16),
        );
        await tap(next);
        expect(find.text('Trang 2'), findsOneWidget);
        await tap(find.widgetWithText(TextButton, 'Sửa'));
        expect(find.text('Lưu phiên bản mới'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        final menu = find.byTooltip('Quản lý Đề luyện thử');
        final trash = find.byTooltip('Xóa Đề luyện thử');
        await tap(trash);
        expect(find.text('Xóa “Đề luyện thử”?'), findsOneWidget);
        await tap(find.widgetWithText(TextButton, 'Hủy'));
        expect(writes, isEmpty);
        await tap(trash);
        await tap(find.widgetWithText(FilledButton, 'Xóa'));
        expect(writes, [true]);
        expect(
          find.text('Đã chuyển “Đề luyện thử” vào Đã xóa.'),
          findsOneWidget,
        );
        expect(find.widgetWithText(TextButton, 'Xem'), findsOneWidget);
        await tap(menu);
        await tap(find.text('Khôi phục'));
        await tap(find.widgetWithText(FilledButton, 'Khôi phục'));
        expect(writes, [true, false]);
        expect(find.widgetWithText(TextButton, 'Sửa'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (kind, add, idKey, fields, editLabel) in [
    (
      'vocabulary',
      'Thêm từ vựng',
      'entry_id',
      {
        'Hán tự': '测试',
        'Pinyin': 'ce4shi4',
        'Nghĩa tiếng Việt': 'Kiểm thử',
        'Tên nguồn': 'Hanyu QA',
        'Quyền sử dụng': 'Nội bộ',
      },
      'Nghĩa tiếng Việt',
    ),
    (
      'tests',
      'Thêm đề thi',
      'test_id',
      {
        'Tên đề thi': 'Đề thử QA',
        'Nguồn đề': 'Hanyu QA',
        'Quyền sử dụng': 'Nội bộ',
      },
      'Nguồn đề',
    ),
    (
      'scenarios',
      'Thêm kịch bản',
      'scenario_id',
      {
        'Tên kịch bản': 'Kịch bản thử QA',
        'Vai người học': 'Khách',
        'Vai trợ giảng': 'Nhân viên',
        'Mục tiêu hội thoại': 'Chào hỏi',
        'Hán tự': '你好',
        'Pinyin': 'nǐ hǎo',
        'Nghĩa tiếng Việt': 'Xin chào',
        'Hướng dẫn nhập vai và quy tắc tình huống': 'Chào khách.',
        'Nguồn nội dung': 'Hanyu QA',
        'Quyền sử dụng': 'Nội bộ',
      },
      'Mục tiêu hội thoại',
    ),
  ]) {
    testWidgets('Admin creates, edits, deletes and restores $kind', (
      tester,
    ) async {
      final listPath = '/v1/admin/$kind';
      final detailPath = '$listPath/qa';
      final deletePath = '/v1/admin/catalog/$kind/qa';
      final archivePath = '$deletePath/archive';
      final title = fields['Hán tự'] ?? '';
      final itemTitle = kind == 'vocabulary'
          ? title
          : (fields['Tên đề thi'] ?? fields['Tên kịch bản'])!;
      final writes = <String>[];
      Json? item;

      final client = MockClient((request) async {
        final path = request.url.path;
        Json response;
        if (request.method == 'DELETE') {
          expect(path, deletePath);
          writes.add(path);
          item = {...item!, 'archived': true};
          response = {'result': 'archived'};
        } else if (request.method == 'POST') {
          writes.add(path);
          final body = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
          if (path == listPath) {
            final content = body['content'] as Json;
            if (kind == 'vocabulary') {
              expect(body['reading_key'], 'ce4shi4');
              expect(content['pinyin_display'], 'cèshì');
              expect(content['source_external_id'], 'word:测试:ce4shi4');
              expect(content['source_version'], '1');
            } else if (kind == 'scenarios') {
              expect(
                body['scenario_id'],
                matches(RegExp(r'^kich-ban-thu-qa-[0-9a-f]{6}$')),
              );
            }
            item = {
              ...body,
              idKey: 'qa',
              'latest': {'id': 'rev-1', 'revision': 1, 'status': 'draft'},
              'archived': false,
            };
            response = item!;
          } else if (path == '$detailPath/revisions') {
            expect(body['expected_latest_revision'], 1);
            expect(
              (body['content'] as Json).values,
              contains('Nội dung vừa sửa'),
            );
            item = {
              ...item!,
              'content': body['content'],
              'latest': {'id': 'rev-2', 'revision': 2, 'status': 'draft'},
            };
            response = item!;
          } else if (path == archivePath) {
            expect(body['archived'], item!['archived'] == false);
            item = {...item!, 'archived': body['archived']};
            response = {'archived': body['archived']};
          } else {
            throw StateError('Unexpected write $path');
          }
        } else if (path == listPath) {
          final showArchived =
              request.url.queryParameters['status'] == 'archived';
          response = {
            'items': [
              if (item != null && item!['archived'] == showArchived) item,
            ],
          };
        } else if (path == detailPath) {
          response = item!;
        } else if (path == '/v1/admin/overview') {
          response = {'draft': 0, 'in_review': 0, 'open_reports': 0};
        } else {
          throw StateError('Unexpected request $path');
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(response)),
          request.method == 'POST' && path != archivePath ? 201 : 200,
        );
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.binding.setSurfaceSize(const Size(768, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: OnlineAdminPage(api: api)));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> fill(String label, String value) async {
        final field = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      Future<void> filter(String label) async {
        final filter = find.byWidgetPredicate(
          (widget) =>
              widget is DropdownMenu<String> &&
              widget.label is Text &&
              (widget.label as Text).data == 'Trạng thái',
        );
        await tap(
          find
              .descendant(of: filter, matching: find.byType(IconButton))
              .hitTestable()
              .last,
        );
        await tap(
          find.widgetWithText(MenuItemButton, label).hitTestable().last,
        );
      }

      await tap(find.byKey(ValueKey('queue:$kind:draft')));
      await tap(find.text(add));
      for (final entry in fields.entries) {
        await fill(entry.key, entry.value);
      }
      await tap(find.widgetWithText(FilledButton, 'Tạo bản nháp'));
      expect(find.text('Đã lưu bản nháp.'), findsOneWidget);
      await back();

      await tap(find.widgetWithText(TextButton, 'Sửa'));
      await fill(editLabel, 'Nội dung vừa sửa');
      await tap(find.widgetWithText(FilledButton, 'Lưu phiên bản mới'));
      expect(find.text('Đã lưu bản nháp.'), findsOneWidget);
      await back();

      final menu = find.byTooltip('Quản lý $itemTitle');
      await tap(find.widgetWithText(TextButton, 'Sửa'));
      await tap(find.widgetWithText(OutlinedButton, 'Xóa'));
      await tap(find.widgetWithText(FilledButton, 'Xóa'));
      expect(menu, findsNothing);
      await filter('Đã xóa');
      await tap(find.widgetWithText(TextButton, 'Xem'));
      expect(find.text('Lưu phiên bản mới'), findsNothing);
      await back();

      await tap(menu);
      await tap(find.text('Khôi phục'));
      await tap(find.widgetWithText(FilledButton, 'Khôi phục'));
      expect(menu, findsNothing);
      await filter('Tất cả');
      await tap(find.widgetWithText(TextButton, 'Sửa'));
      expect(find.text('Nội dung vừa sửa'), findsOneWidget);
      expect(writes, [
        listPath,
        '$detailPath/revisions',
        deletePath,
        archivePath,
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Admin shows both versions and opens the exact reported question',
    (tester) async {
      const audioId = 'ba4846ba-d701-41f9-8dc3-caf688577ce7';
      const previewPath = '/v1/admin/media/$audioId/preview';
      final requests = <String>[];
      final writes = <Json>[];
      var changed = false;
      const question = <String, Object?>{
        'position': 4,
        'kind': 'listening',
        'prompt': 'Đây là nội dung của câu đã báo',
        'options': ['Một', 'Hai', 'Ba', 'Bốn'],
        'correct_index': 1,
        'explanation': 'Đáp án thứ hai',
        'audio_media_id': audioId,
      };
      const latest = {'id': 'draft', 'revision': 3, 'status': 'draft'};
      const live = {'id': 'live', 'revision': 2, 'status': 'published'};
      Json exam() => {
        'test_id': 'exam',
        'hsk_level': 2,
        'title': 'Đề có hai bản',
        'published_revision_id': 'live',
        'published_revision': 2,
        'latest': latest,
        'content': {
          'source': 'Nguồn mới nhất',
          'license': 'Nội bộ',
          'duration_seconds': 1200,
          'questions': [
            if (changed) {...question, 'prompt': 'Câu thay thế'} else question,
          ],
        },
      };
      final client = MockClient((request) async {
        final path = request.url.path;
        requests.add(path);
        if (request.method == 'POST') {
          writes.add(jsonDecode(utf8.decode(request.bodyBytes)) as Json);
        }
        final Json body = switch (path) {
          '/v1/admin/overview' => {
            'draft': 1,
            'in_review': 0,
            'open_reports': 1,
          },
          '/v1/admin/tests' => {
            'items': [exam()],
          },
          '/v1/admin/tests/exam' => exam(),
          '/v1/admin/content/tests/revisions/live/transitions' => {
            'code': 'STALE_VERSION',
            'message': 'Bản công bố đã đổi.',
          },
          '/v1/admin/catalog/tests/exam/revisions' => {
            'items': [latest, live],
            'next_before': null,
          },
          '/v1/admin/catalog/tests/exam/revisions/live' => {
            'revision': live,
            'content': {
              'source': 'Nguồn phiên bản cũ',
              'license': 'Nội bộ',
              'duration_seconds': 1200,
              'questions': [question],
            },
          },
          '/v1/admin/reports' => {
            'items': [
              {
                'id': 'report',
                'message': 'Có lỗi ở một câu nghe',
                'status': 'new',
              },
            ],
          },
          '/v1/admin/reports/report' => {
            'id': 'report',
            'message': 'Có lỗi ở một câu nghe',
            'status': 'new',
            'context': {
              'target_kind': 'question',
              'target_id': 'question-from-live',
            },
            'admin_target': {'kind': 'tests', 'id': 'exam'},
          },
          '/v1/admin/questions/question-from-live' => {
            'test_id': 'exam',
            'content': question,
          },
          previewPath => {'code': 'NOT_FOUND', 'message': 'Tệp thử chưa có.'},
          _ => throw StateError('Unexpected request $path'),
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          body['code'] == 'STALE_VERSION'
              ? 409
              : body.containsKey('code')
              ? 404
              : 200,
        );
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.binding.setSurfaceSize(const Size(1366, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: OnlineAdminPage(api: api)));
      await tester.pumpAndSettle();
      Future<void> tap(Finder widget) async {
        await tester.ensureVisible(widget);
        await tester.tap(widget);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('queue:tests:draft')));
      expect(find.text('Trạng thái và phiên bản'), findsOneWidget);
      expect(find.text('Đang công bố · v2'), findsOneWidget);
      expect(find.text('Bản nháp mới · v3'), findsOneWidget);
      await tap(find.text('Xử lý nhiều mục'));
      await tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(DropdownMenu<String>),
        ),
      );
      await tap(find.text('Thu hồi').last);
      await tap(find.widgetWithText(CheckboxListTile, 'Đề có hai bản'));
      await tap(find.text('Áp dụng'));
      expect(find.text('Đề có hai bản · v2'), findsOneWidget);
      await tap(find.text('Xác nhận'));
      expect(
        requests,
        contains('/v1/admin/content/tests/revisions/live/transitions'),
      );
      expect(writes.single, {
        'target_status': 'withdrawn',
        'expected_status': 'published',
      });
      expect(find.textContaining('Bản công bố đã đổi.'), findsOneWidget);
      await tap(find.text('Đóng'));
      await tap(find.byTooltip('Quản lý Đề có hai bản'));
      await tap(find.text('Lịch sử phiên bản'));
      await tap(find.text('Phiên bản 2'));
      expect(find.text('Nguồn phiên bản cũ'), findsOneWidget);
      await tap(find.text('Dùng nội dung này làm bản nháp mới'));
      expect(find.text('Nguồn phiên bản cũ'), findsOneWidget);
      expect(writes, hasLength(1));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.text('Bỏ thay đổi và rời'));
      requests.clear();
      await tap(find.text('Báo lỗi và hỗ trợ'));
      await tap(find.text('Có lỗi ở một câu nghe'));
      await tap(find.text('Mở đúng câu hỏi được báo'));
      expect(find.text('Câu 4 · Nghe'), findsOneWidget);
      expect(find.text('Đây là nội dung của câu đã báo'), findsOneWidget);
      expect(requests, contains('/v1/admin/questions/question-from-live'));
      expect(requests, isNot(contains('/v1/admin/tests/exam')));
      await tap(find.text('Nghe thử audio'));
      expect(requests, contains('/v1/admin/media/$audioId/preview'));
      expect(find.text('Tệp thử chưa có.'), findsOneWidget);
      await tap(find.text('Mở câu tương ứng trong bản mới nhất'));
      expect(find.text('Sửa câu hỏi').hitTestable(), findsOneWidget);
      await tap(find.text('Hủy'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      changed = true;
      await tap(find.text('Mở câu tương ứng trong bản mới nhất'));
      expect(find.text('Sửa câu hỏi'), findsNothing);
      expect(find.textContaining('Câu đã thay đổi'), findsOneWidget);
      expect(
        find.textContaining('Đây là nội dung của câu đã báo'),
        findsOneWidget,
      );
      expect(find.text('4. Câu thay thế'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
