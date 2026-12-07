// PC Always build 52: the small bar under the session toolbar (full screen,
// minimize, show/hide toolbar) is bigger; the toolbar itself is not.
import 'package:flutter/material.dart';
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
}
