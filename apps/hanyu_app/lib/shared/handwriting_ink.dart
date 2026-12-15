import 'dart:ui' as ui;

import 'package:flutter/material.dart';

Future<List<int>> encodeInk(List<List<Offset>> strokes) async {
  const size = 256;
  final recording = ui.PictureRecorder();
  final canvas = Canvas(recording);
  canvas.drawColor(Colors.white, BlendMode.src);
  final ink = Paint()
    ..color = Colors.black
    ..strokeWidth = 10
    ..strokeCap = StrokeCap.round;
  for (final stroke in strokes) {
    Offset pixel(Offset point) =>
        const Offset(10, 10) + point * (size - 20).toDouble();
    if (stroke.length == 1) canvas.drawCircle(pixel(stroke.first), 5, ink);
    for (var i = 1; i < stroke.length; i++) {
      canvas.drawLine(pixel(stroke[i - 1]), pixel(stroke[i]), ink);
    }
  }
  final picture = recording.endRecording();
  try {
    final image = await picture.toImage(size, size);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
