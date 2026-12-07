// Build 43: PC codes in the code font (Bahnschrift: plain narrow zero, Segoe UI
// fallback), the Choose a PC PIN
// screen's placeholder, explainer and "Not now" sizes.

import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcCodeFallback, kPcCodeFont, kPcMonoFont, kPcUiFont;
import 'dart:io';
import 'package:flutter_hbb/desktop/widgets/pc_pin_setup.dart';
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('code font: Bahnschrift by family name, Segoe UI fallback', () {
    expect(kPcCodeFont, 'Bahnschrift');
    expect(kPcCodeFallback, ['Segoe UI']);
    // Every PC code style names the fallback; About and the problem report
    // (not PC codes) keep the fixed-width font.
    for (final f in [
      'lib/desktop/pages/connection_page.dart',
      'lib/desktop/widgets/pc_always_widgets.dart',
      'lib/desktop/widgets/pc_code_card.dart',
      'lib/desktop/widgets/pc_pin_setup.dart',
      'lib/desktop/widgets/pc_stick_lock.dart',
      'lib/desktop/widgets/pc_tiles.dart',
    ]) {
      final src = File(f).readAsStringSync();
      final uses = RegExp(
              r'fontFamily: (kPcCodeFont|pcFontFor\([^)]*\)),\s*fontFamilyFallback: kPcCodeFallback')
          .allMatches(src)
          .length;
      final all = RegExp(r'fontFamily: (kPcCodeFont|pcFontFor\()')
          .allMatches(src)
          .length;
      expect(uses, all, reason: f);
      expect(all, greaterThan(0), reason: f);
    }
    for (final f in [
      'lib/desktop/widgets/pc_about.dart',
      'lib/desktop/widgets/pc_report.dart'
    ]) {
      final src = File(f).readAsStringSync();
      expect(src.contains('kPcCodeFont'), isFalse, reason: f);
      expect(src.contains('kPcMonoFont'), isTrue, reason: f);
    }
    expect(kPcMonoFont, 'JetBrainsMono');
  });

  test('PC codes use the code font, names the UI font', () {
    for (final s in ['***REMOVED***', '***REMOVED***', '1 234 567 890']) {
      expect(pcIsCodeText(s), isTrue, reason: s);
      expect(pcFontFor(s), kPcCodeFont);
    }
    for (final s in ['Office PC', 'PC 2', 'DESKTOP-8H0', '', ' ']) {
      expect(pcIsCodeText(s), isFalse, reason: s);
      expect(pcFontFor(s), kPcUiFont);
    }
  });

  test('PIN screen: six-dash placeholder, larger explainer and Not now', () {
    expect(kPcPinPlaceholder.runes.length, 6);
    expect(kPcPinPlaceholder.runes.toSet().length, 1);
    expect(kPcPinExplainerSize, greaterThan(13));
    expect(kPcPinLaterSize, greaterThan(12.5));
  });

  testWidgets('PIN screen: "PIN must be 6 digits" on hover over each box',
      (tester) async {
    tester.view.physicalSize = const Size(1120, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PcPinSetupPage(onDone: () {}, onLater: () {}))));
    await tester.pump();
    final tips = tester
        .widgetList<Tooltip>(find.byType(Tooltip))
        .where((t) => t.message == 'PIN must be 6 digits');
    expect(tips.length, 2); // PC PIN and Type it again
    for (final t in tips) {
      expect(
          find.descendant(
              of: find.byWidget(t), matching: find.byType(TextField)),
          findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
