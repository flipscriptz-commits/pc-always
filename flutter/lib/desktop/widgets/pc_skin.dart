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

  /// The title bar (the strip that moves the window). Null: the background,
  /// darker and faintly tinted with the accent.
  final Color? titleBar;

  /// The title bar's colour: clearly darker than the window, so it never
  /// blends in. Made from this skin's own background (same hue, 40% of its
  /// lightness); [titleBar] overrides it.
  Color get bar => titleBar ?? pcDarkerBar(bg);

  static const _ink = Color(0xFF0B0B0C);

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
  /// Build 38: the hexagon background's own purple. The default from
  /// build 39.
  static const purple = PcSkin(
      id: 'purple',
      name: 'Purple',
      bg: Color(0xFF0D0717),
      accent: Color(0xFFA35BFF),
      onAccent: Colors.white);

  /// Build 39: Midnight Blue & Lime, Violet & Mint, Teal & Amber, Turquoise
  /// & Coral and Gold removed. Build 45: Electric Blue removed.
  static const all = [purple, yellow, blue];

  /// Removed skins that open as another one rather than [fallback]:
  /// Electric Blue (build 45) opens as Blue.
  static const _renamed = {'electric-blue': 'blue'};

  /// The default, and what a saved skin that no longer exists becomes.
  static const fallback = purple;

  /// The skin saved as [id]; a renamed one's replacement (Electric Blue:
  /// Blue); [fallback] when none or removed.
  static PcSkin byId(String id) {
    final want = _renamed[id] ?? id;
    return all.firstWhere((s) => s.id == want, orElse: () => fallback);
  }

  static PcSkin _current = fallback;
  static PcSkin get current => _current;

  /// Bumped on every change, so painters know to repaint.
  static int generation = 0;

  static const _key = 'pca-skin';

  /// Reads the saved skin. Call once at start-up, before the first frame.
  /// No choice yet, or a skin that no longer exists: Purple.
  static void load() {
    try {
      _current = byId(bind.mainGetLocalOption(key: _key));
    } catch (_) {
      _current = fallback;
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
