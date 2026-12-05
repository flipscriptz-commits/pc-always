// PC Always home screen building blocks (logo, Wi-Fi mark, tapered line,
// connect button, settings menu, share dialog, status corner, ambient glow).
// Visual only: connection, server and service logic stay in the existing code.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_hbb/utils/pc_session_security.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

import 'pc_room.dart';
import 'pc_tiles.dart' show PcFavoritesColumn;
import 'pc_skin.dart';
export 'pc_room.dart';
export 'pc_skin.dart';

/// Colours of the current skin (see pc_skin.dart). Read them in build or
/// paint, never in a const. Every skin is dark; panels and borders are the
/// skin's background lifted towards white by fixed steps.
class PcColors {
  static Color get bg => PcSkin.current.bg;
  static Color get input => PcSkin.lift(.0286);
  static Color get hover => PcSkin.lift(.057);
  static Color get edge => PcSkin.lift(.114);
  static Color get border => PcSkin.lift(.13);
  // Brighter than before, for readability on every skin.
  static const text = Color(0xFFF0F0F0);
  static const muted = Color(0xFFB8B8B8);
  static const grey = Color(0xFFADADAD);

  /// Headings and the codes.
  static const strong = Colors.white;

  /// Body text in cards and dialogs.
  static const soft = Color(0xFFDDDDDD);

  /// Placeholder text.
  static const hint = Color(0xFF3A3A3A);

  /// The skin's accent (was the brand yellow); the logo uses it too.
  static Color get accent => PcSkin.current.accent;

  /// Text and icons on the accent.
  static Color get ink => PcSkin.current.onAccent;

  /// Online status; the same on every skin.
  static const green = Color(0xFF22C55E);
}

const kPcUiFont = 'Inter';
const kPcBrandFont = 'Poppins';
const kPcCodeFont = 'JetBrainsMono';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

double _easeInOut(double t) => Curves.easeInOut.transform(t.clamp(0.0, 1.0));

// ---------------------------------------------------------------------------
// Tapered yellow line (thick middle, pointed ends), optional glow and shimmer.

class _TaperPainter extends CustomPainter {
  _TaperPainter(
      {required this.opacity, required this.glow, this.shimmer, required this.color});

  final Color color;
  final double opacity;
  final double glow;
  final double? shimmer;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final path = Path()
      ..moveTo(0, h / 2)
      ..lineTo(w / 2, 0)
      ..lineTo(w, h / 2)
      ..lineTo(w / 2, h)
      ..close();
    if (glow > 0) {
      canvas.drawPath(
          path,
          Paint()
            ..color = color.withOpacity(.75 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
      canvas.drawPath(
          path,
          Paint()
            ..color = color.withOpacity(.35 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
    canvas.drawPath(path, Paint()..color = color.withOpacity(opacity));
    final s = shimmer;
    if (s != null) {
      final bw = w * .35;
      final rect = Rect.fromLTWH((-1.1 + 4.1 * s) * bw, 0, bw, h);
      canvas.save();
      canvas.clipPath(path);
      canvas.drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(colors: [
              Color(0x00FFFFFF),
              Color(0xD9FFFFFF),
              Color(0x00FFFFFF)
            ]).createShader(rect));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TaperPainter old) =>
      old.opacity != opacity ||
      old.glow != glow ||
      old.shimmer != shimmer ||
      old.color != color;
}

class PcTaperedLine extends StatefulWidget {
  const PcTaperedLine(
      {Key? key,
      this.focused = true,
      this.shimmer = false,
      this.height = 3,
})
      : super(key: key);

  /// Focused: full brightness with a soft glow. Otherwise dimmed.
  final bool focused;

  /// Slow light sweep every 5 s while not focused.
  final bool shimmer;
  final double height;

  @override
  State<PcTaperedLine> createState() => _PcTaperedLineState();
}

class _PcTaperedLineState extends State<PcTaperedLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.shimmer && !widget.focused && !_reduceMotion(context);
    if (run && !_sweep.isAnimating) {
      _sweep.repeat();
    } else if (!run && _sweep.isAnimating) {
      _sweep.stop();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.focused ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 200),
      builder: (context, f, _) => AnimatedBuilder(
        animation: _sweep,
        builder: (context, _) {
          final v = _sweep.value;
          final shimmer = run && v < .32 ? _easeInOut(v / .32) : null;
          return SizedBox(
            height: widget.height,
            width: double.infinity,
            child: CustomPaint(
              painter: _TaperPainter(
                  opacity: .55 + .45 * f,
                  glow: f,
                  shimmer: shimmer,
                  color: PcColors.accent),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Wi-Fi mark: dot + three arcs tilted 35 deg right, yellow -> white, beaming.

class _WifiMarkPainter extends CustomPainter {
  _WifiMarkPainter(this.seconds, [this.scale = 1])
      : skin = PcSkin.generation;
  final int skin;

  /// Seconds into the 3.5 s beaming cycle, or null for the resting state.
  final double? seconds;
  final double scale;

  static const center = Offset(9, 33);
  static const radii = [11.0, 19.5, 28.0];
  // Accent -> lighter accent -> white, from the dot outwards.
  static List<Color> get colors => [
        PcColors.accent,
        Color.lerp(PcColors.accent, Colors.white, .5)!,
        Colors.white
      ];
  static List<Color> get glows => [
        PcColors.accent.withOpacity(.85),
        Color.lerp(PcColors.accent, Colors.white, .5)!.withOpacity(.75),
        Colors.white.withOpacity(.7)
      ];
  static const base = [1.0, .92, .88];

  double _beam(int part) {
    final t = seconds;
    if (t == null) return 0;
    final local = (((t - .35 * part) % 3.5) + 3.5) % 3.5 / 3.5;
    if (local < .14) return _easeInOut(local / .14);
    if (local < .36) return 1 - _easeInOut((local - .14) / .22);
    return 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    const dir = (-90 + 35) * math.pi / 180;
    const half = math.pi / 4;
    final colors = _WifiMarkPainter.colors, glows = _WifiMarkPainter.glows;
    for (var i = 0; i < 3; i++) {
      final rect = Rect.fromCircle(center: center, radius: radii[i]);
      final b = _beam(i + 1);
      if (b > 0) {
        canvas.drawArc(
            rect,
            dir - half,
            2 * half,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4
              ..strokeCap = StrokeCap.round
              ..color = glows[i].withOpacity(glows[i].opacity * b)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      }
      canvas.drawArc(
          rect,
          dir - half,
          2 * half,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = colors[i].withOpacity(base[i] + (1 - base[i]) * b));
    }
    final d = _beam(0);
    if (d > 0) {
      canvas.drawCircle(
          center,
          3.9,
          Paint()
            ..color = PcColors.accent.withOpacity(.9 * d)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
    }
    canvas.drawCircle(center, 3.9, Paint()..color = PcColors.accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WifiMarkPainter old) =>
      old.seconds != seconds || old.scale != scale || old.skin != skin;
}

class PcWifiMark extends StatefulWidget {
  const PcWifiMark({Key? key, this.scale = 1, this.opacity = 1})
      : super(key: key);
  final double scale;
  final double opacity;

  /// Paint origin of the dot inside the mark's 44 x 40 box.
  static const dotOffset = _WifiMarkPainter.center;

  @override
  State<PcWifiMark> createState() => _PcWifiMarkState();
}

class _PcWifiMarkState extends State<PcWifiMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3500))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = _reduceMotion(context);
    return IgnorePointer(
      child: Opacity(
        opacity: widget.opacity,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            size: Size(44 * widget.scale, 40 * widget.scale),
            painter:
                _WifiMarkPainter(still ? null : _c.value * 3.5, widget.scale),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Logo: "PC" (solid accent, thin white inner edge) + Wi-Fi mark + "ALWAYS"
// with the accent line. Follows the skin's accent. Drawn at the requested scale, so it stays sharp.

/// Paints "PC" in the accent, then a 1px white edge just inside the letters.
class _PcLettersPainter extends CustomPainter {
  _PcLettersPainter(this.style, {this.bright = false})
      : skin = PcSkin.generation;
  final TextStyle style;
  final int skin;
  final bool bright;

  TextPainter _layout(Paint paint) => TextPainter(
      text: TextSpan(text: 'PC', style: style.copyWith(foreground: paint)),
      textDirection: TextDirection.ltr)
    ..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = bright
        ? Color.lerp(PcColors.accent, Colors.white, .18)!
        : PcColors.accent;
    if (bright) {
      _layout(Paint()
            ..color = PcColors.accent.withOpacity(.55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5))
          .paint(canvas, Offset.zero);
    }
    _layout(Paint()..color = fill).paint(canvas, Offset.zero);
    final f = style.fontSize ?? 70;
    canvas.saveLayer(
        Rect.fromLTWH(-f * .2, -f * .2, size.width + f * .6, size.height + f * .4),
        Paint());
    // A 2px stroke is centred on the outline; keeping only the part inside the
    // letters leaves a 1px edge.
    _layout(Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0x80FFFFFF))
        .paint(canvas, Offset.zero);
    _layout(Paint()
          ..blendMode = BlendMode.dstIn
          ..color = Colors.black)
        .paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PcLettersPainter old) =>
      old.style != style || old.skin != skin;
}

class PcAlwaysLogo extends StatelessWidget {
  const PcAlwaysLogo({Key? key, this.scale = 1, this.bright = false})
      : super(key: key);

  /// 1 = the original header size.
  final double scale;

  /// Brighter letters and Wi-Fi mark, with a soft glow (the title bar).
  final bool bright;

  static const _tracking = .32;

  /// Empty space after the last letter of "ALWAYS" (its letter spacing), so a
  /// corner placement can line up the visible edge.
  static double trailingSpace(double scale) => 26 * _tracking * scale;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    final pcStyle = TextStyle(
      fontFamily: kPcBrandFont,
      fontSize: 70 * k,
      fontWeight: FontWeight.w800,
      fontStyle: FontStyle.italic,
      letterSpacing: -0.7 * k,
      height: 1.0,
    );
    final alwaysSize = 26 * k;
    final alwaysStyle = TextStyle(
      fontFamily: kPcUiFont,
      fontSize: alwaysSize,
      fontWeight: FontWeight.w600,
      letterSpacing: alwaysSize * _tracking,
      height: 1.0,
      color: Colors.white,
      shadows: bright
          ? [Shadow(color: Colors.white.withOpacity(.35), blurRadius: 6)]
          : null,
    );
    final tp = TextPainter(
        text: TextSpan(text: 'PC', style: pcStyle),
        textDirection: TextDirection.ltr)
      ..layout();
    final pcAdvance = tp.width;
    final baseline = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final italicPad = 70 * k * .06; // room for the italic overhang
    final mark = .8 * k; // Wi-Fi mark 20% smaller than the original
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Padding(
              padding: EdgeInsets.only(right: italicPad),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Text('PC', style: pcStyle.copyWith(color: Colors.transparent)),
                  Positioned.fill(
                      child: CustomPaint(
                          painter: _PcLettersPainter(pcStyle, bright: bright))),
                ],
              ),
            ),
            SizedBox(width: 7 * k - italicPad),
            IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('ALWAYS', style: alwaysStyle),
                  SizedBox(height: 9 * k),
                  Padding(
                    padding: EdgeInsets.only(right: alwaysSize * _tracking),
                    child: PcTaperedLine(focused: true, height: 3 * k),
                  ),
                ],
              ),
            ),
          ],
        ),
        // Up and to the right of the C's top-right tip.
        Positioned(
          left: pcAdvance + 17 * k - PcWifiMark.dotOffset.dx * mark,
          top: baseline - 31 * k - PcWifiMark.dotOffset.dy * mark,
          child: PcWifiMark(scale: mark, opacity: bright ? 1 : .75),
        ),
      ],
    );
  }
}

