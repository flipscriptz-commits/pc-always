// PC Always colour skins. Each skin is a dark background (never light: the
// white "ALWAYS" in the logo must stay readable) and an accent that replaces
// the brand yellow everywhere, the logo included. The choice is a local
// option, so the USB stick keeps its own.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// A title bar for the background [bg]: the same hue and saturation, at 40%
/// of its lightness.
Color pcDarkerBar(Color bg) {
  final hsl = HSLColor.fromColor(bg);
  return hsl.withLightness(hsl.lightness * .4).toColor();
}

class PcSkin {
  const PcSkin({
    required this.id,
    required this.name,
    required this.bg,
    required this.accent,
    required this.onAccent,
    this.accent2,
    this.bgAsset,
    this.titleBar,
  });

  final String id;
  final String name;

  /// Window background. Always dark.
  final Color bg;

  /// Buttons, links, icons, focus rings, glows and the logo.
  final Color accent;

  /// Text and icons drawn on the accent (the Connect button).
  final Color onAccent;

  /// Second colour of the Connect button's gradient (null: plain accent).
  final Color? accent2;

  /// Background picture (an SVG asset) drawn instead of the network pattern.
  final String? bgAsset;

  /// The title bar (the strip that moves the window). Null: the background,
  /// darker and faintly tinted with the accent.
  final Color? titleBar;

  /// The title bar's colour: clearly darker than the window, so it never
  /// blends in. Made from this skin's own background (same hue, 40% of its
  /// lightness); [titleBar] overrides it.
  Color get bar => titleBar ?? pcDarkerBar(bg);

  static const _ink = Color(0xFF0B0B0C);

  /// The default: deep navy, light diagonal streaks, a blue gradient Connect.
  static const electricBlue = PcSkin(
      id: 'electric-blue',
      name: 'Electric Blue',
      bg: Color(0xFF07152E),
      accent: Color(0xFF55ACEE),
      accent2: Color(0xFF4267B2),
      onAccent: Colors.white,
      bgAsset: 'assets/pc_electric_bg.svg');
  static const yellow = PcSkin(
      id: 'yellow',
      name: 'Black & Yellow',
      bg: Color(0xFF0A0A0A),
      accent: Color(0xFFFFD500),
      onAccent: _ink);
  static const blue = PcSkin(
      id: 'blue',
      name: 'Blue',
      bg: Color(0xFF0A0A0A),
      accent: Color(0xFF4DA6FF),
      onAccent: _ink);
  static const turquoiseCoral = PcSkin(
      id: 'turquoise-coral',
      name: 'Turquoise & Coral',
      bg: Color(0xFF071C21),
      accent: Color(0xFFFF8C73),
      onAccent: _ink);
  static const tealAmber = PcSkin(
      id: 'teal-amber',
      name: 'Teal & Amber',
      bg: Color(0xFF081A17),
      accent: Color(0xFFFFC23D),
      onAccent: _ink);
  static const violetMint = PcSkin(
      id: 'violet-mint',
      name: 'Violet & Mint',
      bg: Color(0xFF140D22),
      accent: Color(0xFF7CF7C8),
      onAccent: _ink);
  static const midnightLime = PcSkin(
      id: 'midnight-lime',
      name: 'Midnight Blue & Lime',
      bg: Color(0xFF0A0F24),
      accent: Color(0xFFB8F743),
      onAccent: _ink);

  static const all = [
    electricBlue,
    yellow,
    blue,
    turquoiseCoral,
    tealAmber,
    violetMint,
    midnightLime
  ];

  static PcSkin _current = electricBlue;
  static PcSkin get current => _current;

  /// Bumped on every change, so painters know to repaint.
  static int generation = 0;

  static const _key = 'pca-skin';

  /// Reads the saved skin. Call once at start-up, before the first frame.
  /// No choice yet, or a skin that no longer exists: Electric Blue.
  static void load() {
    try {
      final id = bind.mainGetLocalOption(key: _key);
      _current =
          all.firstWhere((s) => s.id == id, orElse: () => electricBlue);
    } catch (_) {
      _current = electricBlue;
    }
    applyFrame();
  }

  /// Windows 11 draws a 1px frame line along the window's top edge: give it
  /// the title bar's colour, so no thin white line shows.
  static void applyFrame() {
    try {
      final c = _current.bar.value & 0xFFFFFF;
      bind.mainSetCommon(
          key: 'pca-frame-color', value: c.toRadixString(16).padLeft(6, '0'));
    } catch (_) {}
  }

  /// Applies [skin] at once and remembers it.
  static Future<void> set(PcSkin skin) async {
    if (skin.id == _current.id) return;
    _current = skin;
    generation++;
    _rebuildAll();
    applyFrame();
    await bind.mainSetLocalOption(key: _key, value: skin.id);
  }

  /// The background lifted towards white: panels, borders and hover rows
  /// keep the same steps on every skin.
  static Color lift(double t) => Color.lerp(_current.bg, Colors.white, t)!;

  /// Colours are read in build methods (many widgets are const), so every
  /// element is rebuilt; widget state such as a typed code is kept.
  static void _rebuildAll() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
  }
}
