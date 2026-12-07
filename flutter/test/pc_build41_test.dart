// Build 41: the Uninstall screen (tick box, tooltip, result states) and the
// splash logo, variant C (traced outlines, outline + faint glow behind PC).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/pc_uninstall_page.dart';
import 'package:flutter_hbb/desktop/widgets/pc_welcome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<List<bool>> pumpBody(WidgetTester tester,
      {bool msi = false,
      PcUninstallResult result = const PcUninstallResult(ok: true),
      List<String>? closed}) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: PcUninstallBody(
        msi: msi,
        onUninstall: (wipe) async {
          calls.add(wipe);
          return result;
        },
        onClose: () => closed?.add('closed'),
      ),
    ));
    return calls;
  }

  Checkbox box(WidgetTester tester) =>
      tester.widget<Checkbox>(find.byType(Checkbox));

  testWidgets('uninstall: box unticked by default, exact label and tooltip',
      (tester) async {
    await pumpBody(tester);
    expect(find.text('Uninstall PC Always'), findsOneWidget);
    expect(find.text('Remove all settings, start fresh'), findsOneWidget);
    expect(box(tester).value, isFalse);
    expect(
        kPcWipeTooltip,
        "Removes this PC's PIN, pairings and all One-Click Favorites. "
        'Cannot be undone.');
    final tip = tester.widget<Tooltip>(find.ancestor(
        of: find.byKey(const ValueKey('pc-wipe')),
        matching: find.byType(Tooltip)));
    expect(tip.message, kPcWipeTooltip);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Uninstall'), findsOneWidget);
  });

  testWidgets('uninstall: unticked keeps settings (no wipe)', (tester) async {
    final calls = await pumpBody(tester);
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    expect(calls, [false]);
    expect(find.text('PC Always was uninstalled'), findsOneWidget);
    expect(find.text('Your settings were kept for a reinstall.'), findsOneWidget);
    expect(find.text('This PC keeps the same code.'), findsNothing);
  });

  testWidgets('uninstall: ticked asks for the wipe', (tester) async {
    final calls = await pumpBody(tester);
    await tester.tap(find.text('Remove all settings, start fresh'));
    await tester.pump();
    expect(box(tester).value, isTrue);
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    expect(calls, [true]);
    expect(find.text('All settings were removed. A new install starts fresh.'),
        findsOneWidget);
    // Build 43: the code comes from the network card and stays the same.
    expect(find.text('This PC keeps the same code.'), findsOneWidget);
  });

  testWidgets('uninstall: Cancel closes and removes nothing', (tester) async {
    final closed = <String>[];
    final calls = await pumpBody(tester, closed: closed);
    await tester.tap(find.text('Remove all settings, start fresh'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(closed, ['closed']);
  });

  testWidgets('uninstall: "some files could not be removed" lists them',
      (tester) async {
    const left =
        r'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlways';
    final closed = <String>[];
    await pumpBody(tester,
        closed: closed,
        result: const PcUninstallResult(ok: true, left: [left]));
    await tester.tap(find.text('Remove all settings, start fresh'));
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    expect(find.text('Some files could not be removed:'), findsOneWidget);
    expect(find.text(left), findsOneWidget);
    await tester.tap(find.text('Close'));
    expect(closed, ['closed']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uninstall: a removal that did not run stays on the options',
      (tester) async {
    await pumpBody(tester, result: const PcUninstallResult(ok: false));
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    expect(find.text("Uninstall didn't run. Try again."), findsOneWidget);
    expect(find.text('Uninstall PC Always'), findsOneWidget);
  });

  testWidgets('uninstall: an MSI install has no tick box and never wipes',
      (tester) async {
    final calls = await pumpBody(tester, msi: true);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Remove all settings, start fresh'), findsNothing);
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    expect(calls, [false]);
  });

  test('uninstall: result parsing', () {
    final r = PcUninstallResult.parse('{"ok":true,"left":["a","b"]}');
    expect(r.ok, isTrue);
    expect(r.left, ['a', 'b']);
    expect(PcUninstallResult.parse('nonsense').ok, isFalse);
  });

  test('splash C: traced outlines, black PC with white outline, white ALWAYS',
      () {
    final logo = File(kPcSplashLogoAsset).readAsStringSync();
    final glow = File(kPcSplashGlowAsset).readAsStringSync();
    expect(logo.contains('<text'), isFalse, reason: 'outlines, no font');
    final paths = RegExp(r'<path ([^>]*)').allMatches(logo).toList();
    expect(paths.length, 3);
    // Outline (white stroke) first, then black PC on top, then white ALWAYS.
    expect(paths[0].group(1), contains('stroke="#ffffff"'));
    expect(paths[1].group(1), contains('fill="#000000"'));
    expect(paths[2].group(1), contains('fill="#ffffff"'));
    // The glow is the same PC shape in the same frame.
    String d(String a) => RegExp(r'd="([^"]*)"').firstMatch(a)!.group(1)!;
    final glowPath = RegExp(r'<path ([^>]*)').firstMatch(glow)!.group(1)!;
    expect(d(glowPath), d(paths[1].group(1)!));
    String box(String s) =>
        RegExp(r'viewBox="([^"]*)"').firstMatch(s)!.group(1)!;
    expect(box(glow), box(logo));
  });

  testWidgets('splash C: faint glow sits behind the logo', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Center(child: PcSplashLogo(width: 420))));
    final stack = tester.widget<Stack>(find.descendant(
        of: find.byType(PcSplashLogo), matching: find.byType(Stack)));
    expect(stack.children.length, 2);
    final glow = find.byKey(const ValueKey('pc-splash-glow'));
    expect(glow, findsOneWidget);
    expect(tester.widget<Opacity>(glow).opacity, kPcSplashGlowOpacity);
    expect(kPcSplashGlowOpacity, lessThan(.5), reason: 'faint');
    // Behind: the glow is the Stack's first child.
    expect(find.descendant(of: find.byWidget(stack.children.first), matching: glow),
        findsOneWidget);
    expect(find.byType(ImageFiltered), findsOneWidget);
  });
}
