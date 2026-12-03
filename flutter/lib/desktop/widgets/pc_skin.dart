// PC Always colour skins. Each skin is a dark background (never light: the
// white "ALWAYS" in the logo must stay readable) and an accent that replaces
// the brand yellow everywhere, the logo included. The choice is a local
// option, so the USB stick keeps its own.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';

class PcSkin {
  const PcSkin({
    required this.id,
    required this.name,
    required this.bg,
    required this.accent,
    required this.onAccent,
  });

  final String id;
  final String name;

  /// Window background. Always dark.
  final Color bg;

  /// Buttons, links, icons, focus rings, glows and the logo.
  final Color accent;

  /// Text and icons drawn on the accent (the Connect button).
  final Color onAccent;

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
      accent: Color(0xFF3B82F6),
      onAccent: Colors.white);
  static const turquoiseCoral = PcSkin(
      id: 'turquoise-coral',
      name: 'Turquoise & Coral',
      bg: Color(0xFF071C21),
      accent: Color(0xFFFF7F6B),
      onAccent: _ink);
  static const tealAmber = PcSkin(
      id: 'teal-amber',
      name: 'Teal & Amber',
      bg: Color(0xFF081A17),
      accent: Color(0xFFFFB020),
      onAccent: _ink);
  static const violetMint = PcSkin(
      id: 'violet-mint',
      name: 'Violet & Mint',
      bg: Color(0xFF140D22),
      accent: Color(0xFF6EE7B7),
      onAccent: _ink);
  static const midnightLime = PcSkin(
      id: 'midnight-lime',
      name: 'Midnight Blue & Lime',
      bg: Color(0xFF0A0F24),
      accent: Color(0xFFA3E635),
      onAccent: _ink);

  static const all = [
    yellow,
    blue,
    turquoiseCoral,
    tealAmber,
    violetMint,
    midnightLime
  ];

  static PcSkin _current = yellow;
  static PcSkin get current => _current;

  /// Bumped on every change, so painters know to repaint.
  static int generation = 0;

  static const _key = 'pca-skin';

  /// Reads the saved skin. Call once at start-up, before the first frame.
  /// A skin that no longer exists falls back to Black & Yellow.
  static void load() {
    try {
      final id = bind.mainGetLocalOption(key: _key);
      _current = all.firstWhere((s) => s.id == id, orElse: () => yellow);
    } catch (_) {
      _current = yellow;
    }
  }

  /// Applies [skin] at once and remembers it.
  static Future<void> set(PcSkin skin) async {
    if (skin.id == _current.id) return;
    _current = skin;
    generation++;
    _rebuildAll();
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
