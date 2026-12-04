// PC Always: the home screen's "★ Favorites" column (pc_tiles.dart).
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_tiles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('about 240px at 900x600, hidden when there is no room', () {
    expect(pcFavoritesWidth(900), 240);
    expect(pcFavoritesWidth(1400), 240);
    expect(pcFavoritesWidth(800), closeTo(192, .01));
    expect(pcFavoritesWidth(700), 0);
  });

  test('compact layout: same top-right column when wide enough, else hidden',
      () {
    // Beside the 290px compact column (a wide, short window).
    expect(pcFavoritesWidth(900, column: 290), 240);
    expect(pcFavoritesWidth(640, column: 290), 0);
    // Shrinks smoothly instead of jumping somewhere else.
    expect(pcFavoritesWidth(660, column: 290), closeTo(157, .01));
  });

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
    expect(pcFavoritesWidth(800) < kPcFavoritesShortBelow, isTrue);
    expect(pcFavoritesWidth(900) < kPcFavoritesShortBelow, isFalse);
  });
}
