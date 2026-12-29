import 'package:flutter/material.dart';

import '../../core/network/learner_api.dart';
import '../widgets/async_commit_button.dart';

class OnlineAction extends StatelessWidget {
  const OnlineAction({
    super.key,
    required this.label,
    required this.intent,
    required this.submit,
    this.enabled = true,
    this.secondary = false,
    this.quiet = false,
    this.compact = false,
    this.readableBusyLabel = false,
    this.busyLabel = 'Đang lưu…',
  });

  final String label, busyLabel;
  final String intent;
  final Future<void> Function(String) submit;
  final bool enabled, secondary, quiet, compact, readableBusyLabel;

  @override
  Widget build(BuildContext context) => AsyncCommitButton(
    label: label,
    busyLabel: busyLabel,
    intentKey: intent,
    onCommit: submit,
    enabled: enabled,
    secondary: secondary,
    quiet: quiet,
    compact: compact,
    readableBusyLabel: readableBusyLabel,
    describeError: onlineError,
  );
}

class OnlineData extends StatelessWidget {
  const OnlineData({
    super.key,
    required this.future,
    required this.retry,
    required this.content,
    this.statusPadding = EdgeInsets.zero,
  });

  /// Space around the loading and error states, not the loaded content.
  final EdgeInsetsGeometry statusPadding;

  final Future<Json> future;
  final VoidCallback retry;
  final Widget Function(Json) content;

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Padding(
          padding: statusPadding,
          child: const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Đang tải'),
          ),
        );
      }
      if (snapshot.hasError) {
        return Padding(
          padding: statusPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(onlineError(snapshot.error!)),
              ),
              TextButton(onPressed: retry, child: const Text('Thử lại')),
            ],
          ),
        );
      }
      return content(snapshot.requireData);
    },
  );
}
