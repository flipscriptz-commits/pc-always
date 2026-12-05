import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tooltip shows just below the tile, right edges aligned',
      (tester) async {
    const msg = 'If you connect to a specific computer often, you can create '
        'a one-click icon for easy access. No PIN or code required.';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned(
            right: 14,
            top: 58,
            child: PcSideTooltip(
              message: msg,
              child: const SizedBox(
                  key: ValueKey('tile'), width: 240, height: 40),
            ),
          ),
        ]),
      ),
    ));
    expect(find.text(msg), findsNothing);
    final tile = tester.getRect(find.byKey(const ValueKey('tile')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tile.center);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(msg), findsOneWidget);
    // The text sits inside the tooltip's padding (12 across, 8 down).
    final tip = tester.getRect(find.text(msg));
    expect(tip.top, greaterThan(tile.bottom));
    expect(tip.top - tile.bottom, lessThan(20));
    expect(tip.right, lessThanOrEqualTo(tile.right));
    expect(tile.right - tip.right, lessThan(16));
    expect(tip.left, greaterThanOrEqualTo(0));
    // Leaving hides it.
    await mouse.moveTo(const Offset(5, 500));
    await tester.pump();
    expect(find.text(msg), findsNothing);
    await mouse.removePointer();
  });
}
