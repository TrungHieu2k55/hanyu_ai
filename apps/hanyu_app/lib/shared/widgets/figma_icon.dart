import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum FigmaGlyph {
  navHome('nav-home', size: 24),
  navReview('nav-review', size: 24),
  navPractice('nav-practice', size: 24),
  navProgress('nav-progress', size: 24),
  navPerson('nav-person', size: 24),
  webExam('web-exam'),
  webConversation('web-conversation'),
  home('color-home', size: 24),
  review('color-review', size: 24),
  practice('color-practice', size: 24),
  progress('color-progress', size: 24),
  person('color-person', size: 24),
  camera('color-camera', size: 24),
  cameraOutline('camera', size: 20),
  conversation('color-conversation', size: 24),
  exam('color-exam', size: 24),
  headphones('color-headphones', size: 24),
  dictionary('color-dictionary', size: 24),
  google('color-google', size: 24),
  mail('color-mail', size: 24),
  personAdd('color-person-add', size: 24),
  speaker('color-speaker', size: 24, raster: true),
  streakFire('color-streak-fire', size: 20, raster: true),
  calendar('color-calendar', size: 24),
  library('color-library', size: 24),
  database('color-database', size: 24),
  privacy('color-privacy', size: 24),
  help('color-help', size: 24),
  feedback('color-feedback', size: 24),
  settings('color-settings', size: 24),
  flag('color-flag', size: 24),
  bookmark('color-bookmark', size: 24),
  history('color-history', size: 24),
  trophy('color-trophy', size: 24),
  notebook('color-notebook', size: 24),
  image('color-image', size: 24),
  mic('color-mic', size: 24),
  search('search', size: 18),
  recoveryFlag('recovery-flag'),
  recoveryCheck('recovery-check');

  const FigmaGlyph(this.file, {this.size = 20, this.raster = false});
  final String file;
  final bool raster;
  final double size;
}

class FigmaIcon extends StatelessWidget {
  const FigmaIcon(this.glyph, {this.color, this.size, super.key});

  final FigmaGlyph glyph;
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final dimension = size ?? glyph.size;
    if (glyph.raster) {
      return Image.asset(
        'assets/figma/${glyph.file}.png',
        width: dimension,
        height: dimension,
        excludeFromSemantics: true,
      );
    }
    return SvgPicture.asset(
      'assets/figma/${glyph.file}.svg',
      width: dimension,
      height: dimension,
      colorFilter: color == null || glyph.file.startsWith('color-')
          ? null
          : ColorFilter.mode(color!, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}

const learnerNavigationGlyphs = [
  FigmaGlyph.navHome,
  FigmaGlyph.navReview,
  FigmaGlyph.navPractice,
  FigmaGlyph.navProgress,
  FigmaGlyph.navPerson,
];
