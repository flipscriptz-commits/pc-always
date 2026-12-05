// PC Always build 37: hover lines over a field, the keycap Connect button,
// the 15 px update banner and the favourites heading.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadInter() async {
  final l = FontLoader(kPcUiFont);
  for (final f in [
    'Inter-Regular.ttf',
    'Inter-Medium.ttf',
    'Inter-SemiBold.ttf',
    'Inter-Bold.ttf',
    'Inter-ExtraBold.ttf'
  ]) {
    l.addFont(Future.value(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('hover line over a field: shows below, clicks reach the field',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 60,
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                ),
              ),
              const Center(
                child: PcSideTooltip(
                  message: 'Remote computer',
                  opaque: false,
                  targetAnchor: Alignment.bottomCenter,
                  followerAnchor: Alignment.topCenter,
                  offset: Offset(0, 14),
                  child: IgnorePointer(child: Text('Enter PC code')),
                ),
              ),
            ]),
          ),
        ),
      ),
    ));
    final title = tester.getRect(find.text('Enter PC code'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(title.center);
    await tester.pump(const Duration(milliseconds: 600));
    final tip = tester.getRect(find.text('Remote computer'));
    expect(tip.top, greaterThan(title.bottom + 14));
    expect((tip.center.dx - title.center.dx).abs(), lessThan(1));
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.text('Remote computer'), findsNothing);
    await mouse.removePointer();
    // A click on the title still reaches the field under it.
    await tester.tapAt(title.center);
    expect(taps, 1);
  });

  testWidgets('keycap Connect: click, Enter, press, disabled', (tester) async {
    var n = 0;
    Future<void> pump(VoidCallback? cb) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: PcConnectButton(onPressed: cb)))));
    await pump(() => n++);
    final key = find.byType(PcConnectButton);
    expect(tester.getSize(key.first).height, greaterThanOrEqualTo(50));
    final face = find.ancestor(
        of: find.text('Connect'), matching: find.byType(AnimatedPositioned));
    final up = tester.getTopLeft(face).dy;
    final g = await tester.startGesture(tester.getCenter(find.text('Connect')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(face).dy, greaterThan(up + 3));
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(n, 1);
    expect(tester.getTopLeft(face).dy, up);
    // Keyboard: Tab to it, Enter.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 200));
    expect(n, 2);
    // Disabled: nothing happens.
    await pump(null);
    await tester.tap(find.text('Connect'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(n, 2);
  });

  testWidgets('update banner: 15 px, one line, fits the 420 px slot',
      (tester) async {
    await _loadInter();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 420,
            child: PcNoticeCard(
                title: '',
                text: 'An older version of PC Always is installed.',
                button: 'Update',
                oneLine: true,
                onPressed: () {}),
          ),
        ),
      ),
    ));
    final text = find.byKey(const ValueKey('pc-notice-text'));
    expect(tester.widget<Text>(text).style!.fontSize, greaterThanOrEqualTo(15));
    // Laid out at full size: not scaled down, not wrapped.
    final fitted = find.ancestor(of: text, matching: find.byType(FittedBox));
    expect(tester.getSize(fitted).width,
        moreOrLessEquals(tester.getSize(text).width, epsilon: .5));
    expect(tester.getSize(text).height, lessThan(15 * 1.3 + 2));
    expect(tester.takeException(), isNull);
  });

  test('favourites heading reads "One-Click / Favorites" and fits', () {
    expect(kPcFavoritesHeading, 'One-Click / Favorites');
  });

  testWidgets('favourites heading fits the column at minimum', (tester) async {
    await _loadInter();
    final p = TextPainter(
        text: const TextSpan(
            text: kPcFavoritesHeading,
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3)),
        textDirection: TextDirection.ltr)
      ..layout();
    // Star (13) and gap (4) before it, in the 240 px column.
    expect(p.width + 17, lessThan(kPcFavoritesWidth - 4));
  });
}
