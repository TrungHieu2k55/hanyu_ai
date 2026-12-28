import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _asset = 'assets/fonts/NotoSansSC.ttf';

/// Loads the 4 MB Chinese font without holding back the first screen on the web.
///
/// Fonts listed in pubspec.yaml must all arrive before Flutter web draws at all.
/// Until this one is ready the browser shows Chinese in a fallback font, and
/// text is laid out again once it has loaded. On devices the file is local, so
/// callers can simply wait for it.
Future<void> loadChineseFont() async {
  try {
    if (kIsWeb) await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    final loader = FontLoader('Noto Sans SC')..addFont(rootBundle.load(_asset));
    await loader.load();
  } catch (error) {
    // The fallback fonts keep the app usable.
    debugPrint('Chinese font not loaded: $error');
  }
}