class PcSlogan extends StatelessWidget {
  const PcSlogan({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: 'One click.', style: TextStyle(color: PcColors.accent)),
        TextSpan(text: ' '),
        TextSpan(
            text: 'You’re home.', style: TextStyle(color: Colors.white)),
      ]),
      style: TextStyle(
        fontFamily: kPcBrandFont,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        fontStyle: FontStyle.italic,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Connect button with a Wi-Fi icon whose arcs ripple on hover.

class _SignalIconPainter extends CustomPainter {
  _SignalIconPainter(this.t) : skin = PcSkin.generation;
  final int skin;

  /// 0..1 through the 1.4 s hover ripple, or null when not hovered.
  final double? t;

  // Drawn in the mock-up's 24-unit icon space, cropped to x 2.8..21.2, y 5.8..20.2.
  static const _c = Offset(12, 18.36);

  double _arcIn(double local) {
    if (local < .35) return local / .35;
    if (local < .80) return 1;
    return 1 - (local - .80) / .20;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 18.4, size.height / 14.4);
    canvas.translate(-2.8, -5.8);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    const arcs = [
      [6.2, 0.0], // inner arc radius, ripple delay (s)
      [11.0, .18],
    ];
    for (final a in arcs) {
      final r = a[0];
      var opacity = 1.0, scale = 1.0;
      final v = t;
      if (v != null) {
        final local = (((v * 1.4 - a[1]) % 1.4) + 1.4) % 1.4 / 1.4;
        final k = _arcIn(local);
        opacity = .15 + .85 * k;
        scale = local < .35 ? .7 + .3 * (local / .35) : (local > .8 ? 1 + .04 * ((local - .8) / .2) : 1);
      }
      paint.color = PcColors.ink.withOpacity(opacity);
      final rect = Rect.fromCircle(center: _c, radius: r * scale);
      canvas.drawArc(rect, -3 * math.pi / 4, math.pi / 2, false, paint);
    }
    canvas.drawCircle(const Offset(12, 18), 1.7, Paint()..color = PcColors.ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignalIconPainter old) => old.t != t || old.skin != skin;
}

/// The Connect button, drawn as a keyboard key: a raised face in the skin's
/// accent (its gradient on gradient skins) with a light top edge, over a
/// darker key edge along the bottom. Pressing (click, Enter or Space while
/// focused) moves the face down and the edge shrinks. Hover brightens the
/// face and adds a soft glow; keyboard focus draws a ring; with no
/// [onPressed] it is greyed out and does nothing.
/// The Connect button's label (the app is English only).
const kPcConnectLabel = 'Connect';

class PcConnectButton extends StatefulWidget {
  const PcConnectButton(
      {Key? key, required this.onPressed, this.compact = false})
      : super(key: key);
  final VoidCallback? onPressed;
  final bool compact;

  @override
  State<PcConnectButton> createState() => _PcConnectButtonState();
}

class _PcConnectButtonState extends State<PcConnectButton>
    with SingleTickerProviderStateMixin {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  late final AnimationController _ripple = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void dispose() {
    _ripple.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onPressed != null;

  void _setHover(bool h) {
    setState(() => _hover = h);
    if (h && _enabled && !_reduceMotion(context)) {
      _ripple.repeat();
    } else {
      _ripple.stop();
    }
  }

  void _press(bool d) {
    if (_enabled && _down != d) setState(() => _down = d);
  }

  /// Enter or Space while focused: a short press, then the click.
  void _activate() {
    if (!_enabled) return;
    _press(true);
    Future.delayed(const Duration(milliseconds: 110), () {
      if (mounted) _press(false);
    });
    widget.onPressed!();
  }

  /// Fixed, compact width; the button sits centred under the code field.
  static const _width = 130.0;

  /// The key edge under the face: its height at rest and while pressed.
  static const _edge = 5.0;
  static const _edgeDown = 1.0;

  @override
  Widget build(BuildContext context) {
    final height = widget.compact ? 44.0 : 50.0;
    final r = widget.compact ? 12.0 : 14.0;
    final radius = BorderRadius.circular(r);
    final accent = PcColors.accent;
    final a2 = PcSkin.current.accent2;
    final on = _enabled;
    // Face colours: the skin's accent (into accent2 on gradient skins),
    // a touch lighter on hover; grey when disabled.
    Color face1, face2;
    if (!on) {
      face1 = PcColors.grey.withOpacity(.55);
      face2 = PcColors.grey.withOpacity(.45);
    } else {
      final top = Color.lerp(accent, Colors.white, _hover ? .22 : .12)!;
      final bottom = a2 ?? accent;
      face1 = top;
      face2 = _hover ? Color.lerp(bottom, Colors.white, .08)! : bottom;
    }
    final edgeColour = on
        ? Color.lerp(a2 ?? accent, Colors.black, .45)!
        : Color.lerp(PcColors.grey, Colors.black, .5)!.withOpacity(.6);
    final edge = _down ? _edgeDown : _edge;
    final label = on ? PcColors.ink : PcColors.ink.withOpacity(.55);

    final key = SizedBox(
      width: _width,
      height: height,
      child: Stack(children: [
        // The key edge (the key's body), whole height; the face covers
        // all but its bottom [edge] pixels.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: edgeColour,
              boxShadow: [
                // Soft shadow under the key; a glow on hover.
                BoxShadow(
                    color: Colors.black.withOpacity(_down ? .25 : .4),
                    blurRadius: _down ? 4 : 10,
                    offset: Offset(0, _down ? 1 : 4)),
                if (on && _hover)
                  BoxShadow(
                      color: (a2 ?? accent).withOpacity(.45),
                      blurRadius: 22,
                      offset: const Offset(0, 4)),
              ],
            ),
          ),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 70),
          curve: Curves.easeOut,
          left: 0,
          right: 0,
          top: _edge - edge,
          height: height - _edge,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [face1, face2]),
              // The highlight: a thin light line along the top of the face.
              border: Border(
                  top: BorderSide(
                      color: Colors.white.withOpacity(on ? .45 : .2),
                      width: 1)),
            ),
            child: Center(
              child: DefaultTextStyle(
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: widget.compact ? 15 : 17,
                    fontWeight: FontWeight.w800,
                    color: label),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(
                          opacity: on ? 1 : .55,
                          child: AnimatedBuilder(
                            animation: _ripple,
                            builder: (context, _) => CustomPaint(
                              size: const Size(22, 17.5),
                              painter: _SignalIconPainter(
                                  _hover && on ? _ripple.value : null),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(kPcConnectLabel),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Keyboard focus: a ring just outside the key.
        if (_focus)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                      color: PcColors.text.withOpacity(.85), width: 2),
                ),
              ),
            ),
          ),
      ]),
    );

    return Center(
      child: Semantics(
        button: true,
        enabled: on,
        label: kPcConnectLabel,
        child: FocusableActionDetector(
          enabled: on,
          mouseCursor:
              on ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onShowHoverHighlight: _setHover,
          onShowFocusHighlight: (f) => setState(() => _focus = f),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => _activate()),
          },
          // The face goes down as soon as the button is pressed (not after
          // the tap recogniser's wait) and comes up on release.
          child: Listener(
            onPointerDown: (e) {
              if (e.buttons == kPrimaryMouseButton) _press(true);
            },
            onPointerUp: (_) => _press(false),
            onPointerCancel: (_) => _press(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPressed,
              child: key,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small icon that turns yellow on hover.

class PcHoverIcon extends StatefulWidget {
  const PcHoverIcon(
      {Key? key,
      required this.icon,
      this.size = 20,
      this.color,
      this.active = false})
      : super(key: key);
  final IconData icon;
  final double size;
  final Color? color;
  final bool active;

  @override
  State<PcHoverIcon> createState() => _PcHoverIconState();
}

class _PcHoverIconState extends State<PcHoverIcon> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Icon(widget.icon,
          size: widget.size,
          color: _hover || widget.active ? PcColors.accent : widget.color ?? PcColors.grey),
    );
  }
}

