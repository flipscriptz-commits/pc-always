// PC Always build 52: the small bar under the session toolbar (full screen,
// minimize, show/hide toolbar) is bigger; the toolbar itself is not.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcUiFont;
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester t,
        {required bool horizontal, VoidCallback? tap}) =>
    t.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: PcSessionBarButton(
          onPressed: tap ?? () {},
          horizontal: horizontal,
          child: const Tooltip(
              message: 'Fullscreen',
              child: Icon(Icons.fullscreen, size: kPcSessionBarIconSize)),
        ),
      ),
    ));

void main() {
  test('sizes: bar 30 (was 20), icons 26 (were 20), handle 24', () {
    expect(kPcSessionBarThickness, 30);
    expect(kPcSessionBarIconSize, 26);
    expect(kPcSessionBarDragIconSize, 24);
    expect(kPcSessionBarButtonLength, 34);
  });

  testWidgets('bar along the top: 34 x 30 button, whole box clicks',
      (tester) async {
    var taps = 0;
    await _pump(tester, horizontal: true, tap: () => taps++);
    final box = tester.getRect(find.byType(PcSessionBarButton));
    expect(box.size, const Size(34, 30));
    expect(tester.widget<Icon>(find.byIcon(Icons.fullscreen)).size, 26);
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await tester.tapAt(box.bottomRight - const Offset(2, 2));
    await tester.tapAt(box.center);
    expect(taps, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bar along a side: 30 x 34 button', (tester) async {
    await _pump(tester, horizontal: false);
    expect(tester.getRect(find.byType(PcSessionBarButton)).size,
        const Size(30, 34));
  });

  testWidgets('tooltip keeps the default size', (tester) async {
    await _pump(tester, horizontal: true);
    final tip = tester.widget<Tooltip>(find.byType(Tooltip));
    expect(tip.textStyle, isNull);
    expect(tip.height, isNull);
    expect(tip.padding, isNull);
  });

  group('full screen button words (build 53)', () {
    setUpAll(() async {
      final l = FontLoader(kPcUiFont);
      l.addFont(Future.value(ByteData.sublistView(
          File('assets/fonts/Inter-SemiBold.ttf').readAsBytesSync())));
      await l.load();
    });

    Future<void> pumpBar(WidgetTester t,
            {required bool fullscreen, required bool horizontal}) =>
        t.pumpWidget(MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: Flex(
              direction: horizontal ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              children: [
                PcSessionBarButton(
                  key: const ValueKey('fs'),
                  onPressed: () {},
                  horizontal: horizontal,
                  label: pcSessionBarFullscreenLabel(fullscreen),
                  child: Icon(
                      fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      size: kPcSessionBarIconSize),
                ),
                PcSessionBarButton(
                  key: const ValueKey('min'),
                  onPressed: () {},
                  horizontal: horizontal,
                  child: const Icon(Icons.remove, size: kPcSessionBarIconSize),
                ),
              ],
            ),
          ),
        ));

    test('words', () {
      expect(pcSessionBarFullscreenLabel(true), 'Exit full screen');
      expect(pcSessionBarFullscreenLabel(false), 'Full screen');
    });

    for (final fs in [true, false]) {
      testWidgets('along the top, ${fs ? 'in' : 'not in'} full screen',
          (tester) async {
        await pumpBar(tester, fullscreen: fs, horizontal: true);
        final words = pcSessionBarFullscreenLabel(fs);
        expect(find.text(words), findsOneWidget);
        final button = tester.getRect(find.byKey(const ValueKey('fs')));
        final text = tester.getRect(find.text(words));
        // Bar stays 30 px; words on one line, inside the button.
        expect(button.height, kPcSessionBarThickness);
        expect(text.height, lessThan(kPcSessionBarThickness));
        expect(text.left, greaterThanOrEqualTo(button.left));
        expect(text.right, lessThanOrEqualTo(button.right + .5));
        expect(button.width, greaterThan(kPcSessionBarButtonLength));
        // The other buttons keep 34 x 30.
        expect(tester.getSize(find.byKey(const ValueKey('min'))),
            const Size(34, 30));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('docked to a side: icon only, 30 x 34', (tester) async {
      await pumpBar(tester, fullscreen: true, horizontal: false);
      expect(find.text(kPcSessionBarExitLabel), findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('fs'))),
          const Size(30, 34));
      expect(tester.getSize(find.byKey(const ValueKey('min'))),
          const Size(30, 34));
    });
  });
}
