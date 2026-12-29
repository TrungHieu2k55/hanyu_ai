import 'dart:convert';

import 'package:flutter/services.dart';

/// Read only the stroke counts up front. Load the page with point data on tap.
class StrokeLibrary {
  StrokeLibrary._(this.counts, this._bundle);

  static const _folder = 'assets/stroke_guides';
  final Map<String, int> counts;
  final AssetBundle _bundle;
  String? _pageKey;
  Map<String, dynamic> _page = const {};

  static Future<StrokeLibrary> load(AssetBundle bundle) async {
    final index = await _items(bundle, 'index');
    return StrokeLibrary._(index.cast<String, int>(), bundle);
  }

  static Future<Map<String, dynamic>> _items(
    AssetBundle bundle,
    String key,
  ) async {
    final text = await bundle.loadString('$_folder/$key.json', cache: false);
    final data = jsonDecode(text) as Map<String, dynamic>;
    return data['items'] as Map<String, dynamic>;
  }

  Future<List<List<Offset>>> guide(String hanzi) async {
    final expected = counts[hanzi];
    if (expected == null || hanzi.runes.length != 1) {
      throw const FormatException('Không tìm thấy mẫu viết.');
    }
    final key = (hanzi.runes.single >> 9).toRadixString(16);
    if (_pageKey != key) {
      final page = await _items(_bundle, key);
      _page = page;
      _pageKey = key;
    }
    return normalizeMedians(_page[hanzi], expected);
  }

  static Future<String> license(AssetBundle bundle) =>
      bundle.loadString('$_folder/ARPHICPL.TXT');

  // Both server and packaged guides use Hanzi Writer's 1024-unit coordinates.
  static List<List<Offset>> normalizeMedians(Object? input, int count) {
    if (input is! List || input.length != count || count < 1 || count > 100) {
      throw const FormatException('Số nét không hợp lệ.');
    }
    return [
      for (final stroke in input)
        if (stroke is List && stroke.length >= 2)
          [
            for (final point in stroke)
              if (point case [final num x, final num y]
                  when x.isFinite &&
                      y.isFinite &&
                      x >= 0 &&
                      x <= 1024 &&
                      y >= -124 &&
                      y <= 900)
                Offset(x / 1024, (900 - y) / 1024)
              else
                throw const FormatException('Điểm nét nằm ngoài khung.'),
          ]
        else
          throw const FormatException('Nét thiếu điểm.'),
    ];
  }
}