// ---------------------------------------------------------------------------
// Settings gear with its menu.

class _PcMenuRow extends StatefulWidget {
  const _PcMenuRow({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  State<_PcMenuRow> createState() => _PcMenuRowState();
}

class _PcMenuRowState extends State<_PcMenuRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = _hover ? PcColors.accent : PcColors.text;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(children: [
        Icon(widget.icon, size: 16, color: color),
        const SizedBox(width: 10),
        Flexible(
          child: Text(widget.label,
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: color)),
        ),
      ]),
    );
  }
}

class PcGearButton extends StatefulWidget {
  const PcGearButton(
      {Key? key,
      required this.onSettings,
      required this.onRecent,
      this.onShare,
      this.onHelp,
      this.onOpen,
      this.open = false,
      this.small = false})
      : super(key: key);

  /// When set, tapping the gear calls this (the side panel) instead of the pop-up menu.
  final VoidCallback? onOpen;

  /// Highlights the gear while the side panel is open.
  final bool open;
  final VoidCallback onSettings;
  final VoidCallback onRecent;
  /// Null on the USB stick copy: it cannot be shared (no service).
  final VoidCallback? onShare;
  final VoidCallback? onHelp;

  /// Compact window: smaller, dimmer gear for the bottom bar.
  final bool small;

  @override
  State<PcGearButton> createState() => _PcGearButtonState();
}

class _PcGearButtonState extends State<PcGearButton> {
  bool _open = false;

  Future<void> _showMenu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(const Offset(0, 6)),
          ancestor: overlay),
    );
    setState(() => _open = true);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      color: PcColors.bg,
      elevation: 12,
      constraints: const BoxConstraints(minWidth: 290),
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(12)),
      items: [
        PopupMenuItem(
            value: 'settings',
            height: 40,
            child: _PcMenuRow(
                icon: Icons.settings_outlined, label: translate('Settings'))),
        const PopupMenuItem(
            value: 'recent',
            height: 40,
            child: _PcMenuRow(icon: Icons.history, label: 'Recent & saved PCs')),
        if (widget.onHelp != null)
          const PopupMenuItem(
              value: 'help',
              height: 40,
              child: _PcMenuRow(icon: Icons.help_outline_rounded, label: 'Help')),
        if (widget.onShare != null) ...[
          const PopupMenuDivider(height: 9),
          PopupMenuItem(
            enabled: false,
            height: 22,
            child: Text('Need help?',
                style: TextStyle(
                    fontFamily: kPcUiFont, fontSize: 12, color: PcColors.muted)),
          ),
          const PopupMenuItem(
                value: 'share',
                height: 40,
                child: _PcMenuRow(
                    icon: Icons.share_outlined,
                    label: 'Share this PC with someone you trust')),
        ],
      ],
    );
    if (!mounted) return;
    setState(() => _open = false);
    switch (choice) {
      case 'settings':
        widget.onSettings();
        break;
      case 'recent':
        widget.onRecent();
        break;
      case 'share':
        widget.onShare?.call();
        break;
      case 'help':
        widget.onHelp?.call();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => Tooltip(
        message: translate('Settings'),
        child: GestureDetector(
          onTap: widget.onOpen ?? () => _showMenu(context),
          child: SizedBox(
            width: widget.small ? 28 : 40,
            height: widget.small ? 28 : 40,
            child: Center(
              child: PcHoverIcon(
                  icon: Icons.settings_outlined,
                  size: widget.small ? 17 : 24,
                  color: widget.small ? PcColors.grey : PcColors.grey,
                  active: _open || widget.open),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Share this PC" dialog: this PC's ID and one-time password.

Future<void> showPcShareDialog(BuildContext context) {
  return showDialog(
    context: context,
    barrierColor: Colors.black.withOpacity(.85),
    builder: (context) => const PcRoomy(child: _PcShareDialog()),
  );
}

class _PcShareDialog extends StatelessWidget {
  const _PcShareDialog();

  Widget _field(String label, String value, List<Widget> actions) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      decoration: BoxDecoration(
          color: PcColors.input, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(),
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .9,
                  color: PcColors.muted)),
          const SizedBox(height: 2),
          Row(children: [
            Expanded(
              child: SelectableText(value,
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .9,
                      color: PcColors.strong)),
            ),
            ...actions,
          ]),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
            width: 32,
            height: 32,
            child: Center(child: PcHoverIcon(icon: icon, size: 16))),
      ),
    );
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text.replaceAll(' ', '')));
    showToast(translate('Copied'));
  }

  @override
  Widget build(BuildContext context) {
    final model = gFFI.serverModel;
    return Dialog(
      backgroundColor: PcColors.bg,
      elevation: 0,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: PcColors.edge),
          borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 380,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: AnimatedBuilder(
            animation: Listenable.merge(
                [model, model.serverId, model.serverPasswd]),
            builder: (context, _) {
              final showOneTime = model.approveMode != 'click' &&
                  model.verificationMethod != kUsePermanentPassword;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Share this PC',
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: PcColors.strong)),
                  const SizedBox(height: 4),
                  Text(
                      showOneTime
                          ? 'Give someone these two so they can connect to this PC.'
                          : "Give someone this code so they can connect to this PC. "
                              "They'll also need your PC PIN.",
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 13,
                          color: PcColors.muted)),
                  const SizedBox(height: 20),
                  _field("This PC's code", model.serverId.text, [
                    _action(Icons.copy_rounded, translate('Copy'),
                        () => _copy(model.serverId.text)),
                  ]),
                  if (!showOneTime) const _PcPinNote(),
                  if (showOneTime)
                  _field('One-time password',
                      showOneTime ? model.serverPasswd.text : '-', [
                    if (showOneTime)
                      _action(Icons.copy_rounded, translate('Copy'),
                          () => _copy(model.serverPasswd.text)),
                    if (showOneTime)
                      _action(Icons.refresh_rounded,
                          translate('Refresh Password'),
                          () => bind.mainUpdateTemporaryPassword()),
                  ]),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: PcColors.bg,
                        foregroundColor: PcColors.strong,
                        side: BorderSide(color: PcColors.edge),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(
                            fontFamily: kPcUiFont,
                            fontWeight: FontWeight.w600),
                      ).copyWith(
                        foregroundColor: WidgetStateProperty.resolveWith(
                            (s) => s.contains(WidgetState.hovered)
                                ? PcColors.accent
                                : PcColors.strong),
                        side: WidgetStateProperty.resolveWith((s) =>
                            BorderSide(
                                color: s.contains(WidgetState.hovered)
                                    ? PcColors.accent
                                    : PcColors.edge)),
                      ),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PcPinNote extends StatelessWidget {
  const _PcPinNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
          color: PcColors.input, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.lock_outline_rounded, size: 18, color: PcColors.accent),
        SizedBox(width: 10),
        Expanded(
          child: Text(
              "They'll need your PC PIN too. Tell them yourself; "
              "it's never shown here.",
              style: TextStyle(
                  fontFamily: kPcUiFont,
                  fontSize: 13,
                  height: 1.4,
                  color: PcColors.text)),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom-left status: one dot. Green (no text) only when this PC's service is
// running and registered with the relay; red with a short reason otherwise.
// A red "Not encrypted" warning if a live connection is not encrypted.
//
// The status comes from the service over the local pipe: "-1" no pipe (the
// service is not running), "0" running but not registered with the relay,
// "1" registered (the relay answered recently).

/// Seconds after start-up during which "not registered yet" is shown as
/// "Connecting…" rather than an error.
const kPcStatusGraceSecs = 15;

/// (green, reason) for the home status dot. [reason] is empty when green.
(bool, String) pcHomeStatus({
  required bool stick,
  required bool installed,
  required bool stopped,
  required int status,
  required int secsSinceStart,
}) {
  if (stick) return (true, '');
  if (!installed) return (false, 'Not installed');
  if (stopped || status < 0) return (false, 'Service not running');
  if (status == 0) {
    return (
      false,
      secsSinceStart < kPcStatusGraceSecs ? 'Connecting…' : "Can't reach server"
    );
  }
  return (true, '');
}

final _pcStarted = DateTime.now();

class PcStatusCorner extends StatefulWidget {
  const PcStatusCorner({Key? key, this.small = false, this.longest = false})
      : super(key: key);

  /// Smaller text for the compact layouts.
  final bool small;

  /// Never shown: the longest status there can be ("Service not running",
  /// "Start service" and "Not encrypted" at once), laid out only to measure
  /// the room the status needs (see [pcHomeMinBody]).
  final bool longest;

  @override
  State<PcStatusCorner> createState() => _PcStatusCornerState();
}

class _PcStatusCornerState extends State<PcStatusCorner> {
  Timer? _grace;

  @override
  void initState() {
    super.initState();
    rustDeskWinManager.registerActiveWindowListener(_onWindowsChanged);
    _onWindowsChanged();
    // Re-check once the start-up grace period is over.
    _grace = Timer(const Duration(seconds: kPcStatusGraceSecs + 1),
        () => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _grace?.cancel();
    rustDeskWinManager.unregisterActiveWindowListener(_onWindowsChanged);
    super.dispose();
  }

  // Sessions this PC opens run in their own windows; forget them once closed.
  Future<void> _onWindowsChanged() async => pcPurgeClosedSessions();

  @override
  Widget build(BuildContext context) {
    final small = widget.small;
    final textStyle = TextStyle(
        fontFamily: kPcUiFont,
        fontSize: small ? 13 : 14.5,
        fontWeight: FontWeight.w600,
        color: PcColors.strong);
    return Obx(() {
      final stopped = Get.isRegistered<RxBool>(tag: 'stop-service') &&
          Get.find<RxBool>(tag: 'stop-service').value;
      final svc = stateGlobal.svcStatus.value;
      var (green, reason) = pcHomeStatus(
        stick: pcIsPortable(),
        installed: bind.mainIsInstalled(),
        stopped: stopped,
        status: svc == SvcStatus.ready
            ? 1
            : svc == SvcStatus.connecting
                ? 0
                : -1,
        secsSinceStart: DateTime.now().difference(_pcStarted).inSeconds,
      );
      var unencrypted = pcLinkState() == PcLinkState.notEncrypted;
      var showStart =
          stopped && pcIsPortable() == false && bind.mainIsInstalled();
      if (widget.longest) {
        green = false;
        reason = 'Service not running';
        unencrypted = true;
        showStart = true;
      }
      const red = kPcDangerRed;
      final dot = green ? PcColors.green : red;
      final message = green
          ? (pcIsPortable()
              ? 'Ready to connect'
              : 'Online: the PC Always service is running and the server can reach this PC')
          : reason;
      return Tooltip(
        message: message,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: small ? 9 : 10,
              height: small ? 9 : 10,
              decoration: BoxDecoration(
                color: dot,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: dot.withOpacity(.7), blurRadius: 8)],
              ),
            ),
            if (reason.isNotEmpty) ...[
              const SizedBox(width: 7),
              Text(reason, style: textStyle.copyWith(color: red)),
            ],
            if (showStart) ...[
              const SizedBox(width: 10),
              InkWell(
                onTap: () => start_service(true),
                child: Text(translate('Start service'),
                    style: textStyle.copyWith(
                        color: PcColors.accent,
                        decoration: TextDecoration.underline)),
              ),
            ],
            if (unencrypted) ...[
              const SizedBox(width: 12),
              Icon(Icons.warning_amber_rounded,
                  size: small ? 14 : 16, color: red),
              const SizedBox(width: 4),
              Text('Not encrypted', style: textStyle.copyWith(color: red)),
            ],
          ],
        ),
      );
    });
  }
}

