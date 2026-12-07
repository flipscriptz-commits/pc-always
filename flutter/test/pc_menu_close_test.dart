// PC Always: the X beside "Menu" in the gear panel.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('menu X: 22 px icon, whole 32 px square clicks', (tester) async {
    var closed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: PcMenuCloseButton(onClose: () => closed++, tooltip: 'Close'),
      ),
    ));
    expect(kPcMenuCloseIconSize, 22); // was 18
    expect(tester.widget<Icon>(find.byIcon(Icons.close_rounded)).size,
        kPcMenuCloseIconSize);
    final box = tester.getRect(find.byType(PcMenuCloseButton));
    expect(box.size, const Size(32, 32));
    // Corners of the square, outside the drawn icon, still close the menu.
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await tester.tapAt(box.bottomRight - const Offset(2, 2));
    await tester.tapAt(box.center);
    expect(closed, 3);
  });
}
