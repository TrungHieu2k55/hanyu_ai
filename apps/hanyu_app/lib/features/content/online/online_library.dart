import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../extended_learning/online/online_lesson.dart';
import '../../extended_learning/online/online_study.dart';
import '../../extended_learning/online/online_study_word.dart';

class OnlineLibraryEntry extends StatelessWidget {
  const OnlineLibraryEntry({
    super.key,
    required this.api,
    required this.soundEnabled,
    required this.account,
    required this.onReview,
    required this.onSaved,
  });

  final LearnerApi api;
  final bool soundEnabled;
  final String? account;
  final VoidCallback onReview, onSaved;

  @override
  Widget build(BuildContext context) => _LibraryLink(
    title: 'Học liệu',
    detail: 'Bài đọc nhanh và bài tập',
    icon: Icons.local_library_rounded,
    tone: HanyuTone.indigo,
    onTap: () {
      final origin = ModalRoute.of(context);
      final navigator = Navigator.of(context);
      openOnlinePage(
        context,
        'Học liệu',
        _Library(
          api: api,
          soundEnabled: soundEnabled,
          account: account,
          onSaved: onSaved,
          onReview: () {
            navigator.popUntil((route) => route == origin || route.isFirst);
            onReview();
          },
        ),
      );
    },
  );
}

class _Library extends StatelessWidget {
  const _Library({
    required this.api,
    required this.soundEnabled,
    required this.account,
    required this.onSaved,
    required this.onReview,
  });

  final LearnerApi api;
  final bool soundEnabled;
  final String? account;
  final VoidCallback onReview, onSaved;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LearnerSurface(
        color: context.hanyu.soft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Bài đọc nhanh',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text('Mỗi bài có ví dụ Hán tự, Pinyin và nghĩa Việt.'),
          ],
        ),
      ),
      for (final article in _articles) ...[
        const SizedBox(height: 12),
        _LibraryLink(
          title: article.title,
          detail: article.category,
          icon: article.icon,
          tone: article.tone,
          onTap: () => openOnlinePage(
            context,
            'Học liệu',
            _Article(
              article: article,
              api: api,
              soundEnabled: soundEnabled,
              account: account,
              onSaved: onSaved,
              onReview: onReview,
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
      _LibraryLink(
        title: 'Bài tập theo cấp HSK',
        detail: 'Mở danh mục bài tập tương tác',
        icon: Icons.checklist_rounded,
        tone: HanyuTone.green,
        onTap: () => openOnlinePage(
          context,
          'Bài tập theo cấp HSK',
          OnlineLessonCatalog(api: api, soundEnabled: soundEnabled),
        ),
      ),
    ],
  );
}

class _LibraryLink extends StatelessWidget {
  const _LibraryLink({
    required this.title,
    required this.detail,
    required this.onTap,
    required this.icon,
    this.tone = HanyuTone.teal,
  });

  final String title, detail;
  final IconData icon;
  final HanyuTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    return LearnerSurface(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                ToneIcon(icon, tone: tone),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: theme.bodyMedium?.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Article extends StatefulWidget {
  const _Article({
    required this.article,
    required this.api,
    required this.soundEnabled,
    required this.account,
    required this.onSaved,
    required this.onReview,
  });

  final _Reading article;
  final LearnerApi api;
  final bool soundEnabled;
  final String? account;
  final VoidCallback onSaved, onReview;

  @override
  State<_Article> createState() => _ArticleState();
}

class _ArticleState extends State<_Article> {
  bool saved = false;

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    final (hanzi, pinyin, meaning) = article.reviewWord;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(article.title, style: theme.headlineSmall),
        ),
        const SizedBox(height: 12),
        LearnerSurface(color: context.hanyu.soft, child: Text(article.rule)),
        const SizedBox(height: 12),
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, (hanzi, pinyin, vietnamese))
                  in article.examples.indexed) ...[
                if (index > 0) const Divider(height: 20),
                Text(hanzi, style: theme.titleLarge),
                const SizedBox(height: 4),
                Text('$pinyin · $vietnamese'),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(article.practice, style: theme.bodyLarge),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => openOnlineLesson(
            context,
            api: widget.api,
            lessonId: article.lessonId,
            title: 'Làm bài tập',
            soundEnabled: widget.soundEnabled,
          ),
          child: const Text('Làm bài tập'),
        ),
        if (widget.account case final String account) ...[
          const SizedBox(height: 12),
          if (saved)
            OutlinedButton(
              onPressed: widget.onReview,
              child: const Text('Vào Ôn tập'),
            )
          else
            OnlineAction(
              label: 'Lưu $hanzi vào bộ ôn',
              secondary: true,
              intent: 'library:${article.lessonId}',
              submit: (_) async {
                await saveOnlineStudyWord(
                  widget.api,
                  account: account,
                  scope: 'library',
                  hanzi: hanzi,
                  pinyin: pinyin,
                  meaning: meaning,
                );
                if (!mounted) return;
                setState(() => saved = true);
                widget.onSaved();
              },
            ),
          if (saved)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Đã lưu vào bộ ôn.'),
              ),
            ),
        ],
      ],
    );
  }
}

