// PC Always: the home screen's settings gear sits on the left of the title
// bar, just right of the "PC Always" logo.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _load(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('gear starts just right of the title bar logo', (tester) async {
    await _load(kPcBrandFont, ['Poppins-ExtraBoldItalic.ttf']);
    await _load(kPcUiFont, ['Inter-SemiBold.ttf']);
    await tester.pumpWidget(const MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: PcAlwaysLogo(scale: kPcCaptionLogoScale, bright: true),
      ),
    ));
    final drawn = tester.getSize(find.byType(PcAlwaysLogo)).width;
    // The worked-out width matches the logo as laid out.
    expect(PcAlwaysLogo.width(kPcCaptionLogoScale),
        moreOrLessEquals(drawn, epsilon: .5));
    final logoEnd = kPcCaptionLogoLeft +
        drawn -
        PcAlwaysLogo.trailingSpace(kPcCaptionLogoScale);
    // 40 px box, 24 px gear in its centre: the gear itself starts 8 px in.
    final gearDrawn = pcGearLeft() + 8;
    expect(gearDrawn - logoEnd, moreOrLessEquals(12, epsilon: .5));
    // Well clear of the window buttons in the smallest window (908 px).
    expect(pcGearLeft() + 40, lessThan(908 - kPcCaptionButtonsWidth));
  });
}
