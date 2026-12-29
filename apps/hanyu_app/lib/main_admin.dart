import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/chinese_font.dart';
import 'features/admin/local_admin_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(loadChineseFont());
  runApp(const ProviderScope(child: LocalAdminApp()));
}
