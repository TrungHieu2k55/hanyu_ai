import 'dart:async';

import 'package:doanchuyennganh2/app/hanyu_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows startup while loading and keeps the app on resume', (
    tester,
  ) async {
    final pending = Completer<Widget>();
    var starts = 0;
    await tester.pumpWidget(
      HanyuBootstrap(
        loadApp: () {
          starts++;
          return pending.future;
        },
      ),
    );
    expect(find.text('Đang mở Hanyu AI…'), findsOneWidget);
    expect(starts, 1);

    pending.complete(const MaterialApp(home: Scaffold(body: Text('Home'))));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    final home = tester.element(find.text('Home'));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(tester.element(find.text('Home')), same(home));
    expect(starts, 1);
  });

  testWidgets('offers a retry when startup fails', (tester) async {
    var starts = 0;
    await tester.pumpWidget(
      HanyuBootstrap(
        loadApp: () async {
          if (++starts == 1) throw StateError('Startup failed');
          return const MaterialApp(home: Scaffold(body: Text('Home')));
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chưa mở được Hanyu AI.'), findsOneWidget);

    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(starts, 2);
  });
}
