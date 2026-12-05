import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('link icon: hover line and click', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: PcLinkIcon(focused: false, onTap: () => taps++),
        ),
      ),
    ));
    expect(find.text(kPcLinkIconTip), findsNothing);
    final icon = tester.getCenter(find.byIcon(Icons.link_rounded));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(icon);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(kPcLinkIconTip), findsOneWidget);
    await mouse.removePointer();
    await tester.tap(find.byIcon(Icons.link_rounded));
    expect(taps, 1);
    await tester.pumpAndSettle();
  });
}
