import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ifood/services/photo_quality.dart';
import 'package:ifood/widgets/food_image.dart';

Uint8List _jpg(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)));

void main() {
  testWidgets('no photo at all shows the dish card straight away', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: NetPhoto(url: '', fallback: DishPlaceholder(title: 'Suya', emoji: '🍢', from: Color(0xFF008751), to: Color(0xFFFFFFFF))),
    ));
    expect(find.text('Suya'), findsOneWidget);
    expect(find.text('🍢'), findsOneWidget);
  });

  test('uploads under 1000 px wide are rejected (rule 1)', () async {
    final small = await PhotoQuality.check(_jpg(800, 600));
    expect(small.ok, isFalse);
    expect(small.failed, [1]);
    final big = await PhotoQuality.check(_jpg(1200, 900));
    expect(big.ok, isTrue); // no AI check offline: size rule only
    expect(big.width, 1200);
  });
}
