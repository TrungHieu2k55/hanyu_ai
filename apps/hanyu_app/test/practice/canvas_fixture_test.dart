import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:doanchuyennganh2/shared/handwriting_ink.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const output = String.fromEnvironment('CANVAS_FIXTURE_DIR');
  testWidgets('export synthetic strokes with the app encoder', (tester) async {
    const samples = <String, List<List<Offset>>>{
      '人': [
        [
          Offset(.56, .19),
          Offset(.49, .43),
          Offset(.37, .62),
          Offset(.22, .77),
        ],
        [Offset(.47, .44), Offset(.58, .59), Offset(.77, .77)],
      ],
      '入': [
        [Offset(.50, .34), Offset(.38, .59), Offset(.20, .76)],
        [
          Offset(.40, .19),
          Offset(.53, .36),
          Offset(.62, .61),
          Offset(.80, .78),
        ],
      ],
      '八': [
        [Offset(.43, .30), Offset(.37, .56), Offset(.20, .75)],
        [Offset(.57, .29), Offset(.61, .49), Offset(.80, .77)],
      ],
      '十': [
        [Offset(.18, .43), Offset(.81, .41)],
        [Offset(.49, .18), Offset(.50, .85)],
      ],
      '口': [
        [Offset(.24, .26), Offset(.25, .75)],
        [Offset(.24, .27), Offset(.76, .25), Offset(.73, .73)],
        [Offset(.25, .74), Offset(.73, .73)],
      ],
      '木': [
        [Offset(.20, .39), Offset(.80, .36)],
        [Offset(.50, .17), Offset(.51, .86)],
        [Offset(.50, .41), Offset(.39, .59), Offset(.20, .73)],
        [Offset(.51, .45), Offset(.63, .60), Offset(.81, .72)],
      ],
    };
    await tester.runAsync(() async {
      await Directory('$output/images').create(recursive: true);
      final rows = [
        'relative_path,sha256,character,writer_id,split,device,kind',
      ];
      for (final (index, entry) in samples.entries.indexed) {
        final bytes = await encodeInk(entry.value);
        final relative = 'images/$index.png';
        await File('$output/$relative').writeAsBytes(bytes);
        rows.add(
          '$relative,${sha256.convert(bytes)},${entry.key},vector-fixture,test,fixture,fixture',
        );
      }
      await File('$output/canvas.csv').writeAsString('${rows.join('\n')}\n');
    });
  }, skip: output.isEmpty);
}
