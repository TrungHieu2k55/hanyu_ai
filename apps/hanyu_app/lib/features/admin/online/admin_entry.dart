import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import 'online_admin.dart' deferred as admin;

/// Opens the admin workspace. On the web its code is downloaded only here, so
/// learners do not wait for it when the app starts.
class AdminEntry extends StatefulWidget {
  const AdminEntry({
    super.key,
    required this.api,
    this.signOut,
    this.beforeLoad,
  });

  final LearnerApi api;
  final Future<void> Function()? signOut;

  /// Lets tests fail the download.
  final Future<void> Function()? beforeLoad;

  @override
  State<AdminEntry> createState() => _AdminEntryState();
}

class _AdminEntryState extends State<AdminEntry> {
  late Future<void> _ready = _load();

  Future<void> _load() async {
    await widget.beforeLoad?.call();
    await admin.loadLibrary();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _ready,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Scaffold(
          appBar: AppBar(title: const Text('Quản trị học liệu')),
          body: const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Đang mở trang quản trị',
            ),
          ),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text('Quản trị học liệu')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Chưa tải được trang quản trị. Kiểm tra mạng rồi thử lại.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => setState(() {
                      _ready = _load();
                    }),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return admin.OnlineAdminPage(api: widget.api, signOut: widget.signOut);
    },
  );
}
