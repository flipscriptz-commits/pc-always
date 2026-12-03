// PC Always colour skins. The accent replaces the brand yellow everywhere
// except the logo; Light swaps the near-black background for light grey.
// The choice is a local option, so the USB stick keeps its own.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';

class PcSkin {
  const PcSkin({
    required this.id,
    required this.name,
    required this.accent,
    required this.onAccent,
    this.light = false,
  });

  final String id;
  final String name;

  /// Buttons, links, icons, focus rings and glows.
  final Color accent;

  /// Text and icons drawn on the accent (the Connect button).
  final Color onAccent;

  /// Light background with dark text.
  final bool light;

  static const _ink = Color(0xFF0B0B0C);

  static const yellow = PcSkin(
      id: 'yellow',
      name: 'Black & Yellow',
      accent: Color(0xFFFFD500),
      onAccent: _ink);
  static const blue = PcSkin(
      id: 'blue',
      name: 'Blue',
      accent: Color(0xFF3B82F6),
      onAccent: Colors.white);
  static const green = PcSkin(
      id: 'green',
      name: 'Green',
      accent: Color(0xFF10B981),
      onAccent: _ink);
  static const red = PcSkin(
      id: 'red', name: 'Red', accent: Color(0xFFEF4444), onAccent: Colors.white);
  static const lightGrey = PcSkin(
      id: 'light',
      name: 'Light',
      accent: Color(0xFFF5B700),
      onAccent: _ink,
      light: true);

  static const all = [yellow, blue, green, red, lightGrey];

  static PcSkin _current = yellow;
  static PcSkin get current => _current;

  /// Bumped on every change, so painters know to repaint.
  static int generation = 0;

  static const _key = 'pca-skin';

  /// Reads the saved skin. Call once at start-up, before the first frame.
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
