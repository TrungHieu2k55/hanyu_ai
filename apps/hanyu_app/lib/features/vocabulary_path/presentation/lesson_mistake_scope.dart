import 'package:flutter/widgets.dart';

import '../data/lesson_mistake_store.dart';

class LessonMistakeScope extends InheritedWidget {
  const LessonMistakeScope({
    required this.store,
    required super.child,
    super.key,
  });

  final LessonMistakeStore store;

  static LessonMistakeStore? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LessonMistakeScope>()?.store;

  @override
  bool updateShouldNotify(LessonMistakeScope oldWidget) =>
      store.owner != oldWidget.store.owner;
}
