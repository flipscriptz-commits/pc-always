// PC Always: the home window's minimum size (pcHomeMinBody in
// pc_always_widgets.dart), from the sizes the widgets were laid out at.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const column = Size(kPcHomeBlockWidth, 320);
  const status = Size(400, 22);
  const favorites = Size(kPcFavoritesWidth, 150);

  const ownCode = Size(310, 32);

  Size min({Size cards = Size.zero, Size fav = favorites, Size st = status}) =>
      pcHomeMinBody(
          column: column,
          cards: cards,
          favorites: fav,
          status: st,
          ownCode: ownCode);

  test('"Your code" (bottom right) clears the status line and Favorites', () {
    final m = min();
    expect(m.width,
        greaterThanOrEqualTo(kPcStatusLeft + status.width + kPcMinGap +
            ownCode.width + kPcOwnCodeRight));
    expect(m.height,
        greaterThanOrEqualTo(kPcFavoritesTop + favorites.height + kPcMinGap +
            ownCode.height + kPcOwnCodeBottom));
  });

  test('room for Favorites beside the centred column, at full width', () {
    final m = min();
    // Right of the centred column (at its smallest scale): Favorites, its
    // margin and a gap.
    expect((m.width - column.width * kPcBlockMinScale) / 2,
        greaterThanOrEqualTo(kPcFavoritesWidth + kPcFavoritesRight + kPcMinGap));
  });

  test('the column clears the title bar and the status line', () {
    final m = min();
    // At its smallest scale, centred 10% of the height below the middle.
    final h = column.height * kPcBlockMinScale;
    final mid = m.height * (.5 + kPcColumnDrop) - kPcColumnLift;
    final top = mid - h / 2;
    final bottom = mid + h / 2;
    expect(top, greaterThanOrEqualTo(kPcCaptionHeight + kPcMinGap));
    expect(bottom,
        lessThanOrEqualTo(m.height - kPcStatusBottom - status.height - kPcMinGap));
  });

  test('the background key is fully visible, clear of the code column and '
      'the status line', () {
    final m = min();
    final k = PcHexBackground.keyBoxIn(
        Size(m.width, m.height - kPcCaptionHeight));
    expect(k.left, greaterThanOrEqualTo(0));
    expect(k.top, greaterThanOrEqualTo(0));
    expect(k.right + kPcMinGap,
        lessThanOrEqualTo((m.width - column.width * kPcBlockMinScale) / 2));
    expect(k.bottom + kPcMinGap,
        lessThanOrEqualTo(m.height - kPcCaptionHeight - kPcStatusBottom - status.height));
  });

  test('more Favorites, prompt cards or a longer status make it bigger', () {
    final base = min();
    expect(min(fav: const Size(kPcFavoritesWidth, 700)).height,
        greaterThan(base.height));
    expect(min(cards: const Size(420, 120)).height, greaterThan(base.height));
    expect(min(st: const Size(1500, 22)).width, greaterThan(base.width));
  });

  group('maximize button: compact <-> standard, never maximised', () {
    const minSize = Size(968, 470);
    test('steps', () {
      // Compact -> standard.
      expect(
          pcMaxButtonStep(
              maximized: false, current: const Size(969, 471), min: minSize),
          PcWindowStep.medium);
      // Standard (or any dragged size) -> compact.
      expect(
          pcMaxButtonStep(
              maximized: false, current: const Size(1120, 700), min: minSize),
          PcWindowStep.small);
      expect(
          pcMaxButtonStep(
              maximized: false, current: const Size(2000, 1200), min: minSize),
          PcWindowStep.small);
      // Maximised some other way (Windows) -> standard.
      expect(
          pcMaxButtonStep(
              maximized: true, current: const Size(3840, 1552), min: minSize),
          PcWindowStep.medium);
    });
  });

  group('title-bar double-click: maximised -> small -> medium -> maximised', () {
    const minSize = Size(908, 346);
    test('steps', () {
      expect(
          pcNextWindowStep(
              maximized: true, current: const Size(3840, 1552), min: minSize),
          PcWindowStep.small);
      expect(
          pcNextWindowStep(
              maximized: false, current: const Size(909, 347), min: minSize),
          PcWindowStep.medium);
      expect(
          pcNextWindowStep(
              maximized: false, current: const Size(2496, 1009), min: minSize),
          PcWindowStep.large);
    });
    test('medium is 1120x700, 16:10, within minimum and work area', () {
      expect(pcMediumWindowSize(minSize, const Size(3840, 1552)),
          const Size(1120, 700));
      expect(pcMediumWindowSize(minSize, const Size(1366, 728)),
          const Size(1120, 700));
      // A smaller screen: the same shape, fitted to the work area.
      final m = pcMediumWindowSize(minSize, const Size(1024, 600));
      expect(m.width / m.height, closeTo(1.6, 1e-9));
      expect(m.height, closeTo(600, 1e-9));
      // A small screen: never below the minimum.
      expect(pcMediumWindowSize(minSize, const Size(1280, 400)),
          const Size(908, 400));
      // A minimum larger than the screen: the screen wins.
      expect(pcMediumWindowSize(const Size(2000, 900), const Size(1280, 720)),
          const Size(1280, 720));
    });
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

  test('build 38: fits the 908x384 window; the block is full size when there is room', () {
    final m = pcHomeMinBody(
        column: const Size(kPcHomeBlockWidth, kPcHomeBlockHeight),
        cards: Size.zero,
        favorites: const Size(kPcFavoritesWidth, 120),
        status: const Size(240, 22),
        ownCode: ownCode);
    expect(m, kPcHomeMinFloor);
    expect(pcHomeBlockScale(const Size(1600, 900)), 1.0);
    expect(kPcConnectKeyWidth, closeTo(270.4, .1));
  });
}
