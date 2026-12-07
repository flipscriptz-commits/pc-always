// PC Always: the home screen's "★ Favorites" column (pc_tiles.dart).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart'
    show kPcCreateConnection;
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart'
    show kPcFavoritesWidth, kPcUiFont;
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('"last used" line', () {
    final now = DateTime(2026, 12, 3, 15);
    expect(pcLastUsedText(null, now), 'Not used yet');
    expect(pcLastUsedText(DateTime(2026, 12, 3, 9), now), 'Last used today');
    expect(pcLastUsedText(DateTime(2026, 12, 2, 23), now),
        'Last used yesterday');
    expect(pcLastUsedText(DateTime(2026, 11, 30), now),
        'Last used 3 days ago');
    expect(pcLastUsedText(DateTime(2026, 11, 22), now),
        'Last used 1 week ago');
    expect(pcLastUsedText(DateTime(2026, 11, 15), now),
        'Last used 2 weeks ago');
  });

  test('text follows the skin background (light or dark)', () {
    expect(pcTextOn(const Color(0xFF0A0A0A)), Colors.white);
    expect(pcTextOn(const Color(0xFFF4F4F4)), const Color(0xFF16181D));
  });

  test('favorites: every paired PC (older pairings too), minus removed', () {
    final ids = pcFavoriteIds(
      paired: ['111', '222', '333', '444', '555'],
      removed: {'333'},
      counts: {'444': 5, '222': 2},
      recent: ['555', '222', '111'],
      own: '111',
    );
    // Most used first, then most recent, then PCs not in Recent at all.
    expect(ids, ['444', '222', '555']);
  });

  test('short "last used" form for a narrow column', () {
    final now = DateTime(2026, 12, 3, 15);
    expect(pcLastUsedText(DateTime(2026, 12, 3, 9), now, short: true), 'Today');
    expect(pcLastUsedText(DateTime(2026, 12, 2), now, short: true), 'Yesterday');
    expect(pcLastUsedText(DateTime(2026, 11, 30), now, short: true), '3 days ago');
    expect(pcLastUsedText(DateTime(2026, 11, 25), now, short: true), '1 week ago');
    // The home column is always full width: never the short form there.
    expect(kPcFavoritesWidth < kPcFavoritesShortBelow, isFalse);
  });

  testWidgets('"Create One-Click Connection" is bigger and never cut off',
      (tester) async {
    final l = FontLoader(kPcUiFont);
    l.addFont(Future.value(ByteData.sublistView(
        File('assets/fonts/Inter-SemiBold.ttf').readAsBytesSync())));
    await l.load();
    expect(kPcCreateConnectionSize, 14.5); // was 12.5
    // Text room in the tile: column width - border 2 - padding 18 - icon 16
    // - gap 7. Home column (240), gear menu at its widest (260 - 28), and
    // narrower.
    for (final column in [kPcFavoritesWidth, 232.0, 200.0]) {
      final room = column - 2 - 18 - 16 - 7;
      await tester.pumpWidget(MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
              width: room,
              height: 40,
              child: const PcCreateConnectionLabel(color: Colors.amber)),
        ),
      ));
      final text = find.text(kPcCreateConnection);
      final style = tester.widget<Text>(text).style!;
      expect(style.fontSize, kPcCreateConnectionSize);
      expect(tester.widget<Text>(text).maxLines, 1);
      // Whole label inside the tile: not wrapped, not cut, no "...".
      final r = tester.getRect(text);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(room + .5));
      expect(r.height, lessThan(40));
      expect(tester.takeException(), isNull);
      // Still bigger than the old 12.5 in the home column and the menu.
      if (column >= 232) {
        final p = TextPainter(
            text: TextSpan(
                text: kPcCreateConnection,
                style: style.copyWith(fontSize: 12.5)),
            textDirection: TextDirection.ltr)
          ..layout();
        expect(r.width, greaterThan(p.width + 8));
      }
    }
  });

  // Build 54: the Rename button fits in the 240 px home column.
  testWidgets('a tile with Rename still fits the 240 px column',
      (tester) async {
    tester.view.physicalSize = const Size(600, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final name in ['Office', '***REMOVED***', 'A very long computer name']) {
      for (final online in [true, false]) {
        await tester.pumpWidget(MaterialApp(
            home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: kPcFavoritesWidth,
                    child: pcFavTileForTest(
                        name: name, online: online, onRename: () {})))));
        expect(tester.takeException(), isNull, reason: '$name: no overflow');
        final tile = Rect.fromLTWH(0, 0, kPcFavoritesWidth, kPcFavTileHeight);
        final pencil = tester.getRect(find.byIcon(Icons.edit_outlined));
        final status = tester.getRect(find.text(online ? 'Online' : 'Offline'));
        for (final r in [pencil, status]) {
          expect(tile.contains(r.topLeft) && tile.contains(r.bottomRight - const Offset(.01, .01)),
              isTrue,
              reason: '$name: $r inside the tile');
        }
        expect(pencil.right, lessThan(status.left));
        expect(tester.getSize(find.byType(SizedBox).first).width,
            kPcFavoritesWidth);
      }
    }
  });
}
