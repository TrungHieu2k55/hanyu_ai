import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:doanchuyennganh2/core/local/local_models.dart';

/// One receipt ID per intent; retry uses the same ID until success or edited input.
class AsyncCommitButton extends StatefulWidget {
  const AsyncCommitButton({
    required this.label,
    required this.intentKey,
    required this.onCommit,
    this.onBusyChanged,
    this.enabled = true,
    this.busyLabel = 'Đang lưu…',
    this.compact = false,
    this.secondary = false,
    this.quiet = false,
    this.readableBusyLabel = false,
    this.describeError,
    super.key,
  });
  final String label, intentKey, busyLabel;
  final bool enabled;
  final bool compact, secondary, quiet, readableBusyLabel;
  final String Function(Object)? describeError;
  final Future<void> Function(String operationId) onCommit;
  final ValueChanged<bool>? onBusyChanged;
  @override
  State<AsyncCommitButton> createState() => _AsyncCommitButtonState();
}

class _AsyncCommitButtonState extends State<AsyncCommitButton> {
  bool busy = false;
  String? error, operationId, operationIntent;
  @override
  void didUpdateWidget(covariant AsyncCommitButton old) {
    super.didUpdateWidget(old);
    if (old.intentKey != widget.intentKey) {
      error = null;
    }
  }

  Future<void> commit() async {
    if (busy) return;
    final intent = widget.intentKey;
    final submit = widget.onCommit;
    setState(() {
      busy = true;
      error = null;
      if (operationIntent != intent || operationId == null) {
        operationIntent = intent;
        operationId = const Uuid().v4();
      }
    });
    final id = operationId!;
    widget.onBusyChanged?.call(true);
    try {
      await submit(id);
      if (mounted) setState(() => operationId = null);
    } catch (problem) {
      if (mounted && widget.intentKey == intent) {
        setState(
          () => error =
              widget.describeError?.call(problem) ??
              (problem is LocalDataException
                  ? problem.message
                  : 'Chưa lưu được. Nội dung vẫn giữ trên màn; kiểm tra bộ nhớ rồi thử lại.'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(
      busy
          ? widget.busyLabel
          : error != null
          ? 'Thử lại · ${widget.label}'
          : widget.label,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.compact)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              minimumSize: const Size(48, 48),
            ),
            onPressed: busy || !widget.enabled ? null : commit,
            child: busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.label),
          )
        else if (widget.quiet)
          TextButton(
            onPressed: busy || !widget.enabled ? null : commit,
            child: label,
          )
        else if (widget.secondary)
          OutlinedButton(
            onPressed: busy || !widget.enabled ? null : commit,
            child: label,
          )
        else
          FilledButton(
            style: busy && widget.readableBusyLabel
                ? ButtonStyle(
                    foregroundColor: WidgetStatePropertyAll(
                      Theme.of(context).colorScheme.onSurface,
                    ),
                    backgroundColor: WidgetStatePropertyAll(
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                    ),
                  )
                : null,
            onPressed: busy || !widget.enabled ? null : commit,
            child: label,
          ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Semantics(liveRegion: true, child: Text(error!)),
        ],
      ],
    );
  }
}
