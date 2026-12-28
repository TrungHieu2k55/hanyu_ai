import 'dart:async';

import 'package:flutter/material.dart';

import 'core/theme/chinese_font.dart';
import 'features/qa/ui_states_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(loadChineseFont());
  runApp(const HanyuUiStatesPreview());
}