// ---------------------------------------------------------------------------
// Very subtle ambient glow (about 6% at its centre), blurred, behind everything.

/// Install, service, update and permission prompts on the home screen: a small
/// dark card with a yellow button, under the Connect button.
/// The update banner's text size.
const double kPcBannerFontSize = 15;

class PcNoticeCard extends StatelessWidget {
  const PcNoticeCard({
    Key? key,
    required this.title,
    required this.text,
    required this.button,
    required this.onPressed,
    this.onClose,
    this.oneLine = false,
  }) : super(key: key);

  final String title, text, button;
  final VoidCallback onPressed;
  final VoidCallback? onClose;

  /// The text on one line (the card as wide as it needs), at the top of the
  /// home page (no top margin).
  final bool oneLine;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: BoxConstraints(maxWidth: oneLine ? 420 : 360),
        margin: EdgeInsets.only(top: oneLine ? 0 : 16),
        // One line (the update banner): 15 px text, so a little less room
        // around it; it still fits the 420 px slot at the minimum size.
        padding: oneLine
            ? const EdgeInsets.fromLTRB(12, 10, 8, 10)
            : const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: PcColors.input,
          border: Border.all(color: PcColors.edge),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: oneLine ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.info_outline_rounded,
                size: oneLine ? 16 : 18, color: PcColors.accent),
            SizedBox(width: oneLine ? 8 : 10),
            Flexible(
              fit: oneLine ? FlexFit.loose : FlexFit.tight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title.isNotEmpty)
                    Text(title,
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: PcColors.strong)),
                  if (text.isNotEmpty && oneLine)
                    // Easy to read: 15 px in the lighter secondary colour.
                    // Never wraps; only if a slot were ever too narrow it
                    // shrinks a little rather than cut words off.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(text,
                          key: const ValueKey('pc-notice-text'),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: kPcBannerFontSize,
                              letterSpacing: -.1,
                              height: 1.3,
                              color: PcColors.soft)),
                    )
                  else if (text.isNotEmpty)
                    Text(text,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 12,
                            height: 1.4,
                            color: PcColors.muted)),
                ],
              ),
            ),
            if (button.isNotEmpty) ...[
              SizedBox(width: oneLine ? 8 : 10),
              SizedBox(
                height: oneLine ? 34 : 32,
                child: ElevatedButton(
                  onPressed: onPressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PcColors.accent,
                    foregroundColor: PcColors.ink,
                    elevation: 0,
                    minimumSize: oneLine ? Size.zero : null,
                    padding: EdgeInsets.symmetric(horizontal: oneLine ? 10 : 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    textStyle: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: oneLine ? 13.5 : 12.5,
                        fontWeight: FontWeight.w800),
                  ),
                  child: Text(button),
                ),
              ),
            ],
            if (onClose != null)
              IconButton(
                onPressed: onClose,
                splashRadius: 14,
                iconSize: 16,
                color: PcColors.muted,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Network background: small dots linked by thin lines, like a network, with
// a few soft Wi-Fi arcs, tinted lightly with the skin's accent. The dots
// drift and pulse slowly. Drawn in code relative to the window size, so it
// scales from the bar window to maximised. Kept to the sides and very faint,
// so the code field, Connect and this PC's code stay easy to read.

/// The background always moves (Windows animations off and the other pauses
/// below still stop it). The old "Animated background" switch is gone and a
/// saved "off" (local option pca-animated-bg) is ignored.
final ValueNotifier<bool> pcAnimatedBg = ValueNotifier<bool>(true);

class PcNetworkBackground extends StatefulWidget {
  const PcNetworkBackground({Key? key}) : super(key: key);

  /// One full drift cycle.
  static const cycle = Duration(seconds: 24);

  @override
  State<PcNetworkBackground> createState() => _PcNetworkBackgroundState();
}

/// The drift is slow, so it is drawn at about 12 frames a second (not 60),
/// and not at all while the window is minimised or hidden, during a remote
/// session, with Windows animations off, or when switched off in the menu.
class _PcNetworkBackgroundState extends State<PcNetworkBackground> {
  static const _frame = Duration(milliseconds: 83);
  static const _idle = Duration(seconds: 1);

  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  bool _windowShown = true;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    pcAnimatedBg.addListener(_kick);
    _schedule(Duration.zero);
  }

  @override
  void dispose() {
    _timer?.cancel();
    pcAnimatedBg.removeListener(_kick);
    _phase.dispose();
    super.dispose();
  }

  void _kick() => _schedule(Duration.zero);

  void _schedule(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, _tick);
  }

  bool get _running =>
      mounted &&
      pcAnimatedBg.value &&
      _windowShown &&
      !stateGlobal.isMinimized &&
      pcLinkState() == PcLinkState.idle &&
      !_reduceMotion(context);

  Future<void> _tick() async {
    if (!mounted) return;
    // Window state is checked about once a second, not every frame.
    if (_ticks++ % 12 == 0 || !_clock.isRunning) {
      try {
        _windowShown = await windowManager.isVisible() &&
            !await windowManager.isMinimized();
      } catch (_) {
        _windowShown = true;
      }
      if (!mounted) return;
    }
    if (_running) {
      _clock.start();
      final ms = _clock.elapsedMilliseconds %
          PcNetworkBackground.cycle.inMilliseconds;
      _phase.value = ms / PcNetworkBackground.cycle.inMilliseconds;
      _schedule(_frame);
    } else {
      // Paused: keep the current picture, look again in a second.
      _clock.stop();
      _schedule(_idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = PcSkin.current.bgAsset;
    if (asset != null) {
      // A picture (Electric Blue's streaks) that drifts a few pixels to and
      // fro; slightly enlarged so its edges never show. Toned down so it
      // doesn't compete with the key art.
      final picture = RepaintBoundary(
        child: Transform.scale(
          scale: 1.06,
          child: Opacity(
            opacity: .6,
            child: SvgPicture.asset(asset,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity),
          ),
        ),
      );
      return IgnorePointer(
        child: ClipRect(
          child: ValueListenableBuilder<double>(
            valueListenable: _phase,
            child: picture,
            builder: (context, p, child) {
              final a = p * 2 * math.pi;
              return Transform.translate(
                  offset: Offset(14 * math.sin(a), 8 * math.cos(a)),
                  child: child);
            },
          ),
        ),
      );
    }
    // Toned down so the lines don't compete with the key art.
    return IgnorePointer(
      child: Opacity(
        opacity: .6,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _NetworkPainter(PcColors.accent, _phase),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _NetworkPainter extends CustomPainter {
  _NetworkPainter(this.accent, this.phase) : super(repaint: phase);
  final Color accent;
  final ValueListenable<double> phase;

  /// Dot positions (fractions of the window) and their own drift phase,
  /// fixed so the pattern is the same every time. None in the middle
  /// column (code field, Connect, this PC's code) or behind the corner logo.
  static final List<List<double>> _nodes = () {
    final r = math.Random(20260412);
    final out = <List<double>>[];
    while (out.length < 30) {
      final x = r.nextDouble(), y = r.nextDouble();
      if ((x - .5).abs() < .24) continue;
      if (x > .74 && y > .78) continue;
      out.add([x, y, r.nextDouble() * 2 * math.pi, .7 + r.nextDouble() * .6]);
    }
    return out;
  }();

  /// Wi-Fi arcs: centre (fractions) and size (fraction of the diagonal).
  static const _wifi = <List<double>>[
    [.11, .34, .045],
    [.90, .30, .035],
    [.16, .86, .030],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final d = math.sqrt(w * w + h * h);
    final rect = Offset.zero & size;
    final t = phase.value * 2 * math.pi;
    final tint = Color.lerp(Colors.white, accent, .55)!;

    // Faint accent glow in the two corners.
    for (final corner in [const Alignment(-1, -1), const Alignment(1, 1)]) {
      canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: corner,
              radius: .9,
              colors: [
                accent.withOpacity(.08),
                accent.withOpacity(.025),
                accent.withOpacity(0),
              ],
              stops: const [0, .45, 1],
            ).createShader(rect));
    }

    // Dots drift on small loops of their own.
    final drift = d * .012;
    final pts = [
      for (final n in _nodes)
        Offset(n[0] * w + drift * math.sin(t * n[3] + n[2]),
            n[1] * h + drift * math.cos(t * n[3] * .8 + n[2] * 1.7)),
    ];

    // Links between nearby dots, fainter the longer they are.
    final reach = math.max(70.0, d * .17);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        final dist = (pts[i] - pts[j]).distance;
        if (dist > reach) continue;
        line.color = tint.withOpacity(.10 * (1 - dist / reach));
        canvas.drawLine(pts[i], pts[j], line);
      }
    }

    // Dots: a soft accent halo and a small bright centre, gently pulsing.
    final r0 = math.max(1.4, d * .0022);
    final halo = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, r0 * 2);
    final dot = Paint();
    for (var i = 0; i < pts.length; i++) {
      final pulse = .5 + .5 * math.sin(t * 2 + _nodes[i][2]);
      halo.color = accent.withOpacity(.06 + .06 * pulse);
      canvas.drawCircle(pts[i], r0 * 2.6, halo);
      dot.color = tint.withOpacity(.20 + .12 * pulse);
      canvas.drawCircle(pts[i], r0, dot);
    }

    // Wi-Fi arcs: three rings above a dot, a slow ripple running outwards.
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, d * .0018);
    for (var k = 0; k < _wifi.length; k++) {
      final c = Offset(_wifi[k][0] * w, _wifi[k][1] * h);
      final step = d * _wifi[k][2] / 3;
      dot.color = tint.withOpacity(.22);
      canvas.drawCircle(c, r0, dot);
      for (var i = 1; i <= 3; i++) {
        final ripple = .5 + .5 * math.sin(t * 3 - i * 1.1 + k * 2.1);
        arc.color = accent.withOpacity(.05 + .08 * ripple);
        canvas.drawArc(Rect.fromCircle(center: c, radius: step * i),
            -math.pi * .75, math.pi * .5, false, arc);
      }
    }
  }

  @override
  bool shouldRepaint(_NetworkPainter old) =>
      old.accent != accent || old.phase != phase;
}

