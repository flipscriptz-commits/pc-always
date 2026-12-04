// PC Always: the home window's minimum size (pcHomeMinBody in
// pc_always_widgets.dart), from the sizes the widgets were laid out at.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const column = Size(360, 170);
  const status = Size(400, 22);
  const favorites = Size(kPcFavoritesWidth, 150);

  Size min({Size cards = Size.zero, Size fav = favorites, Size st = status}) =>
      pcHomeMinBody(column: column, cards: cards, favorites: fav, status: st);

  test('room for Favorites beside the centred column, at full width', () {
    final m = min();
    // Right of the centred column: Favorites, its margin and a gap.
    expect((m.width - column.width) / 2,
        greaterThanOrEqualTo(kPcFavoritesWidth + kPcFavoritesRight + kPcMinGap));
  });

  test('the column clears the title bar and the status line', () {
    final m = min();
    final top = (m.height - column.height) / 2;
    final bottom = (m.height + column.height) / 2;
    expect(top, greaterThanOrEqualTo(kPcCaptionHeight + kPcMinGap));
    expect(bottom,
        lessThanOrEqualTo(m.height - kPcStatusBottom - status.height - kPcMinGap));
  });

  test('the key art keeps its own minimum size', () {
    expect(PcKeyArt.fullSizeAt(min()), isTrue);
  });

  test('more Favorites, prompt cards or a longer status make it bigger', () {
    final base = min();
    expect(min(fav: const Size(kPcFavoritesWidth, 400)).height,
        greaterThan(base.height));
    expect(min(cards: const Size(420, 120)).height, greaterThan(base.height));
    expect(min(st: const Size(900, 22)).width, greaterThan(base.width));
  });

  test('a long status never runs under Favorites', () {
    const long = Size(700, 22);
    final m = min(st: long);
    final statusRight = kPcStatusLeft + long.width;
    final favLeft = m.width - kPcFavoritesRight - kPcFavoritesWidth;
    final favBottom = kPcFavoritesTop + favorites.height;
    final statusTop = m.height - kPcStatusBottom - long.height;
    expect(statusRight + kPcMinGap <= favLeft || favBottom + kPcMinGap <= statusTop,
        isTrue);
  });
}
