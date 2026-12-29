import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/local/local_models.dart';
import '../../../core/media/practice_media.dart';
import '../domain/local_practice.dart';

class LocalAudioPlayer extends ConsumerStatefulWidget {
  const LocalAudioPlayer({
    this.mediaId,
    this.readSaved,
    this.input,
    this.asset,
    this.enabled = true,
    super.key,
  }) : assert(mediaId == null || readSaved != null);
  final String? asset;
  final bool enabled;
  final String? mediaId;

  /// Reads [mediaId] from this device. The online app has no saved recordings,
  /// and leaving this to the caller keeps the offline database out of it.
  final Future<Uint8List?> Function(String id)? readSaved;
  final LocalMediaInput? input;
  @override
  ConsumerState<LocalAudioPlayer> createState() => _LocalAudioPlayerState();
}

class _LocalAudioPlayerState extends ConsumerState<LocalAudioPlayer>
    with WidgetsBindingObserver {
  PracticePlayer? player;
  StreamSubscription<bool>? sub;
  bool loading = false, playing = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> clear() async {
    final oldSub = sub, oldPlayer = player;
    sub = null;
    player = null;
    try {
      await Future.wait<void>([
        if (oldSub != null) oldSub.cancel(),
        if (oldPlayer != null) oldPlayer.dispose(),
      ]);
    } catch (_) {
      // The device may disappear during teardown. Both cleanup calls have
      // already been issued; leaving the screen must still be safe.
    }
  }

  @override
  void didUpdateWidget(covariant LocalAudioPlayer old) {
    super.didUpdateWidget(old);
    if (old.mediaId != widget.mediaId ||
        old.input?.id != widget.input?.id ||
        old.asset != widget.asset ||
        (old.enabled && !widget.enabled)) {
      unawaited(clear());
      playing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(
        (player?.pause() ?? Future<void>.value()).catchError((Object _) {}),
      );
    }
  }

  Future<void> toggle() async {
    if (loading || !widget.enabled) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (playing) {
        await player!.pause();
        return;
      }
      if (player == null) {
        final asset = widget.asset;
        final assetBytes = asset == null ? null : await rootBundle.load(asset);
        final bytes =
            assetBytes?.buffer.asUint8List(
              assetBytes.offsetInBytes,
              assetBytes.lengthInBytes,
            ) ??
            widget.input?.bytes ??
            (widget.mediaId == null
                ? null
                : await widget.readSaved?.call(widget.mediaId!));
        if (bytes == null) {
          throw const LocalDataException(
            'Audio không còn; bản chữ vẫn được giữ.',
          );
        }
        if (!mounted || !widget.enabled) return;
        player = ref.read(practicePlayerFactoryProvider)();
        sub = player!.playing.listen(
          (p) {
            if (mounted) setState(() => playing = p);
          },
          onError: (Object e) {
            if (mounted) {
              setState(() {
                playing = false;
                error = 'Không phát được audio. Hãy thử lại.';
              });
            }
          },
        );
        await player!.load(bytes);
      }
      if (!mounted || !widget.enabled) return;
      await player?.play();
    } catch (e) {
      await clear();
      if (mounted) {
        setState(
          () => error = e is LocalDataException
              ? e.message
              : 'Chưa phát được audio. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(clear());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton.icon(
        onPressed: loading || !widget.enabled ? null : toggle,
        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
        label: Text(
          loading
              ? 'Đang tải audio…'
              : playing
              ? 'Tạm dừng audio'
              : widget.asset == null
              ? 'Nghe bản thu'
              : 'Nghe câu hỏi',
        ),
      ),
      if (error != null) Text(error!),
    ],
  );
}