/// The home art (the PC Always key, a transparent PNG), drawn straight onto
/// the window background in every layout, tilted a little towards upright.
/// It scales smoothly with the window: its visible part is about 64% of the
/// window height, as wide as the room left of the code field allows, near
/// the left edge and in the upper part of the space between the logo strip
/// and the status bar / tiles. It never reaches the window edges, the logo,
/// the code field, Connect, the status bar or the tiles.
class PcKeyArt extends StatelessWidget {
  const PcKeyArt(
      {Key? key,
      this.columnWidth = kPcArtColumn,
      this.top = 0,
      this.bottom = 0,
      this.opacity = .85})
      : super(key: key);

  /// Brighter in the compact layouts, where the key is small.
  final double opacity;

  /// Width of the centred code field / Connect column.
  final double columnWidth;

  /// Space kept free above (logo strip) and below (status bar, tiles).
  final double top, bottom;

  static const asset = 'assets/pc_key_art.png';

  /// Picture size in pixels.
  static const _pw = 1144.0, _ph = 1466.0;

  /// The picture turns about this point (the middle of its visible part).
  static const _pivot = Offset(547.5, 751.5);

  /// Extra turn clockwise, towards upright: 20% of the key's ~38° tilt.
  static const _turn = 7.5 * math.pi / 180;

  /// The visible part after the turn, in picture pixels around [_pivot]
  /// (measured from the picture; the rest is fully transparent).
  static const _box = Rect.fromLTRB(-443, -579, 434, 591);

  static const _margin = 6.0;

  /// Smallest visible height when the window allows it (the minimum window
  /// size gives at least this), so the key and its logo stay recognisable.
  static const _minHeight = 140.0;

  /// Visible height as a share of the window height.
  static const _heightShare = .64;

  /// Where the visible part sits in the free height: 0 top, .5 middle.
  static const _lift = .2;

  /// Where it sits in the free width: 0 left, .5 middle.
  static const _shift = .25;

  /// Gap kept between the key and the code field; grows smoothly with the
  /// window (16 to 26px).
  static double gap(double windowWidth) =>
      (windowWidth * .026).clamp(16.0, 26.0).toDouble();

  /// The visible part's rectangle (after the turn) for a [body] of that
  /// size; null if there is no room at all.
  static Rect? _visible(Size body,
      {required double columnWidth, double top = 0, double bottom = 0}) {
    final ww = body.width, wh = body.height;
    final band = wh - top - bottom;
    final right = math.min(ww / 3, ww / 2 - columnWidth / 2 - gap(ww));
    final span = right - _margin;
    final aspect = _box.width / _box.height;
    var h = math.min(math.max(wh * _heightShare, _minHeight), band - 8);
    var w = h * aspect;
    if (w > span) {
      w = span;
      h = w / aspect;
    }
    if (w < 10 || h < 14) return null;
    return Rect.fromLTWH(_margin + (span - w) * _shift,
        top + 4 + (band - 8 - h) * _lift, w, h);
  }

  /// Where the whole, unturned picture goes; [build] turns it about [_pivot].
  static Rect? place(Size body,
      {required double columnWidth, double top = 0, double bottom = 0}) {
    final v = _visible(body,
        columnWidth: columnWidth, top: top, bottom: bottom);
    if (v == null) return null;
    final s = v.width / _box.width;
    final pivot = Offset(v.left - _box.left * s, v.top - _box.top * s);
    return Rect.fromLTWH(pivot.dx - _pivot.dx * s, pivot.dy - _pivot.dy * s,
        _pw * s, _ph * s);
  }

  /// Whether the home body [body] shows the key at no less than its own
  /// minimum height (the full layout's placement).
  static bool fullSizeAt(Size body) {
    final v = _visible(body,
        columnWidth: kPcArtColumn, top: kPcArtTop, bottom: kPcArtBottom);
    return v != null && v.height >= _minHeight - .5;
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, box) {
        final r = place(box.biggest,
            columnWidth: columnWidth, top: top, bottom: bottom);
        if (r == null) return const SizedBox.shrink();
        final dpr = MediaQuery.of(context).devicePixelRatio;
        return Stack(children: [
          Positioned.fromRect(
            rect: r,
            child: Transform.rotate(
              angle: _turn,
              alignment: Alignment(
                  _pivot.dx / _pw * 2 - 1, _pivot.dy / _ph * 2 - 1),
              child: Opacity(
                opacity: opacity,
                child: Image.asset(asset,
                    width: r.width,
                    height: r.height,
                    fit: BoxFit.contain,
                    // Decoded at twice the drawn size and scaled with the
                    // best filter, so thin details survive.
                    filterQuality: FilterQuality.high,
                    cacheHeight:
                        (r.height * dpr * 2).round().clamp(1, _ph.toInt())),
              ),
            ),
          ),
        ]);
      }),
    );
  }
}
class PcAmbientGlow extends StatelessWidget {
  const PcAmbientGlow({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(540 / 330, 1, 1),
          child: Container(
            width: 330,
            height: 330,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  PcColors.accent.withOpacity(.06),
                  Color.lerp(PcColors.accent, Colors.white, .5)!
                      .withOpacity(.045),
                  Color.lerp(PcColors.accent, Colors.white, .85)!
                      .withOpacity(.024),
                  PcColors.accent.withOpacity(0),
                ],
                stops: [0, .30, .58, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A soft, faint beam of light from just under the title bar down towards the
/// code field, tinted with the skin's accent. Fills its box: narrow at the
/// top, wider and fading out at the bottom.
class PcLightBeam extends StatelessWidget {
  const PcLightBeam({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // Clipped to its own box, so its blur never spills up into the title bar.
    return IgnorePointer(
      child: ClipRect(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 6),
          child: CustomPaint(
              painter: _PcBeamPainter(PcColors.accent, PcSkin.generation)),
        ),
      ),
    );
  }
}

class _PcBeamPainter extends CustomPainter {
  _PcBeamPainter(this.color, this.skin);
  final Color color;
  final int skin;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = size.width * .05;
    final bottom = size.width * .19;
    final path = Path()
      ..moveTo(cx - top, 0)
      ..lineTo(cx + top, 0)
      ..lineTo(cx + bottom, size.height)
      ..lineTo(cx - bottom, size.height)
      ..close();
    final light = Color.lerp(color, Colors.white, .35)!;
    canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              light.withOpacity(.10),
              light.withOpacity(.045),
              light.withOpacity(0),
            ],
            stops: const [0, .55, 1],
          ).createShader(Offset.zero & size));
  }

  @override
  bool shouldRepaint(_PcBeamPainter old) =>
      old.color != color || old.skin != skin;
}

/// Centred screens (Passcode, PC PIN setup): scroll without a scrollbar next
/// to the card.
Widget pcScrollNoBar(BuildContext context, Widget child) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: child);

/// Centred screens (Passcode): [child] centred in the window; when the window
/// is too small it scrolls, with the scrollbar at the window's right edge
/// (not next to the card).
Widget pcCentredScroll(Widget child) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minWidth: c.maxWidth, minHeight: c.maxHeight),
            child: Center(child: child),
          ),
        ));


/// This PC's own code with a copy button, so someone else can enter it to connect.
/// True when [code] is this PC's own code (spaces ignored).
bool pcIsOwnCode(String code) {
  String digits(String s) => s.replaceAll(RegExp(r'\s'), '');
  final mine = digits(gFFI.serverModel.serverId.text);
  return mine.isNotEmpty && digits(code) == mine;
}

