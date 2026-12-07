// PC Always: the home screen's settings gear takes clicks on its whole square.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('gear: whole 40 px square clicks, look unchanged',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: PcGearButton(
            onSettings: () {},
            onRecent: () {},
            onOpen: () => opened++,
            tooltip: 'Settings'),
      ),
    ));
    expect(tester.widget<Icon>(find.byIcon(Icons.settings_outlined)).size, 24);
    final box = tester.getRect(find.byType(PcGearButton));
    expect(box.size, const Size(40, 40));
    // Corners of the square, outside the drawn gear, open the menu too.
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await tester.tapAt(box.topRight + const Offset(-2, 2));
    await tester.tapAt(box.bottomLeft + const Offset(2, -2));
    await tester.tapAt(box.bottomRight - const Offset(2, 2));
    await tester.tapAt(box.center);
    expect(opened, 5);
  });
}
