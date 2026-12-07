// PC Always: the session toolbar's "Exit full screen" pill.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcUiFont;
import 'package:flutter_hbb/desktop/widgets/pc_fullscreen_bar.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

Future<void> _pump(WidgetTester t, {required bool label, VoidCallback? tap}) =>
    t.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: PcExitFullscreenPill(
            showLabel: label, tooltip: 'Exit full screen', onPressed: tap ?? () {}),
      ),
    ));

void main() {
  setUpAll(() async {
    final l = FontLoader(kPcUiFont);
    l.addFont(Future.value(ByteData.sublistView(
        File('assets/fonts/Inter-SemiBold.ttf').readAsBytesSync())));
    await l.load();
  });

  test('yellow with near-black text: strong contrast', () {
    expect(_contrast(kPcExitFullscreenFill, kPcExitFullscreenInk),
        greaterThan(7)); // WCAG AAA
    expect(kPcExitFullscreenLabel, 'Exit full screen');
  });

  testWidgets('label beside the icon, compact, one line, tap exits',
      (tester) async {
    var taps = 0;
    await _pump(tester, label: true, tap: () => taps++);
    expect(find.text(kPcExitFullscreenLabel), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    final size = tester.getSize(find.byType(PcExitFullscreenPill));
    expect(size.height, 32); // same as the other toolbar buttons
    expect(size.width, lessThan(150)); // stays compact
    expect(tester.getSize(find.text(kPcExitFullscreenLabel)).height,
        lessThan(20)); // not wrapped
    final box = tester.widget<Container>(find.descendant(
        of: find.byType(PcExitFullscreenPill), matching: find.byType(Container)));
    expect((box.decoration as BoxDecoration).color, kPcExitFullscreenFill);
    expect(tester.widget<Text>(find.text(kPcExitFullscreenLabel)).style!.color,
        kPcExitFullscreenInk);
    await tester.tap(find.byType(PcExitFullscreenPill));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('side-docked toolbar: icon only, 32 px square', (tester) async {
    await _pump(tester, label: false);
    expect(find.text(kPcExitFullscreenLabel), findsNothing);
    expect(tester.getSize(find.byType(PcExitFullscreenPill)),
        const Size(32, 32));
  });

  testWidgets('never takes keyboard focus (keys stay with the remote PC)',
      (tester) async {
    await _pump(tester, label: true);
    await tester.tap(find.byType(PcExitFullscreenPill));
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus;
    expect(
        focused == null ||
            find
                .descendant(
                    of: find.byType(PcExitFullscreenPill),
                    matching: find.byWidgetPredicate(
                        (w) => w is Focus && w.focusNode == focused))
                .evaluate()
                .isEmpty,
        isTrue);
  });
}