const kPcOwnCodeMessage =
    "That's this PC's code. Enter the code of the PC you want to reach.";

OverlayEntry? _pcNotice;
Timer? _pcNoticeTimer;

/// A short one-line notice along the bottom of the window, in the app's
/// style; it shrinks to fit the bar window and goes after a few seconds.
void pcShowNotice(String text,
    {Duration timeout = const Duration(seconds: 5)}) {
  final overlay = globalKey.currentState?.overlay;
  if (overlay == null) return;
  _pcNoticeTimer?.cancel();
  _pcNotice?.remove();
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      left: 12,
      right: 12,
      bottom: 8,
      child: IgnorePointer(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: PcColors.input,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: PcColors.accent.withOpacity(.6)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 15, color: PcColors.accent),
                  const SizedBox(width: 8),
                  Text(text,
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 12.5,
                          decoration: TextDecoration.none,
                          fontWeight: FontWeight.w500,
                          color: PcColors.text)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  _pcNotice = entry;
  overlay.insert(entry);
  _pcNoticeTimer = Timer(timeout, () {
    if (_pcNotice == entry) {
      entry.remove();
      _pcNotice = null;
    }
  });
}

const kPcPortableNote =
    'This stick connects out only. To reach this PC remotely, install PC Always.';

/// Hover line on the link icon at the left end of the code box.
const kPcLinkIconTip = 'Click to type the code of the PC you want to connect to.';

/// The link icon at the left end of the code box: one line on hover, and a
/// click calls [onTap] (puts the cursor in the box). (Until build 34 it sat
/// under IgnorePointer with no tooltip: hovering it did nothing.)
class PcLinkIcon extends StatelessWidget {
  const PcLinkIcon({super.key, required this.focused, required this.onTap});
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: kPcLinkIconTip,
      waitDuration: const Duration(milliseconds: 400),
      textStyle: TextStyle(
          fontFamily: kPcUiFont, fontSize: 12.5, color: PcColors.text),
      decoration: BoxDecoration(
        color: PcSkin.current.bar,
        border: Border.all(color: PcColors.accent.withOpacity(.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Icon(Icons.link_rounded,
              size: 21,
              color: PcColors.accent.withOpacity(focused ? 1 : .8)),
        ),
      ),
    );
  }
}

/// The line under "Your code".
const kPcOwnCodeHint = 'Give this to anyone who wants to connect to you.';

class PcOwnCode extends StatelessWidget {
  const PcOwnCode({Key? key}) : super(key: key);

  /// The line under the Connect button. What the code is for is a hover
  /// line on "Your code" (a visible line under it until build 36).
  static const rowHeight = 32.0;
  static const height = rowHeight;

  @override
  Widget build(BuildContext context) {
    // The USB stick copy only connects out: it has no code of its own, so
    // this line says so instead (same height, so the layout does not move).
    if (pcIsPortable()) {
      return SizedBox(
        height: height,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(kPcPortableNote,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 13,
                    color: PcColors.soft)),
          ),
        ),
      );
    }
    final id = gFFI.serverModel.serverId;
    const codeSize = 17.5;
    final row = SizedBox(
      height: rowHeight,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: id,
        builder: (context, value, _) {
          final code = value.text.trim();
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Hover: what the code is for, just below the row (never
                // over the code or the copy icon).
                PcSideTooltip(
                  message: kPcOwnCodeHint,
                  targetAnchor: Alignment.bottomLeft,
                  followerAnchor: Alignment.topLeft,
                  offset: const Offset(-12, 8),
                  fontSize: 15,
                  maxWidth: 440,
                  child: Text('Your code:',
                      style: TextStyle(
                          fontFamily: kPcUiFont,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: PcColors.text)),
                ),
                const SizedBox(width: 8),
                SelectableText(code.isEmpty ? '…' : code,
                    style: const TextStyle(
                        fontFamily: kPcCodeFont,
                        fontSize: codeSize,
                        fontWeight: FontWeight.w600,
                        letterSpacing: codeSize * .06,
                        color: PcColors.strong)),
                const SizedBox(width: 2),
                Tooltip(
                  message: translate('Copy'),
                  child: GestureDetector(
                    onTap: code.isEmpty
                        ? null
                        : () {
                            Clipboard.setData(
                                ClipboardData(text: code.replaceAll(' ', '')));
                            showToast(translate('Copied'));
                          },
                    child: const SizedBox(
                      width: 26,
                      height: 26,
                      child: Center(
                          child: PcHoverIcon(
                              icon: Icons.copy_rounded,
                              size: 15,
                              color: PcColors.soft)),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text('Share this',
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: 13,
                        color: PcColors.soft)),
              ],
            ),
          );
        },
      ),
    );
    return row;
  }
}

// ---------------------------------------------------------------------------
// One home layout at every size. The window cannot be dragged smaller than the
// size its content really needs, measured from the laid-out widgets (see
// [pcHomeMinBody]); nothing hides, collapses or moves as it shrinks.

/// The centred code column (field, Connect, this PC's code), measured.
final pcHomeColumnKey = GlobalKey();

/// The prompt cards (install, update, permissions) above the column, measured.
final pcHomeCardsKey = GlobalKey();

/// Above the code field inside the centred code column: the same height as
/// this PC's code line below it, so the field and Connect stay centred.
const double kPcColumnTopSpacer = 10 + PcOwnCode.height;

/// Where the prompt cards go: [child] centred across, its top level with
/// the top of Favorites (just under the title bar, [top] being the title
/// bar's bottom). Laid over the page: nothing else moves when a card shows
/// or goes; the window's minimum keeps the code field clear of it.
class PcCardsSlot extends StatelessWidget {
  const PcCardsSlot({super.key, required this.top, required this.child});
  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
        delegate: _PcCardsLayout(top + kPcFavoritesTop - kPcCaptionHeight),
        child: child,
      );
}

class _PcCardsLayout extends SingleChildLayoutDelegate {
  _PcCardsLayout(this.top);
  final double top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset((size.width - child.width) / 2, top);

  @override
  bool shouldRelayout(_PcCardsLayout old) => old.top != top;
}

/// Favorites column width (the approved size; never narrower).
const double kPcFavoritesWidth = 240;

/// The heading over the favourite tiles (home screen and gear menu).
const kPcFavoritesHeading = 'One-Click / Favorites';

/// Gap kept between any two elements at the minimum size.
const double kPcMinGap = 12;

/// Where the full layout puts things (shared with [pcHomeMinBody]).
const double kPcStatusLeft = 18, kPcStatusBottom = 16;
const double kPcFavoritesRight = 14, kPcFavoritesBottom = 12;
const double kPcFavoritesTop = kPcCaptionHeight + 10;
const double kPcArtTop = kPcCaptionHeight + 4, kPcArtBottom = 78;
const double kPcArtColumn = 420;

/// Smallest home body (the window without its frame) where every element
/// keeps its place and full size: the code [column] centred, the prompt
/// [cards] above it (zero height when there are none), [favorites] top-right,
/// the longest [status] bottom-left, and the key art at no less than its own
/// minimum. All sizes are as laid out, in logical pixels.
Size pcHomeMinBody({
  required Size column,
  required Size cards,
  required Size favorites,
  required Size status,
}) {
  final fav = favorites.width + kPcFavoritesRight + kPcMinGap;
  // Width: Favorites right of the centred column (and of the cards when there
  // are any), the key art left of it, the status line on its own.
  var w = column.width + 2 * fav;
  if (cards.height > 0) w = math.max(w, cards.width + 2 * fav);
  w = math.max(w, kPcStatusLeft + status.width + kPcMinGap);
  while (!PcKeyArt.fullSizeAt(Size(w, 100000))) {
    w += 1;
  }
  // Height: the column, centred, clear of the title bar and the cards above
  // and of the status line below.
  // A card sits at the top, level with Favorites; the code field (below the
  // column's top spacer) stays a gap below it.
  final above = math.max(
      kPcCaptionHeight + kPcMinGap,
      cards.height > 0
          ? kPcFavoritesTop + cards.height + kPcMinGap - kPcColumnTopSpacer
          : 0.0);
  final below = kPcStatusBottom + status.height + kPcMinGap;
  var h = column.height + 2 * math.max(above, below);
  // Favorites from under the title bar down; clear of the status line when
  // the two could meet side by side.
  final side = kPcStatusLeft + status.width + kPcMinGap >
      w - favorites.width - kPcFavoritesRight;
  h = math.max(
      h,
      kPcFavoritesTop +
          favorites.height +
          (side ? kPcMinGap + status.height + kPcStatusBottom : kPcFavoritesBottom));
  while (!PcKeyArt.fullSizeAt(Size(w, h))) {
    h += 1;
  }
  return Size(w.ceilToDouble(), h.ceilToDouble());
}

/// Moves the window when an empty area is pressed and dragged.
/// Placed underneath the content, so the field and buttons keep their clicks.
class PcWindowDragArea extends StatelessWidget {
  const PcWindowDragArea({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => windowManager.startDragging(),
    );
  }
}

/// The title bar's empty part, under the home page's content: double-click
/// steps through the window's three sizes (see [pcCycleWindowSize]). It lies under the gear and the other
/// controls, so their clicks never reach it and are never held back while
/// Flutter waits to see whether a second click follows.
class PcTitleBarDoubleClick extends StatelessWidget {
  const PcTitleBarDoubleClick({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => windowManager.startDragging(),
      onDoubleTap: pcCycleWindowSize,
    );
  }
}

