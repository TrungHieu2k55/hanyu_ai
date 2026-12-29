import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_entry.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('a failed download can be retried and then opens admin', (
    tester,
  ) async {
    final client = MockClient((_) async => http.Response('{}', 503));
    addTearDown(client.close);
    var tries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminEntry(
          api: LearnerApi(
            origin: Uri.parse('https://api.example.test'),
            client: client,
            accessToken: () => 'fixture',
            refreshToken: (_) async => null,
          ),
          beforeLoad: () async {
            if (++tries == 1) throw StateError('offline');
          },
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineAdminPage), findsNothing);
    await tester.tap(find.text('Thử lại'));
    // The Dart VM finishes loadLibrary() from a timer.
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(tries, 2);
    expect(find.byType(OnlineAdminPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
