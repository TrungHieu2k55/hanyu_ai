import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class HanyuBootstrap extends StatefulWidget {
  const HanyuBootstrap({required this.loadApp, super.key});

  final Future<Widget> Function() loadApp;

  @override
  State<HanyuBootstrap> createState() => _HanyuBootstrapState();
}

class _HanyuBootstrapState extends State<HanyuBootstrap> {
  Widget? _app;
  bool _starting = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // Start restoring preferences and the login session in parallel with
    // the first frame. There is no UI or inherited dependency in loadApp.
    _start();
  }

  Future<void> _start() async {
    if (_starting || _app != null) return;
    _starting = true;
    if (_failed) setState(() => _failed = false);

    try {
      final app = await widget.loadApp();
      if (mounted) setState(() => _app = app);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _starting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = _app;
    if (app != null) return app;
    if (_failed) {
      return StartupScreen(message: 'Chưa mở được Hanyu AI.', onRetry: _start);
    }
    return const StartupScreen(message: 'Đang mở Hanyu AI…', loading: true);
  }
}

class StartupScreen extends StatelessWidget {
  const StartupScreen({
    required this.message,
    this.loading = false,
    this.onRetry,
    super.key,
  });

  final String message;
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hanyu AI',
      theme: AppTheme.learner,
      darkTheme: AppTheme.learnerDark,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                  ],
                  Semantics(
                    liveRegion: true,
                    child: Text(message, textAlign: TextAlign.center),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