/// The title bar's colour (the skin's, darker than the window), drawn under
/// the home page's content and the caption strip, with a thin, subtle line
/// in the skin's accent along its bottom edge (drawn inside the bar, so
/// nothing moves), so the bar reads clearly on near-black skins too.
class PcTitleBarBackground extends StatelessWidget {
  const PcTitleBarBackground({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => IgnorePointer(
          child: DecoratedBox(
        decoration: BoxDecoration(
          color: PcSkin.current.bar,
          border: Border(
              bottom: BorderSide(
                  color: PcSkin.current.accent.withOpacity(.28), width: 1)),
        ),
      ));
}

/// The red of "Service not running" and the menu's Disconnect.
const kPcDangerRed = Color(0xFFE5484D);

/// Height of the frameless home screen's top strip (drag area and window buttons).
const double kPcCaptionHeight = 46;

/// Width taken by the minimize, maximize and close buttons in the top-right
/// corner.
const double kPcCaptionButtonsWidth = 3 * 34 + 6;

/// The strip's logo, at its original proportions (1 = the original 70px
/// header logo): "PC" about 32px tall, "ALWAYS" easy to read.
const double kPcCaptionLogoScale = .46;

/// The home screen has no title bar: this strip along the top moves the window
/// (Windows snap included, as it uses the system move; double-click to
/// maximize is under the page, see [PcTitleBarDoubleClick]), and small minimize, maximize/restore and close
/// buttons sit in the top-right.
/// It lies over the screen: the drag area is translucent, so whatever is under
/// it still gets its clicks.
class PcCaptionStrip extends StatefulWidget {
  const PcCaptionStrip({Key? key, this.onClose}) : super(key: key);

  /// Asked before closing, like the old title bar's close button.
  final Future<bool> Function()? onClose;

  @override
  State<PcCaptionStrip> createState() => _PcCaptionStripState();
}

class _PcCaptionStripState extends State<PcCaptionStrip> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) {
      if (mounted && v != _maximized) setState(() => _maximized = v);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  // Compact <-> standard (1120x700); never maximised. A title-bar
  // double-click still steps through all three sizes.
  Future<void> _toggleMaximize() => pcMaxButtonWindowSize();

  @override
  Widget build(BuildContext context) {
    // The bar's colour is painted by the home page under its content (see
    // PcTitleBarBackground), so the gear stays visible. The faint line under
    // the strip takes no clicks: a decorated box would count its whole area as
    // hit and swallow clicks meant for the home page, such as the gear's.
    return SizedBox(
      height: kPcCaptionHeight,
      child: Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 1,
          child: IgnorePointer(
              child: ColoredBox(color: PcColors.accent.withOpacity(.18))),
        ),
        Positioned.fill(child: _buildRow()),
      ]),
    );
  }

  Widget _buildRow() {
    return Row(
      children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              // Drag only. Double-click is caught under the page (see
              // PcTitleBarDoubleClick): a double-tap listener here would hold
              // every click on the strip, the gear's included, for the
              // double-click time.
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => windowManager.startDragging(),
              ),
            ),
            // Small logo top-left; it lets presses through, so the
            // window can be dragged by it too.
            const Positioned(
              left: 12,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                    child: PcAlwaysLogo(
                        scale: kPcCaptionLogoScale, bright: true)),
              ),
            ),
          ]),
        ),
        _PcCaptionButton(
          tooltip: 'Minimize',
          icon: Icons.remove_rounded,
          onTap: () => windowManager.minimize(),
        ),
        _PcCaptionButton(
          tooltip: _maximized ? 'Restore' : 'Maximize',
          icon: _maximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          iconSize: _maximized ? 12 : 15,
          onTap: _toggleMaximize,
        ),
        _PcCaptionButton(
          tooltip: 'Close',
          icon: Icons.close_rounded,
          isClose: true,
          onTap: () async {
            if (await widget.onClose?.call() ?? true) {
              // Same as the old close button: the main window's own close
              // handling (tray, open sessions) runs from here.
              Future.delayed(Duration.zero, () => windowManager.close());
            }
          },
        ),
        const SizedBox(width: 6),
      ],
    );
  }
}

/// Lays [child] out at the window size divided by [scale], then scales it up
/// evenly to fill the window: the whole home layout grows in a large or
/// maximized window instead of staying small in the middle.
class PcScaledLayout extends StatelessWidget {
  const PcScaledLayout({Key? key, required this.scale, required this.child})
      : super(key: key);
  final double scale;
  final Widget child;

  /// Scale for a window of [size]: 1 up to about 1100x700 (the approved
  /// layout unchanged), then growing evenly with the window, at most 1.8.
  static double scaleFor(Size size) {
    final s = math.min(size.width / 1100, size.height / 700);
    return s.clamp(1.0, 1.8).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (scale <= 1.0) return child;
    return LayoutBuilder(builder: (context, c) {
      // Pinned to the window's size: with loose constraints FittedBox kept
      // the child's own (unscaled) size, so a large or maximised window
      // showed the layout small in its top-left corner.
      return SizedBox(
        width: c.maxWidth,
        height: c.maxHeight,
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: c.maxWidth / scale,
            height: c.maxHeight / scale,
            child: child,
          ),
        ),
      );
    });
  }
}

class _PcCaptionButton extends StatefulWidget {
  const _PcCaptionButton(
      {required this.tooltip,
      required this.icon,
      required this.onTap,
      this.iconSize = 15,
      this.isClose = false});

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final double iconSize;
  final bool isClose;

  @override
  State<_PcCaptionButton> createState() => _PcCaptionButtonState();
}

class _PcCaptionButtonState extends State<_PcCaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    // Skin accent on hover; close turns a soft red, as people expect.
    final Color bg = !_hover
        ? Colors.transparent
        : widget.isClose
            ? const Color(0xFFE5484D)
            : PcColors.accent.withOpacity(0.16);
    final Color fg = !_hover
        ? PcColors.muted
        : widget.isClose
            ? Colors.white
            : PcColors.accent;
    return Tooltip(
      message: translate(widget.tooltip),
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 34,
              height: 24,
              decoration: BoxDecoration(
                  color: bg, borderRadius: BorderRadius.circular(6)),
              child: Icon(widget.icon, size: widget.iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small status dot; hovering it shows the full status.
class PcStatusDot extends StatefulWidget {
  const PcStatusDot({Key? key}) : super(key: key);

  @override
  State<PcStatusDot> createState() => _PcStatusDotState();
}

class _PcStatusDotState extends State<PcStatusDot> {

  @override
  void initState() {
    super.initState();
    rustDeskWinManager.registerActiveWindowListener(_onWindowsChanged);
    _onWindowsChanged();
  }

  @override
  void dispose() {
    rustDeskWinManager.unregisterActiveWindowListener(_onWindowsChanged);
    super.dispose();
  }

  Future<void> _onWindowsChanged() async => pcPurgeClosedSessions();

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final stopped = Get.isRegistered<RxBool>(tag: 'stop-service') &&
          Get.find<RxBool>(tag: 'stop-service').value;
      final status = stateGlobal.svcStatus.value;
      final link = pcLinkState();
      final unencrypted = !stopped && link == PcLinkState.notEncrypted;
      final Color dot;
      final String label;
      if (stopped) {
        dot = kColorWarn;
        label = translate('Service is not running');
      } else if (status == SvcStatus.connecting) {
        dot = kColorWarn;
        label = translate('connecting_status');
      } else if (status == SvcStatus.ready) {
        dot = PcColors.green;
        label = translate('Ready');
      } else {
        dot = const Color(0xFFE04F5F);
        label = translate('not_ready_status');
      }
      return Tooltip(
        message:
            unencrypted ? '$label  ·  Not encrypted' : label,
        textStyle: TextStyle(
            fontFamily: kPcUiFont, fontSize: 12, color: PcColors.soft),
        decoration: BoxDecoration(
          color: PcColors.bg,
          border: Border.all(color: PcColors.edge),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SizedBox(
          width: 22,
          height: 22,
          child: Center(
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                  color: unencrypted ? kColorWarn : dot, shape: BoxShape.circle),
            ),
          ),
        ),
      );
    });
  }
}

// ---------------------------------------------------------------------------
// Gear menu as a panel that slides in from the right edge of the window.
// Closes on a click outside it or on Esc.

/// Whether this USB stick has no home PC yet.
Future<bool> pcStickNeedsHomePcCheck() async {
  try {
    return await bind.mainGetCommon(key: 'pca-has-home-pc') == 'false';
  } catch (_) {
    return false;
  }
}

class PcSideMenu extends StatefulWidget {
  const PcSideMenu({
    Key? key,
    required this.open,
    required this.onClose,
    required this.onSettings,
    required this.onRecent,
    required this.onHelp,
    this.onShare,
    this.onPaired,
    this.onChangePin,
    this.onAbout,
    this.onSetupHome,
    this.onRecover,
    this.onDisconnect,
    this.onConnections,
    this.width = 260,
    this.bottomInset = 0,
  }) : super(key: key);

  final bool open;
  final VoidCallback onClose;
  final VoidCallback onSettings;
  final VoidCallback onRecent;
  final VoidCallback onHelp;
  /// Null on the USB stick copy: it cannot be shared (no service).
  final VoidCallback? onShare;

  /// Home PC only: "Paired devices".
  final VoidCallback? onPaired;

  /// Home PC only: "Change PC PIN".
  final VoidCallback? onChangePin;
  final VoidCallback? onAbout;

  /// USB stick only: "Set up this PC as your home PC" (shown only while the
  /// stick has no home PC) and "Recover access".
  final VoidCallback? onSetupHome;
  final VoidCallback? onRecover;

  /// "Disconnect" and "Connections": only while someone is connected to
  /// this PC (null otherwise).
  final VoidCallback? onDisconnect;
  final VoidCallback? onConnections;
  final double width;

  /// Space left free at the bottom (compact mode keeps its bottom bar visible).
  final double bottomInset;

  @override
  State<PcSideMenu> createState() => _PcSideMenuState();
}

