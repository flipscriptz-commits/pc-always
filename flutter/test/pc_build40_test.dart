// PC Always build 40: the name step covers the session window (remote screen
// hidden, no clicks through) until Save or Skip.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/install_page.dart'
    show PcInstallCentred, PcInstallUpdatingBody;
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart';
import 'package:flutter_hbb/desktop/widgets/pc_welcome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('name step: dark panel in front, nothing reaches the session',
      (tester) async {
    var taps = 0;
    Widget page() => MaterialApp(
          home: Scaffold(
            body: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const Center(child: Text('REMOTE SCREEN')),
                ),
              ),
              const PcNameCover(peerId: '123456789'),
            ]),
          ),
        );
    await tester.pumpWidget(page());
    // No name step: the session is untouched.
    expect(find.text('Name this PC'), findsNothing);
    await tester.tap(find.text('REMOTE SCREEN'));
    expect(taps, 1);

    pcNameAsk.value = {'123456789': 'OFFICE-PC'};
    await tester.pump();
    expect(find.text('Name this PC'), findsOneWidget);
    // Pre-filled with the PC's Windows name.
    expect(find.widgetWithText(TextField, 'OFFICE-PC'), findsOneWidget);
    // A click anywhere on the panel goes no further.
    await tester.tapAt(const Offset(5, 5));
    expect(taps, 1);
    // Another PC's name step is not shown here.
    pcNameAsk.value = {'987654321': 'OTHER'};
    await tester.pump();
    expect(find.text('Name this PC'), findsNothing);
    pcNameAsk.value = {};
  });

  testWidgets('panel is there before the PC PIN is accepted (add, Remember)',
      (tester) async {
    var taps = 0;
    // The session window of a PC being added with Remember: covered from
    // the start (before login, before any remote frame).
    pcAddCover.value = {'123456789'};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const Center(child: Text('REMOTE SCREEN')),
            ),
          ),
          const PcNameCover(peerId: '123456789'),
        ]),
      ),
    ));
    // Plain panel during the PC PIN step: no name box yet, nothing through.
    expect(find.text('Name this PC'), findsNothing);
    await tester.tapAt(const Offset(400, 300));
    expect(taps, 0);
    final panel = tester.getRect(find.descendant(
        of: find.byType(PcNameCover), matching: find.byType(Container)));
    expect(panel, tester.getRect(find.byType(Stack).first));
    // PIN accepted: the name box appears on the same panel.
    pcNameAsk.value = {'123456789': 'OFFICE-PC'};
    await tester.pump();
    expect(find.text('Name this PC'), findsOneWidget);
    expect(taps, 0);
    pcNameAsk.value = {};
    pcAddCover.value = {};
    await tester.pump();
    // Lifted: the session takes clicks again.
    await tester.tapAt(const Offset(400, 300));
    expect(taps, 1);
  });

  testWidgets('no panel for a session that is not an add', (tester) async {
    pcAddCover.value = {};
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Stack(children: [PcNameCover(peerId: '123456789')]))));
    expect(find.descendant(
            of: find.byType(PcNameCover), matching: find.byType(Container)),
        findsNothing);
  });

  test('splash logo: full size in a wide window, never wider than fits', () {
    expect(pcSplashLogoWidth(2000), kPcSplashLogoWidth);
    for (final w in [560.0, 400.0, 300.0]) {
      final logo = pcSplashLogoWidth(w);
      expect(logo, lessThan(kPcSplashLogoWidth));
      // Padded logo at the largest zoom stays inside the window's margins.
      expect((logo + 24) * PcWelcomeSplash.maxZoom, lessThanOrEqualTo(w - 48));
    }
    expect(pcSplashLogoWidth(10), 0);
  });

  // The installer's options page: centred top to bottom, scrolling when it
  // is taller than the window.
  Future<void> pumpInstaller(WidgetTester tester, Size area, double content,
      {double width = 600}) async {
    tester.view.physicalSize = area;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PcInstallCentred(
          top: 46,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(key: const ValueKey('block'), width: width,
                  height: content),
            ],
          ),
        ),
      ),
    ));
  }

  for (final area in [const Size(800, 600), const Size(1920, 1040)]) {
    testWidgets('installer: content centred top to bottom at $area',
        (tester) async {
      await pumpInstaller(tester, area, 380);
      final r = tester.getRect(find.byKey(const ValueKey('block')));
      // Equal space above (below the 46 px title strip) and below.
      expect(r.top - 46, closeTo(area.height - r.bottom, .5));
      expect(r.left, 0); // left-aligned as before
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('installer: taller than the window, it scrolls (no overflow)',
      (tester) async {
    await pumpInstaller(tester, const Size(800, 300), 520);
    expect(tester.takeException(), isNull);
    final block = find.byKey(const ValueKey('block'));
    // Starts just below the title strip, no centring.
    expect(tester.getRect(block).top, 46);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    // Scrolled to the end: the block's bottom is the window's bottom.
    expect(tester.getRect(block).bottom, closeTo(300, .5));
  });

  for (final area in [const Size(800, 600), const Size(1920, 1040)]) {
    testWidgets('installer: Updating screen centred below the strip at $area',
        (tester) async {
      tester.view.physicalSize = area;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: PcInstallCentred(top: 46, child: PcInstallUpdatingBody()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));
      final r = tester.getRect(find
          .ancestor(
              of: find.text('Updating PC Always'), matching: find.byType(Column))
          .first);
      expect(r.top - 46, closeTo(area.height - r.bottom, .5));
      expect(r.left, closeTo(area.width - r.right, .5));
      expect(tester.takeException(), isNull);
    });
  }
}
