// Build 44: how the Uninstall screen closes. The Close button and the
// window's X / Alt+F4 each reach the cleanup (with their own source for
// %TEMP%\PCAlways-cleanup.log); X / Alt+F4 while Uninstall runs is ignored.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/pc_uninstall_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  late List<String> closed;
  late ValueNotifier<bool> busy;
  late Completer<PcUninstallResult> running;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    closed = [];
    busy = ValueNotifier(false);
    running = Completer();
    await tester.pumpWidget(MaterialApp(
      home: PcUninstallBody(
        onUninstall: (_) => running.future,
        onClose: () => closed.add('button'),
        onWindowClosed: () => closed.add('window'),
        busy: busy,
      ),
    ));
  }

  WindowListener screen(WidgetTester tester) =>
      tester.state(find.byType(PcUninstallBody)) as WindowListener;

  testWidgets('X / Alt+F4 while Uninstall runs is ignored', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Uninstall'));
    await tester.pump();
    expect(busy.value, isTrue);
    screen(tester).onWindowClose();
    await tester.pump(const Duration(milliseconds: 400)); // the re-show
    expect(closed, isEmpty);
    running.complete(const PcUninstallResult(ok: true));
    await tester.pumpAndSettle();
    expect(busy.value, isFalse);
    expect(find.text('PC Always was uninstalled'), findsOneWidget);
    // Afterwards the X closes, as the window (its own log source).
    screen(tester).onWindowClose();
    expect(closed, ['window']);
  });

  testWidgets('Close button and X reach the cleanup, each named',
      (tester) async {
    await pump(tester);
    running.complete(const PcUninstallResult(ok: true));
    await tester.tap(find.text('Uninstall'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    screen(tester).onWindowClose();
    expect(closed, ['button', 'window']);
  });

  testWidgets('without onWindowClosed, X falls back to onClose',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: PcUninstallBody(
          onUninstall: (_) async => const PcUninstallResult(ok: true),
          onClose: () => calls.add('close')),
    ));
    screen(tester).onWindowClose();
    expect(calls, ['close']);
  });

  test('cleanup log name matches the Rust side', () {
    expect(kPcCleanupLog, 'PCAlways-cleanup.log');
  });
}