class _PcSideMenuState extends State<PcSideMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 220))
    ..value = widget.open ? 1 : 0;

  /// Whether the stick has no home PC yet (setup is offered then only).
  bool _needsHome = false;

  void _checkHome() {
    if (widget.onSetupHome == null) return;
    pcStickNeedsHomePcCheck().then((v) {
      if (mounted && v != _needsHome) setState(() => _needsHome = v);
    });
  }

  @override
  void initState() {
    super.initState();
    _checkHome();
  }

  @override
  void didUpdateWidget(PcSideMenu old) {
    super.didUpdateWidget(old);
    if (widget.open && !old.open) _checkHome();
    if (widget.open != old.open) {
      // Plays even with Windows animation effects off: the slide is short and
      // shows where the menu came from.
      if (widget.open) {
        _c.forward();
      } else {
        _c.reverse();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _run(VoidCallback action) {
    widget.onClose();
    action();
  }

  Widget _item(IconData icon, String label, VoidCallback onTap) {
    return _PcPanelItem(icon: icon, label: label, onTap: () => _run(onTap));
  }

  Widget _panel() {
    return Container(
      decoration: BoxDecoration(
        color: PcColors.input,
        border: Border(left: BorderSide(color: PcColors.edge)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(.6),
              blurRadius: 30,
              offset: const Offset(-6, 0))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // Starts below the window's minimize and close buttons.
            padding: const EdgeInsets.fromLTRB(18, 4 + kPcCaptionHeight, 8, 8),
            child: Row(children: [
              Text('Menu',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const Spacer(),
              Tooltip(
                message: translate('Close'),
                child: GestureDetector(
                  onTap: widget.onClose,
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                        child: PcHoverIcon(icon: Icons.close_rounded, size: 18)),
                  ),
                ),
              ),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: PcMinWhileShown(
                // While open, the window keeps room for the whole menu: its
                // header (under the title bar) and every item.
                part: 'menu',
                extra: const Size(0, 4 + kPcCaptionHeight + 8 + 32 + 8),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The installed PC's own code, always findable here. The
                  // USB stick has no code of its own (it only connects out).
                  if (!pcIsPortable()) ...[
                    const _PcMenuOwnCode(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 6, horizontal: 6),
                      child: Divider(height: 1, color: PcColors.edge),
                    ),
                  ],
                  // Favorites are always here too, also when the home screen
                  // is too narrow to show them beside the code field.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
                    child: PcFavoritesColumn(width: widget.width - 28),
                  ),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                    child: Divider(height: 1, color: PcColors.edge),
                  ),
                  // Red while someone is connected to this PC; greyed
                  // "No active connection" otherwise (after Disconnect too).
                  if (widget.onDisconnect != null)
                    _PcPanelItem(
                        icon: Icons.link_off_rounded,
                        label: 'Disconnect',
                        color: kPcDangerRed,
                        onTap: () => _run(widget.onDisconnect!))
                  else if (!pcIsPortable())
                    const _PcPanelItem(
                        icon: Icons.link_off_rounded,
                        label: 'No active connection',
                        onTap: null),
                  if (widget.onConnections != null)
                    _item(Icons.people_outline_rounded, 'Connections',
                        widget.onConnections!),
                  _item(Icons.settings_outlined, translate('Settings'),
                      widget.onSettings),
                  _item(Icons.history, 'Recent & saved PCs', widget.onRecent),
                  if (widget.onPaired != null)
                    _item(Icons.usb_rounded, 'Paired devices', widget.onPaired!),
                  if (widget.onChangePin != null)
                    _item(Icons.pin_outlined, 'Change PC PIN', widget.onChangePin!),
                  if (widget.onSetupHome != null && _needsHome)
                    _item(Icons.home_outlined, 'Set up this PC as your home PC',
                        widget.onSetupHome!),
                  if (widget.onRecover != null)
                    _item(Icons.key_rounded, 'Recover access', widget.onRecover!),
                  _item(Icons.help_outline_rounded, 'Help', widget.onHelp),
                  if (widget.onAbout != null)
                    _item(Icons.info_outline_rounded, 'About', widget.onAbout!),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                    child: Divider(height: 1, color: PcColors.edge),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Text('Appearance',
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 12,
                            color: PcColors.muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                    child: PcSkinPicker(onChanged: () => setState(() {})),
                  ),
                  if (widget.onShare != null) ...[
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                      child: Divider(height: 1, color: PcColors.edge),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 4, 12, 2),
                      child: Text('Need help?',
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: 12,
                              color: PcColors.muted)),
                    ),
                    _item(Icons.share_outlined,
                          'Share this PC with someone you trust', widget.onShare!),
                  ],
                ],
              )),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        if (_c.value == 0) return const SizedBox.shrink();
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): widget.onClose
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Outside click closes the panel (no dimming, so nothing is hidden).
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onClose,
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: widget.bottomInset,
                  right: -widget.width * (1 - t),
                  width: widget.width,
                  child: _panel(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Gear panel: "This PC's code", the code itself and a copy button.
class _PcMenuOwnCode extends StatelessWidget {
  const _PcMenuOwnCode();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("This PC's code",
              style: TextStyle(
                  fontFamily: kPcUiFont, fontSize: 12, color: PcColors.muted)),
          const SizedBox(height: 2),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: gFFI.serverModel.serverId,
            builder: (context, value, _) {
              final code = value.text.trim();
              return Row(children: [
                // Shrinks to fit a narrow panel; never cut off.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SelectableText(code.isEmpty ? '…' : code,
                        style: TextStyle(
                            fontFamily: kPcCodeFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 18 * .06,
                            color: PcColors.strong)),
                  ),
                ),
                Tooltip(
                  message: translate('Copy'),
                  child: GestureDetector(
                    onTap: code.isEmpty
                        ? null
                        : () {
                            Clipboard.setData(
                                ClipboardData(text: code.replaceAll(' ', '')));
                            showToast(translate('Copied'));
                          },
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Center(
                          child: PcHoverIcon(
                              icon: Icons.copy_rounded,
                              size: 17,
                              color: PcColors.soft)),
                    ),
                  ),
                ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

/// One round swatch per colour skin: the skin's background with its accent
/// in the middle. Applies at once and is remembered.
class PcSkinPicker extends StatelessWidget {
  const PcSkinPicker({Key? key, this.onChanged}) : super(key: key);
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in PcSkin.all)
          Tooltip(
            message: s.name,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () async {
                  await PcSkin.set(s);
                  onChanged?.call();
                },
                child: Semantics(
                  button: true,
                  selected: s.id == PcSkin.current.id,
                  label: s.name,
                  child: Container(
                    width: 26,
                    height: 26,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: s.id == PcSkin.current.id
                              ? PcColors.accent
                              : PcColors.edge,
                          width: 2),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.bg,
                        border: Border.all(
                            color: Color.lerp(s.bg, Colors.white, .18)!),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle, color: s.accent),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PcPanelItem extends StatefulWidget {
  const _PcPanelItem(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.color});
  final IconData icon;
  final String label;

  /// The label and icon colour (hover too), e.g. red for Disconnect.
  final Color? color;

  /// Null: greyed out.
  final VoidCallback? onTap;

  @override
  State<_PcPanelItem> createState() => _PcPanelItemState();
}

class _PcPanelItemState extends State<_PcPanelItem> {
  bool _hover = false;

  Widget _disabled() {
    final color = PcColors.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(widget.icon, size: 17, color: color),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.label,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: color)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return _disabled();
    final color =
        widget.color ?? (_hover ? PcColors.accent : PcColors.text);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: _hover ? PcColors.hover : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Icon(widget.icon, size: 17, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.label,
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: color)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A hover tooltip in the overlay, placed by anchors on [child]: by default
/// directly below it, right edges aligned, with a small gap (the One-Click
/// tile: it never covers the tile or its button, never reaches the title
/// bar). Appears after a short wait, goes when the pointer leaves.
/// [opaque] false lets clicks reach what lies under [child] (a hover-only
/// label drawn over a text field).
class PcSideTooltip extends StatefulWidget {
  const PcSideTooltip(
      {super.key,
      required this.message,
      required this.child,
      this.targetAnchor = Alignment.bottomRight,
      this.followerAnchor = Alignment.topRight,
      this.offset = const Offset(0, 6),
      this.fontSize = 12.5,
      this.maxWidth = 250,
      this.opaque = true});
  final String message;
  final Widget child;
  final Alignment targetAnchor;
  final Alignment followerAnchor;
  final Offset offset;
  final double fontSize;
  final double maxWidth;
  final bool opaque;

  @override
  State<PcSideTooltip> createState() => _PcSideTooltipState();
}

class _PcSideTooltipState extends State<PcSideTooltip> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  Timer? _wait;

  void _enter() {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 450), () {
      if (mounted) _portal.show();
    });
  }

  void _exit() {
    _wait?.cancel();
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      // In a loose Stack, so the follower is the tooltip's own size.
      overlayChildBuilder: (context) => Stack(children: [
        CompositedTransformFollower(
          link: _link,
          targetAnchor: widget.targetAnchor,
          followerAnchor: widget.followerAnchor,
          offset: widget.offset,
          child: Material(
            type: MaterialType.transparency,
            child: IgnorePointer(
              child: Container(
                constraints: BoxConstraints(maxWidth: widget.maxWidth),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: PcSkin.current.bar,
                  border: Border.all(color: PcColors.accent.withOpacity(.5)),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(.4), blurRadius: 12)
                  ],
                ),
                child: Text(widget.message,
                    style: TextStyle(
                        fontFamily: kPcUiFont,
                        fontSize: widget.fontSize,
                        height: 1.4,
                        decoration: TextDecoration.none,
                        fontWeight: FontWeight.w400,
                        color: PcColors.text)),
              ),
            ),
          ),
        ),
      ]),
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          opaque: widget.opaque,
          onEnter: (_) => _enter(),
          onExit: (_) => _exit(),
          child: widget.child,
        ),
      ),
    );
  }
}
