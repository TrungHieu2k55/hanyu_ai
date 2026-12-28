import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/network/learner_api.dart';

import '../widgets/learner_surface.dart';
import 'online_widgets.dart';

Future<void> openOnlinePage(BuildContext context, String title, Widget child) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: SizedBox(width: double.infinity, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );

Future<bool> confirmOnline(
  BuildContext context,
  String title,
  String explanation,
) async =>
    (await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    )) ??
    false;

class OnlineLink extends StatelessWidget {
  const OnlineLink(this.label, this.child, {this.leading, super.key});
  final String label;
  final Widget child;
  final Widget? leading;
  @override
  Widget build(BuildContext context) => LearnerTile(
    leading: leading,
    title: label,
    onTap: () => openOnlinePage(context, label, child),
  );
}

class OnlineResource extends StatefulWidget {
  const OnlineResource(
    this.load,
    this.content, {
    super.key,
    this.statusPadding = EdgeInsets.zero,
  });
  final EdgeInsetsGeometry statusPadding;
  final Future<Json> Function() load;
  final Widget Function(Json, VoidCallback) content;
  @override
  State<OnlineResource> createState() => _OnlineResourceState();
}

class _OnlineResourceState extends State<OnlineResource> {
  late Future<Json> future = widget.load();
  void reload() {
    if (mounted) {
      setState(() {
        future = widget.load();
      });
    }
  }

  @override
  Widget build(BuildContext context) => OnlineData(
    future: future,
    retry: reload,
    statusPadding: widget.statusPadding,
    content: (data) => widget.content(data, reload),
  );
}

class OnlineJob extends StatefulWidget {
  const OnlineJob({
    super.key,
    required this.api,
    required this.id,
    required this.onDone,
    this.interval = const Duration(seconds: 2),
  });
  final LearnerApi api;
  final String id;
  final void Function(Json) onDone;
  final Duration interval;

  @override
  State<OnlineJob> createState() => _OnlineJobState();
}

class _OnlineJobState extends State<OnlineJob> {
  Timer? timer;
  Json? data;
  Object? problem;
  bool polling = false;
  bool get active =>
      data == null || ['queued', 'processing'].contains(data!['status']);
  @override
  void initState() {
    super.initState();
    unawaited(check());
  }

  Future<void> check() async {
    if (polling) return;
    timer?.cancel();
    polling = true;
    try {
      final job = await widget.api.get('/v1/jobs/${widget.id}');
      if (!mounted) return;
      setState(() {
        data = job;
        problem = null;
      });
      if (active) {
        timer = Timer(widget.interval, check);
      } else {
        widget.onDone(job);
      }
    } catch (error) {
      if (mounted) setState(() => problem = error);
    } finally {
      polling = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = switch (data?['status']) {
      'processing' => 'Máy chủ đang xử lý…',
      'completed' => 'Đã xử lý xong.',
      'failed' =>
        (data?['error'] as Json?)?['message'] as String? ?? 'Tác vụ thất bại.',
      'canceled' => 'Đã hủy tác vụ.',
      _ => 'Tác vụ đang chờ…',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(problem == null ? message : onlineError(problem!)),
        ),
        if (problem != null)
          TextButton(
            onPressed: check,
            child: const Text('Kiểm tra lại trạng thái'),
          ),
        if (active)
          OnlineAction(
            label: 'Hủy tác vụ',
            intent: 'cancel:${widget.id}',
            submit: (key) async {
              await widget.api.change(
                'POST',
                '/v1/jobs/${widget.id}/cancel',
                key,
              );
              if (mounted) await check();
            },
          ),
      ],
    );
  }
}

class OnlineAudio extends StatefulWidget {
  const OnlineAudio({
    super.key,
    required this.load,
    this.label = 'Nghe audio',
    this.secondary = false,
    this.compact = false,
  });
  final Future<String> Function(String) load;
  final String label;
  final bool secondary, compact;
  @override
  State<OnlineAudio> createState() => _OnlineAudioState();
}

class _OnlineAudioState extends State<OnlineAudio> {
  AudioPlayer? player;
  bool playing = false;
  @override
  void dispose() {
    final active = player;
    if (active != null) unawaited(active.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnlineAction(
    label: widget.label,
    intent: widget.label,
    secondary: widget.secondary,
    compact: widget.compact,
    busyLabel: playing ? 'Đang phát…' : 'Đang tải âm thanh…',
    submit: (key) async {
      final url = Uri.parse(await widget.load(key));
      if (url.scheme != 'https') {
        throw const LearnerApiError(
          'INVALID_MEDIA_URL',
          'Không mở được liên kết audio.',
        );
      }
      if (!mounted) return;
      final audio = player ??= AudioPlayer();
      await audio.setUrl(url.toString());
      if (!mounted) return;
      setState(() => playing = true);
      try {
        await audio.play();
      } finally {
        if (mounted) setState(() => playing = false);
      }
    },
  );
}

Future<String> signedAudio(LearnerApi api, String mediaId) async =>
    (await api.get('/v1/media/$mediaId/url'))['url'] as String;