typedef _Reading = ({
  IconData icon,
  HanyuTone tone,
  String title,
  String category,
  String rule,
  List<(String, String, String)> examples,
  String practice,
  String lessonId,
  (String, String, String) reviewWord,
});

const List<_Reading> _articles = [
  (
    icon: Icons.graphic_eq_rounded,
    tone: HanyuTone.rose,
    title: 'Pinyin và bốn thanh điệu',
    category: 'Phát âm cơ bản',
    rule: 'Cùng một âm tiết có thể đổi nghĩa khi đổi thanh. Thanh 1 cao và đều. Thanh 2 đi lên. Thanh 3 thường hạ rồi lên khi đọc riêng. Thanh 4 hạ nhanh.',
    examples: [
      ('妈', 'mā', 'mẹ'),
      ('麻', 'má', 'cây gai'),
      ('马', 'mǎ', 'ngựa'),
      ('骂', 'mà', 'mắng'),
    ],
    practice:
        'Đọc chậm từng âm. Giữ nguyên phần ma và chỉ thay độ cao của giọng.',
    lessonId: 'pinyin-four-tones',
    reviewWord: ('马', 'mǎ', 'ngựa'),
  ),
  (
    icon: Icons.help_center_rounded,
    tone: HanyuTone.indigo,
    title: 'Đặt câu hỏi với 吗',
    category: 'Ngữ pháp cơ bản',
    rule: 'Thêm 吗 (ma, thanh nhẹ) vào cuối một câu kể để tạo câu hỏi có hoặc không.',
    examples: [
      ('你是学生吗？', 'Nǐ shì xuésheng ma?', 'Bạn là học sinh à?'),
      ('你喝茶吗？', 'Nǐ hē chá ma?', 'Bạn có uống trà không?'),
    ],
    practice: 'Đổi 你喝茶 (Bạn uống trà) thành câu hỏi bằng cách thêm 吗.',
    lessonId: 'grammar-ma',
    reviewWord: ('学生', 'xuéshēng', 'học sinh'),
  ),
  (
    icon: Icons.extension_rounded,
    tone: HanyuTone.amber,
    title: 'Nhìn bộ thủ khi học chữ',
    category: 'Cấu tạo chữ Hán',
    rule: 'Bộ Nhân 人 thường viết thành 亻 khi đứng bên trái. Nhận ra phần chung giúp bạn nhớ hình dạng của chữ.',
    examples: [
      ('你', 'nǐ', 'bạn'),
      ('他', 'tā', 'anh ấy'),
      ('休', 'xiū', 'nghỉ ngơi'),
    ],
    practice:
        'Tìm 亻 trong cả ba chữ rồi viết riêng phần đó trước khi luyện cả chữ.',
    lessonId: 'radical-person',
    reviewWord: ('人', 'rén', 'người'),
  ),
];
