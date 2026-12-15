import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../ui_tokens.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({this.large = false, super.key});

  final bool large;

  @override
  Widget build(BuildContext context) {
    final size = large ? 56.0 : 34.0;
    final radius = size / 4;
    return Semantics(
      label: 'Logo Hanyu AI',
      image: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: brandTeal,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: SvgPicture.asset(
          'assets/figma/color-logo.svg',
          width: size,
          height: size,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
