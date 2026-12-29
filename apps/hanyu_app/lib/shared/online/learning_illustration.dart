import 'package:flutter/material.dart';

import '../../core/network/learner_api.dart';

class LearningIllustration extends StatefulWidget {
  const LearningIllustration({
    required this.api,
    required this.image,
    this.admin = false,
    this.zoom = false,
    this.showCaption = true,
    this.onAvailabilityChanged,
    super.key,
  });

  final LearnerApi api;
  final Json image;
  final bool admin;
  final bool zoom, showCaption;
  final ValueChanged<bool>? onAvailabilityChanged;

  @override
  State<LearningIllustration> createState() => _LearningIllustrationState();
}

class _LearningIllustrationState extends State<LearningIllustration> {
  late Future<({String? url, String? error})> link = _load();
  bool retried = false;
  bool? _availability;

  void _notifyAvailability(bool ready) {
    if (widget.onAvailabilityChanged == null || _availability == ready) return;
    _availability = ready;
    final currentLink = link;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(currentLink, link) && _availability == ready) {
        widget.onAvailabilityChanged?.call(ready);
      }
    });
  }

  Future<({String? url, String? error})> _load() async {
    final scope = widget.admin
        ? '/v1/admin/learning-images'
        : '/v1/learning-images';
    try {
      final data = await widget.api.get("$scope/${widget.image['media_id']}");
      return (url: data['url'] as String, error: null);
    } catch (error) {
      return (url: null, error: onlineError(error));
    }
  }

  @override
  void didUpdateWidget(LearningIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image['media_id'] != widget.image['media_id'] ||
        oldWidget.admin != widget.admin ||
        oldWidget.api != widget.api) {
      retried = false;
      _availability = null;
      link = _load();
    }
  }

  void _retry() => setState(() {
    retried = false;
    _availability = null;
    link = _load();
  });

  Widget _failed(String message) => SingleChildScrollView(
    padding: const EdgeInsets.all(8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: _retry, child: const Text('Tải lại ảnh')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final alt = widget.image['alt'] as String? ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: FutureBuilder<({String? url, String? error})>(
                future: link,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    _notifyAvailability(false);
                    return const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Đang tải ảnh',
                      ),
                    );
                  }
                  final result = snapshot.requireData;
                  final url = result.url;
                  if (url == null) {
                    _notifyAvailability(false);
                    return Center(
                      child: _failed(result.error ?? 'Ảnh chưa tải được.'),
                    );
                  }
                  return Image.network(
                    url,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    frameBuilder: (context, child, frame, synchronouslyLoaded) {
                      _notifyAvailability(frame != null || synchronouslyLoaded);
                      return child;
                    },
                    errorBuilder: (context, error, _) {
                      _notifyAvailability(false);
                      if (!retried) {
                        retried = true;
                        final failedLink = link;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && identical(link, failedLink)) {
                            setState(() {
                              link = _load();
                            });
                          }
                        });
                      }
                      return Center(child: _failed('Ảnh chưa tải được.'));
                    },
                  );
                },
              ),
            ),
          ),
        ),
        if (widget.showCaption && alt.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(alt, style: Theme.of(context).textTheme.bodySmall),
        ],
        if (widget.zoom)
          FutureBuilder<({String? url, String? error})>(
            future: link,
            builder: (context, snapshot) {
              final url = snapshot.data?.url;
              if (url == null ||
                  snapshot.connectionState != ConnectionState.done) {
                return const SizedBox.shrink();
              }
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Phóng to ảnh'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog(
                      child: SizedBox(
                        width: 760,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: InteractiveViewer(
                                child: Image.network(
                                  url,
                                  semanticLabel: alt,
                                  errorBuilder: (_, _, _) => const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Text(
                                      'Ảnh chưa tải được. Đóng và thử lại từ câu hỏi.',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Đóng ảnh'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
