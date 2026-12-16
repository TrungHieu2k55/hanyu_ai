import 'package:flutter/material.dart';

import '../../../shared/widgets/figma_icon.dart';

import 'package:go_router/go_router.dart';

import '../../../core/local/local_models.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

class LocalProfileHome extends StatelessWidget {
  const LocalProfileHome({required this.data, super.key});
  final LocalSnapshot data;

  @override
  Widget build(BuildContext context) {
    final name = data.preferences.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (MediaQuery.sizeOf(context).width >= 1024) ...[
          Text('Cá nhân', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 16),
        ],
        LearnerSurface(
          color: context.hanyu.brandPanel,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: context.hanyu.soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Center(
                  child: FigmaIcon(FigmaGlyph.person, size: 32),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Góc của bạn' : 'Chào $name',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Học trên thiết bị · chưa đăng nhập',
                      style: const TextStyle(color: onBrandMuted, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _ProfileGroup(
          title: 'Tài khoản',
          items: [
            (
              FigmaGlyph.personAdd,
              'Đăng nhập / Đăng ký',
              'Xem thử luồng tài khoản',
              '/profile/account',
            ),
          ],
        ),
        const SizedBox(height: 16),
        LearnerSplit(
          main: _ProfileGroup(
            title: 'Học tập & cài đặt',
            items: [
              (
                FigmaGlyph.settings,
                'Mục tiêu và âm thanh',
                'HSK ${data.preferences.level} · ${data.preferences.minutes} phút mỗi ngày',
                '/settings',
              ),
              (
                FigmaGlyph.calendar,
                'Nhắc lịch học',
                'Chọn ngày và giờ học',
                '/profile/reminder',
              ),
              (
                FigmaGlyph.privacy,
                'Camera và microphone',
                'Quản lý quyền và xem cách thay thế',
                '/permissions',
              ),
              (
                FigmaGlyph.library,
                'Xem thử Hanyu',
                'Đọc từ mẫu và quan sát nét chữ',
                '/guest',
              ),
              (
                FigmaGlyph.review,
                'Khu xem mẫu',
                'Xem các luồng thực hành mẫu',
                '/preview',
              ),
            ],
          ),
          aside: _ProfileGroup(
            title: 'Dữ liệu & trợ giúp',
            items: [
              (
                FigmaGlyph.library,
                'Gói bài học offline',
                'Lưu gói mẫu trên thiết bị',
                '/profile/offline',
              ),
              (
                FigmaGlyph.database,
                'Dữ liệu và backup',
                'Xuất hoặc khôi phục dữ liệu trên thiết bị',
                '/data',
              ),
              (
                FigmaGlyph.privacy,
                'Thông tin riêng tư',
                'Nơi lưu ảnh, audio và dữ liệu học',
                '/privacy',
              ),
              (
                FigmaGlyph.help,
                'Hướng dẫn sử dụng',
                data.helpVersionSeen == null
                    ? 'Bắt đầu học, lưu dữ liệu và backup'
                    : 'Xem lại hướng dẫn trên thiết bị',
                '/help',
              ),
              (
                FigmaGlyph.feedback,
                'Báo lỗi của bạn',
                'Lưu, xuất file và nhập kết quả xử lý',
                '/feedback',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup({required this.title, required this.items});
  final String title;
  final List<(FigmaGlyph, String, String, String)> items;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        style: TextStyle(
          color: context.hanyu.interactive,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      LearnerSurface(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, color: context.hanyu.border),
                ListTile(
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: context.hanyu.soft,
                    child: FigmaIcon(items[i].$1, size: 22),
                  ),
                  title: Text(
                    items[i].$2,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(items[i].$3),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(items[i].$4),
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}
