import 'package:flutter/widgets.dart';

import '../../vocabulary_path/domain/path_models.dart';
import '../data/greeting_store.dart';

class GuidedGreetingConfig {
  const GuidedGreetingConfig({
    required this.store,
    required this.saveWord,
    this.startConversation,
    this.openConversation,
  });

  final GreetingStore store;
  final Future<void> Function(PathWord) saveWord;
  final Future<String?> Function(String intent)? startConversation;
  final Future<bool> Function(BuildContext context, String sessionId)?
  openConversation;
}
