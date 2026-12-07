// PC Always build 54: the Rename button on One-Click Favorite tiles
// (pc_tiles.dart).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcFavoritesWidth;
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '***REMOVED***';
  const windows = 'DESKTOP-MAIN';
  // The vault, in memory (the real one needs the Rust side).
  var store = '{}';
  setUp(() {
    store = '{}';
    pcFavMetaLoad = () => store;
    pcFavMetaSave = (v) => store = v;
    pcSaveRename = (_, __) async {};
  });

  bool button({String alias = '', String hostname = windows}) =>
      pcRenameButtonFor(id, alias: alias, hostname: hostname);

  group('which tiles show Rename', () {
    test('a tile made with "+ Add a PC" and named in "Name this PC"', () {
      pcMarkNameChecked(id); // what pcSavePcName does
      expect(button(alias: 'Office'), isTrue);
    });

    test('a tile made with "+ Add a PC", Skip (the Windows name)', () {
      expect(button(alias: windows), isTrue);
    });

    test('a tile made from "Save as One-Click Favorite?" (any name)', () {
      pcMarkNameChecked('***REMOVED***'); // the card's code, with spaces
      expect(button(alias: 'My laptop'), isTrue);
      expect(pcRenameButtonFor('987654321', alias: '987 654 321'), isTrue,
          reason: 'saved with the pre-filled code');
    });

    test('connecting never removes it', () async {
      pcMarkNameChecked(id);
      expect(button(alias: 'Office'), isTrue);
      await pcCountUse(id);
      await pcCountUse(id);
      expect(button(alias: 'Office'), isTrue);
      final j = json.decode(store) as Map;
      expect(j['counts'][id], 2, reason: 'counts still saved');
    });

    test('Rename then Save removes it for good, other tiles keep theirs', () {
      pcMarkNameChecked(id);
      pcMarkRenamed(id);
      expect(button(alias: 'Office'), isFalse);
      // Even renamed back to its code.
      expect(button(alias: id), isFalse);
      expect(pcRenameButtonFor('111222333', alias: ''), isTrue);
    });

    test('the flag survives a restart (read back from the saved data)', () {
      pcMarkRenamed(id);
      final saved = store;
      // A new start: everything comes from the saved data again.
      store = '{}';
      expect(button(alias: windows), isTrue, reason: 'nothing saved: new');
      store = saved;
      expect(button(alias: windows), isFalse);
      expect((json.decode(store) as Map)['renamed'], contains(id));
    });

    group('tiles from before build 54', () {
      test('named by the code (with or without spaces) or none: button', () {
        expect(button(alias: ''), isTrue);
        expect(pcRenameButtonFor('111222333', alias: '111 222 333'), isTrue);
        expect(pcRenameButtonFor('444555666', alias: '444555666'), isTrue);
      });

      test('named by the Windows name (any case): button', () {
        expect(button(alias: 'desktop-main'), isTrue);
      });

      test('a custom name: no button, and it stays that way', () {
        expect(button(alias: 'Mum\'s PC'), isFalse);
        // Decided once: a later name change elsewhere does not bring it back.
        expect(button(alias: ''), isFalse);
      });

      test('a code-named tile, decided once, keeps it after a card name', () {
        expect(button(alias: ''), isTrue);
        expect(button(alias: 'Office'), isTrue);
      });

      test('details not loaded yet: button, nothing decided', () {
        expect(pcRenameButtonFor(id, known: false), isTrue);
        expect(button(alias: 'Custom'), isFalse,
            reason: 'decided from the real name once it is loaded');
      });
    });

    // Build 54 fix (installer 55): removing a tile resets its Rename state.
    group('removed and added again', () {
      test('Rename > Save, remove, re-add from the card: button back', () {
        pcMarkNameChecked(id);
        pcMarkRenamed(id);
        expect(button(alias: 'Office'), isFalse);
        pcRemoveFavorite(id);
        // "Save as One-Click Favorite?": held out, then Save names it.
        pcRemoveFavorite(id); // the card's hold-out
        pcMarkNameChecked(id); // pcSavePcName
        pcRestoreFavorite(id);
        expect(button(alias: 'Office'), isTrue);
        final j = json.decode(store) as Map;
        expect(j['renamed'], isNot(contains(id)));
        expect(j['removed'], isNot(contains(id)));
      });

      test('custom-named tile from before build 54, removed, re-added with '
          'a custom name: button back', () {
        expect(button(alias: 'Mum\'s PC'), isFalse); // first load
        pcRemoveFavorite('***REMOVED***'); // spaces as shown
        pcMarkNameChecked(id); // card or Name this PC, custom name
        pcRestoreFavorite(id);
        expect(button(alias: 'Kitchen'), isTrue);
      });

      test('removal clears only that tile', () {
        pcMarkRenamed(id);
        pcMarkRenamed('111222333');
        pcRemoveFavorite(id);
        expect(pcRenameButtonFor('111222333', alias: 'Den'), isFalse);
      });
    });

    test('older Favorites data keeps its counts and removals', () {
      store = json.encode({
        'counts': {id: 3},
        'last': {id: 5},
        'removed': ['111222333'],
      });
      pcMarkRenamed(id);
      final j = json.decode(store) as Map;
      expect(j['counts'][id], 3);
      expect(j['last'][id], 5);
      expect(j['removed'], ['111222333']);
    });
  });

  group('Rename this PC dialog', () {
    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => pcRenamePeer(context, id, windows),
                  child: const Text('open'))),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Rename this PC'), findsOneWidget);
    }

    testWidgets('Cancel keeps the button', (tester) async {
      pcMarkNameChecked(id);
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Office');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(button(alias: windows), isTrue);
    });

    testWidgets('Save removes it and saves the name', (tester) async {
      String? saved;
      pcSaveRename = (i, n) async => saved = '$i=$n';
      pcMarkNameChecked(id);
      await open(tester);
      await tester.enterText(find.byType(TextField), ' Office ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, '$id=Office');
      expect(button(alias: 'Office'), isFalse);
    });
  });

  group('the tile', () {
    Future<void> pump(WidgetTester tester, Widget tile) async {
      tester.view.physicalSize = const Size(600, 200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: kPcFavoritesWidth, child: tile)))));
    }

    testWidgets('pencil between the name and Online, tooltip "Rename"',
        (tester) async {
      var renamed = 0, connected = 0;
      await pump(
          tester,
          pcFavTileForTest(
              name: 'Office',
              onTap: () => connected++,
              onRename: () => renamed++));
      final pencil = find.byIcon(Icons.edit_outlined);
      expect(pencil, findsOneWidget);
      expect(find.byTooltip('Rename'), findsOneWidget);
      final name = tester.getRect(find.text('Office'));
      final status = tester.getRect(find.text('Online'));
      final p = tester.getRect(pencil);
      expect(p.left, greaterThan(name.right));
      expect(p.right, lessThan(status.left));
      // Its click renames, never connects.
      await tester.tap(pencil);
      expect(renamed, 1);
      expect(connected, 0);
      await tester.tap(find.text('Office'));
      expect(connected, 1);
    });

    testWidgets('no pencil once renamed (or on a demo tile)', (tester) async {
      await pump(tester, pcFavTileForTest(name: 'Office'));
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byTooltip('Rename'), findsNothing);
    });
  });
}
