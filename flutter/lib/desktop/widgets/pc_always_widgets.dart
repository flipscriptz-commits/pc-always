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
/// Build 43: PC codes. Bahnschrift comes with Windows 10/11; its zero is a
/// plain narrow oval that can't be taken for an 8. Flutter finds it only by
/// its family name ("Bahnschrift SemiCondensed" is not found by name).
const kPcCodeFont = 'Bahnschrift';
const kPcCodeFallback = ['Segoe UI'];

/// Fixed-width text that isn't a PC code (version, build, problem report).
const kPcMonoFont = 'JetBrainsMono';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

double _easeInOut(double t) => Curves.easeInOut.transform(t.clamp(0.0, 1.0));

// ---------------------------------------------------------------------------
// Tapered yellow line (thick middle, pointed ends), optional glow and shimmer.

class _TaperPainter extends CustomPainter {
  _TaperPainter(
      {required this.opacity,
      required this.glow,
      this.shimmer,
      required this.color});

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
      // Build 38: a wider, subtle glow in the skin's colour while focused.
      canvas.drawPath(
          path,
          Paint()
            ..color = color.withOpacity(.22 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13));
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
  const PcTaperedLine({
    Key? key,
    this.focused = true,
    this.shimmer = false,
    this.height = 3,
  }) : super(key: key);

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
  _WifiMarkPainter(this.seconds, [this.scale = 1]) : skin = PcSkin.generation;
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
        Rect.fromLTWH(
            -f * .2, -f * .2, size.width + f * .6, size.height + f * .4),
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

  /// Laid-out width at [scale] ("PC", gap, "ALWAYS" with its trailing letter
  /// spacing), worked out the same way as [build].
  static double width(double scale) {
    final k = scale;
    final pc = TextPainter(
        text: TextSpan(
            text: 'PC',
            style: TextStyle(
                fontFamily: kPcBrandFont,
                fontSize: 70 * k,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
                letterSpacing: -0.7 * k,
                height: 1.0)),
        textDirection: TextDirection.ltr)
      ..layout();
    final always = TextPainter(
        text: TextSpan(
            text: 'ALWAYS',
            style: TextStyle(
                fontFamily: kPcUiFont,
                fontSize: 26 * k,
                fontWeight: FontWeight.w600,
                letterSpacing: 26 * k * _tracking,
                height: 1.0)),
        textDirection: TextDirection.ltr)
      ..layout();
    return pc.width + 7 * k + always.width;
  }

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
    final baseline =
        tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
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
                  Text('PC',
                      style: pcStyle.copyWith(color: Colors.transparent)),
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
        TextSpan(text: 'You’re home.', style: TextStyle(color: Colors.white)),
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
// Connect button: the USB key (build 38).

/// The Connect button (build 38): the black USB key (assets/pc_connect_key.png,
/// cut out of the supplied photo with a clean edge and turned level: ring on
/// the left, gold contacts on the right), with "CONNECT" engraved on its
/// body in muted silver-white Michroma, leaning slightly, from clear of the
/// ring hole to the contacts. A narrow halo in the skin's colour hugs the
/// key's outline (never above it); there is no drop shadow.
/// A glossy, fresh-paint finish is drawn over the body (not over the label
/// or the contacts): a soft highlight along the top, a thin bright edge
/// along the upper outline and a reflection from lighter at the top to deep
/// black at the bottom.
/// Pressing (click, Enter or Space while focused) moves it down and dims
/// the halo; hover brightens the highlight and the halo; keyboard focus
/// draws a ring; with no [onPressed] it is greyed out and does nothing.
/// The Connect button's label (the app is English only), in capitals.
const kPcConnectLabel = 'CONNECT';

/// The Connect label's font: Michroma (picked in build 38), a wide, sleek
/// sans; only its regular weight exists, so it is not made bolder.
const kPcConnectFont = 'Michroma';

class PcConnectButton extends StatefulWidget {
  const PcConnectButton(
      {Key? key,
      required this.onPressed,
      this.compact = false,
      this.labelFont = kPcConnectFont})
      : super(key: key);
  final VoidCallback? onPressed;
  final bool compact;

  /// The label's font family (see [kPcConnectFont]).
  final String labelFont;

  /// The key picture.
  static const asset = 'assets/pc_connect_key.png';

  /// Picture size in pixels; the key is drawn at this shape, never
  /// stretched.
  static const pictureSize = Size(1399, 454);

  /// In the picture: where the plug starts, and the band between the ring
  /// hole (it ends at x 187) and the gold contacts (from x 1169), over the
  /// shaft (y 96 to 346). The label is centred in it, with equal gaps at
  /// both ends.
  static const plugLeft = 1135.0;
  static const labelBand = Rect.fromLTRB(187, 96, 1169, 346);

  /// The label's width as a share of the band.
  static const labelShare = .74;

  static Future<ui.Image?>? _image;
  static Future<ui.Image?> loadImage() => _image ??= () async {
        try {
          final data = await rootBundle.load(asset);
          final codec =
              await ui.instantiateImageCodec(data.buffer.asUint8List());
          return (await codec.getNextFrame()).image;
        } catch (e) {
          debugPrint('PC Always Connect key: $e');
          return null;
        }
      }();

  @override
  State<PcConnectButton> createState() => _PcConnectButtonState();
}

class _PcConnectButtonState extends State<PcConnectButton>
    with SingleTickerProviderStateMixin, WindowListener {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  ui.Image? _key;

  /// Build 38: a slow idle pulse (the halo and the label's brightness ease
  /// in and out), so the key reads as a live button. Paused while hovered
  /// or pressed; stopped only while the window is minimised (not when
  /// another window, a screenshot tool for one, has the focus).
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));
  late final Animation<double> _pulseCurve =
      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut);
  bool _windowActive = true;

  @override
  void initState() {
    super.initState();
    PcConnectButton.loadImage().then((i) {
      if (mounted && i != null) setState(() => _key = i);
    });
    windowManager.addListener(this);
    _syncPulse();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _pulse.dispose();
    super.dispose();
  }

  /// Runs the pulse only at rest, in the active window.
  void _syncPulse() {
    final run = _enabled && _windowActive && !_hover && !_down;
    if (run && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!run && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  void _setWindowActive(bool a) {
    _windowActive = a;
    _syncPulse();
  }

  @override
  void onWindowMinimize() => _setWindowActive(false);
  @override
  void onWindowRestore() => _setWindowActive(true);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _syncPulse();
  }

  bool get _enabled => widget.onPressed != null;

  void _setHover(bool h) => setState(() => _hover = h);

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

  /// How far the key goes down when pressed.
  static const _travel = 3.0;

  /// Room for the halo around the key (left, right and below).
  static const _halo = 10.0;

  /// Room for the idle pulse's wider glow.
  static const _idleGlow = 18.0;

  @override
  Widget build(BuildContext context) {
    // Build 38: a little wider than the code field, at the picture's shape.
    final faceH = widget.compact
        ? 48.0
        : kPcConnectKeyWidth *
            PcConnectButton.pictureSize.height /
            PcConnectButton.pictureSize.width;
    const pic = PcConnectButton.pictureSize;
    final k = faceH / pic.height;
    final faceW = pic.width * k;
    final on = _enabled;
    final glow = PcSkin.current.accent2 ?? PcColors.accent;
    final img = _key;

    // The key's silhouette in one colour (shadow, glow).
    Widget silhouette(Color colour) => img == null
        ? DecoratedBox(
            decoration: BoxDecoration(
                color: colour, borderRadius: BorderRadius.circular(faceH * .3)))
        : RawImage(
            image: img,
            width: faceW,
            height: faceH,
            fit: BoxFit.fill,
            color: colour,
            colorBlendMode: BlendMode.srcIn,
            filterQuality: FilterQuality.medium);

    final label = Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: on && (_hover || _focus) ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 150),
          builder: (context, lit, _) => AnimatedBuilder(
            animation: _pulseCurve,
            builder: (context, _) => CustomPaint(
              painter: _PcConnectLabelPainter(
                k: k,
                font: widget.labelFont,
                lit: lit,
                pulse: _pulseCurve.value,
                accent: PcColors.accent,
                enabled: on,
              ),
            ),
          ),
        ),
      ),
    );

    final key = SizedBox(
      width: faceW,
      height: faceH + _travel,
      child: Stack(clipBehavior: Clip.none, children: [
        // A narrow halo in the skin's colour hugging the key's outline,
        // fading out within a few pixels; stronger on hover. Cut off at the
        // key's top edge, so it never reaches the code box above. The blur
        // fades to nothing past the edges ("decal"): no box, no smear.
        Positioned(
          left: -_halo,
          right: -_halo,
          top: _down ? _travel : 0,
          height: faceH + _halo,
          child: IgnorePointer(
            child: ClipRect(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(_halo, 0, _halo, _halo),
                child: AnimatedBuilder(
                  animation: _pulseCurve,
                  builder: (context, _) => ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                        sigmaX: 2.5, sigmaY: 2.5, tileMode: TileMode.decal),
                    // At rest the idle pulse: 10% to 50%.
                    child: silhouette(glow.withOpacity(on
                        ? (_hover
                            ? .85
                            : (_down ? .35 : .10 + .40 * _pulseCurve.value))
                        : .15)),
                  ),
                ),
              ),
            ),
          ),
        ),
        // The idle pulse's wider glow in the skin's colour, shaped to the
        // key, fading out over about 12 px (left, right and below only, so
        // never towards the code box); at rest only.
        if (on && !_hover && !_down)
          Positioned(
            left: -_idleGlow,
            right: -_idleGlow,
            top: 0,
            height: faceH + _idleGlow,
            child: IgnorePointer(
              child: ClipRect(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      _idleGlow, 0, _idleGlow, _idleGlow),
                  child: AnimatedBuilder(
                    animation: _pulseCurve,
                    builder: (context, _) => ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                          sigmaX: 6, sigmaY: 6, tileMode: TileMode.decal),
                      child: silhouette(glow.withOpacity(
                          .10 + .40 * _pulseCurve.value)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 70),
          curve: Curves.easeOut,
          left: 0,
          top: _down ? _travel : 0,
          width: faceW,
          height: faceH,
          child: Opacity(
            opacity: on ? 1 : .6,
            child: Stack(children: [
              Positioned.fill(
                child: img == null
                    ? silhouette(const Color(0xFF111114))
                    : CustomPaint(
                        painter: _PcKeyGlossPainter(img, hover: on && _hover)),
              ),
              // The label, crisp, over the finish.
              label,
            ]),
          ),
        ),
        // Keyboard focus: a ring just outside the key.
        if (_focus)
          Positioned(
            left: -5,
            right: -5,
            top: -5 + (_down ? _travel : 0),
            height: faceH + 10,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(faceH / 2 + 5),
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
          mouseCursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onShowHoverHighlight: _setHover,
          onShowFocusHighlight: (f) => setState(() => _focus = f),
          actions: {
            ActivateIntent:
                CallbackAction<ActivateIntent>(onInvoke: (_) => _activate()),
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

/// The Connect key's label, drawn as text at the screen's own resolution
/// (never a picture, never scaled up): "CONNECT" engraved in muted
/// silver-white, centred between the ring hole and the gold contacts with
/// equal gaps. Engraved: a dark copy a hair up-left and a faint light copy
/// a hair down-right under the letters; no blur on the letters. [lit] (0 to
/// 1, hover or focus) turns them the skin's accent with a tight glow.
class _PcConnectLabelPainter extends CustomPainter {
  _PcConnectLabelPainter(
      {required this.k,
      required this.font,
      required this.lit,
      this.pulse = 0,
      required this.accent,
      required this.enabled});

  /// The idle pulse, 0 to 1: the letters a little brighter.
  final double pulse;

  /// Picture pixels to logical pixels.
  final double k;
  final String font;
  final double lit;
  final Color accent;
  final bool enabled;

  /// Michroma spaces E-C and C-T about half as wide as N-N: extra space
  /// after each letter (in 1/150 of the font size) so every gap between
  /// letters looks the same (measured at 150 px: 18, 22, 28, 28, 14, 16).
  static const _evenGaps = <double>[8, 4, -2, -2, 12, 10, 0];

  /// The synthetic italic's lean (its tops move right by this share of the
  /// font size); the word is moved back by half of it to look centred.
  static const _lean = .19;

  TextSpan _span(double f, Color colour, {List<Shadow>? glow}) => TextSpan(
        children: [
          for (var i = 0; i < kPcConnectLabel.length; i++)
            TextSpan(
              text: kPcConnectLabel[i],
              style: TextStyle(
                fontFamily: font,
                fontSize: f,
                fontWeight: FontWeight.w400,
                fontStyle: FontStyle.italic,
                height: 1,
                letterSpacing:
                    i < _evenGaps.length && i < kPcConnectLabel.length - 1
                        ? _evenGaps[i] * f / 150
                        : 0,
                color: colour,
                shadows: glow,
              ),
            ),
        ],
      );

  @override
  void paint(Canvas canvas, Size size) {
    const band = PcConnectButton.labelBand;
    final target = band.width * PcConnectButton.labelShare * k;
    // The font size that makes the word exactly [target] wide.
    final probe = TextPainter(
        text: _span(100, Colors.white), textDirection: TextDirection.ltr)
      ..layout();
    final f = 100 * target / probe.width;
    final silver = const Color(0xFFC9CDD4);
    final lift = Color.lerp(accent, Colors.white, .18)!;
    final face = Color.lerp(
            Color.lerp(silver, Colors.white, .6 * pulse)!, lift, lit)!.withOpacity(enabled ? 1 : .55);
    TextPainter tp(Color c, {List<Shadow>? glow}) => TextPainter(
        text: _span(f, c, glow: glow), textDirection: TextDirection.ltr)
      ..layout();
    final main = tp(face,
        glow: lit > 0
            ? [
                Shadow(
                    color: accent.withOpacity(.75 * lit), blurRadius: f * .22),
                Shadow(
                    color: accent.withOpacity(.45 * lit), blurRadius: f * .08),
              ]
            : null);
    final centre =
        Offset(band.center.dx * k - f * _lean / 2, band.center.dy * k);
    final at = centre - Offset(main.width / 2, main.height / 2);
    // Engraved edges, then the letters.
    final d = math.max(.5, f * .045);
    tp(Colors.white.withOpacity((enabled ? .28 : .12) * (1 - .5 * lit)))
        .paint(canvas, at + Offset(d, d));
    tp(Colors.black.withOpacity(enabled ? .85 : .5))
        .paint(canvas, at - Offset(d, d));
    main.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_PcConnectLabelPainter old) =>
      old.k != k ||
      old.font != font ||
      old.lit != lit ||
      old.pulse != pulse ||
      old.accent != accent ||
      old.enabled != enabled;
}

/// The Connect key with its glossy, fresh-paint finish (see
/// [PcConnectButton]). The finish stays on the key (drawn "on top" of it
/// only) and off the plug, so the gold contacts keep their colour.
class _PcKeyGlossPainter extends CustomPainter {
  _PcKeyGlossPainter(this.image, {required this.hover});
  final ui.Image image;
  final bool hover;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    const pic = PcConnectButton.pictureSize;
    final src = Offset.zero & pic;
    final k = size.height / pic.height;
    final body = Rect.fromLTWH(0, 0, PcConnectButton.plugLeft * k, size.height);
    const q = FilterQuality.medium;

    canvas.saveLayer(area, Paint());
    canvas.drawImageRect(image, src, area, Paint()..filterQuality = q);

    canvas.save();
    canvas.clipRect(body);
    // The reflection: lighter at the top, deep black at the bottom.
    canvas.drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..shader = ui.Gradient.linear(
            Offset(0, size.height * .08),
            Offset(0, size.height * .95),
            [
              Colors.white.withOpacity(.27),
              Colors.white.withOpacity(.08),
              Colors.transparent,
              Colors.black.withOpacity(.55),
            ],
            [0, .32, .5, 1],
          ));
    // The glossy highlight sweeping along the top of the body.
    final sweep = Rect.fromLTRB(size.width * .03, size.height * .14,
        body.right - size.width * .02, size.height * .44);
    canvas.drawRRect(
        RRect.fromRectAndRadius(sweep, Radius.circular(sweep.height / 2)),
        Paint()
          ..blendMode = BlendMode.srcATop
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * .07)
          ..shader = ui.Gradient.linear(
            sweep.topLeft,
            sweep.topRight,
            [
              Colors.white.withOpacity(0),
              Colors.white.withOpacity(hover ? .38 : .29),
              Colors.white.withOpacity(hover ? .28 : .20),
              Colors.white.withOpacity(0),
            ],
            [0, .25, .7, 1],
          ));
    canvas.restore();

    // The bright, thin edge along the upper outline: the key's shape minus
    // itself moved down a little leaves its top edges.
    final edge = math.max(1.0, size.height * .03);
    // Kept soft, so the outline does not look cut out.
    canvas.saveLayer(
        area, Paint()..color = Colors.white.withOpacity(hover ? .55 : .42));
    canvas.drawImageRect(
        image,
        src,
        area,
        Paint()
          ..filterQuality = q
          ..colorFilter =
              const ColorFilter.mode(Colors.white, BlendMode.srcIn));
    canvas.drawImageRect(
        image,
        src,
        area.shift(Offset(0, edge)),
        Paint()
          ..filterQuality = q
          ..blendMode = BlendMode.dstOut);
    // Only the upper half's edges.
    canvas.drawRect(Rect.fromLTRB(0, size.height * .5, size.width, size.height),
        Paint()..blendMode = BlendMode.clear);
    canvas.restore();
    // Last, over the finish too: a slight feather on the outline (about 1.5 px): the key's own shape,
    // blurred, as a mask; no hard cut-out edge and no light fringe.
    canvas.drawImageRect(
        image,
        src,
        area,
        Paint()
          ..filterQuality = q
          ..blendMode = BlendMode.dstIn
          ..imageFilter = ui.ImageFilter.blur(sigmaX: .8, sigmaY: .8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PcKeyGlossPainter old) =>
      old.image != image || old.hover != hover;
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
          color: _hover || widget.active
              ? PcColors.accent
              : widget.color ?? PcColors.grey),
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
      this.small = false,
      this.tooltip})
      : super(key: key);

  /// Defaults to the translated "Settings".
  final String? tooltip;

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
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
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
            child:
                _PcMenuRow(icon: Icons.history, label: 'Recent & saved PCs')),
        if (widget.onHelp != null)
          const PopupMenuItem(
              value: 'help',
              height: 40,
              child:
                  _PcMenuRow(icon: Icons.help_outline_rounded, label: 'Help')),
        if (widget.onShare != null) ...[
          const PopupMenuDivider(height: 9),
          PopupMenuItem(
            enabled: false,
            height: 22,
            child: Text('Need help?',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 12,
                    color: PcColors.muted)),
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
        message: widget.tooltip ?? translate('Settings'),
        child: GestureDetector(
          // The whole square takes the click, not only the drawn gear.
          behavior: HitTestBehavior.opaque,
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
              // Build 43: the code font (plain narrow zero, never read as 8).
              child: SelectableText(value,
                  style: TextStyle(
                      fontFamily: kPcCodeFont,
                      fontFamilyFallback: kPcCodeFallback,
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
            animation:
                Listenable.merge([model, model.serverId, model.serverPasswd]),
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
                        _action(
                            Icons.refresh_rounded,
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
                            fontFamily: kPcUiFont, fontWeight: FontWeight.w600),
                      ).copyWith(
                        foregroundColor: WidgetStateProperty.resolveWith((s) =>
                            s.contains(WidgetState.hovered)
                                ? PcColors.accent
                                : PcColors.strong),
                        side: WidgetStateProperty.resolveWith((s) => BorderSide(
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

/// Build 39: the "Connecting…" grace counts from when the service last came
/// up (from the app's start until it first goes down). Restarted by any
/// Start: the status corner's button and Settings' Stop/Start (both change
/// the stop-service flag and the service status, which call this).
DateTime _pcUpSince = DateTime.now();
bool _pcWasDown = false;

/// Notes whether the service is down now (stopped or not answering).
void pcNoteServiceDown(bool down) {
  if (down) {
    _pcWasDown = true;
  } else if (_pcWasDown) {
    _pcWasDown = false;
    _pcUpSince = DateTime.now();
  }
}

/// Seconds since the service last came up (for the grace period).
int pcSecsSinceServiceUp() => DateTime.now().difference(_pcUpSince).inSeconds;

/// Seconds the service must be down before "Service not running" shows.
const kPcServiceDownSecs = 3;

/// The status line when the service is stopped.
const kPcServiceNotRunning = 'Service not running';

/// A calmer amber for "Service not running" (build 38; was red).
const kPcCalmAmber = Color(0xFFF0B44C);

/// The small "Start" button next to "Service not running": starts the
/// service (as the old "Start service" link did).
class PcStartServiceButton extends StatefulWidget {
  const PcStartServiceButton({Key? key, this.small = false}) : super(key: key);
  final bool small;

  @override
  State<PcStartServiceButton> createState() => _PcStartServiceButtonState();
}

class _PcStartServiceButtonState extends State<PcStartServiceButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = PcColors.accent;
    return Tooltip(
      message: 'Start the PC Always service',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => start_service(true),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.symmetric(
                horizontal: widget.small ? 9 : 11, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withOpacity(_hover ? .22 : .12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent.withOpacity(_hover ? .9 : .6)),
            ),
            child: Text('Start',
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: widget.small ? 12 : 13,
                    fontWeight: FontWeight.w600,
                    color: accent)),
          ),
        ),
      ),
    );
  }
}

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

  /// Build 38: "Service not running" shows only once the service has been
  /// down for [kPcServiceDownSecs]; until then the last state stays (at
  /// start-up, "Connecting…"), so nothing flashes.
  DateTime? _downSince;
  Timer? _downTimer;
  (bool, String) _shown = (false, 'Connecting…');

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
    _downTimer?.cancel();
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
      pcNoteServiceDown(stopped || svc == SvcStatus.notReady);
      var (green, reason) = pcHomeStatus(
        stick: pcIsPortable(),
        installed: bind.mainIsInstalled(),
        stopped: stopped,
        status: svc == SvcStatus.ready
            ? 1
            : svc == SvcStatus.connecting
                ? 0
                : -1,
        secsSinceStart: pcSecsSinceServiceUp(),
      );
      if (!widget.longest) {
        if (reason == kPcServiceNotRunning) {
          final since = _downSince ??= DateTime.now();
          final wait = const Duration(seconds: kPcServiceDownSecs) -
              DateTime.now().difference(since);
          if (wait > Duration.zero) {
            (green, reason) = _shown;
            _downTimer ??= Timer(wait + const Duration(milliseconds: 50), () {
              _downTimer = null;
              if (mounted) setState(() {});
            });
          }
        } else {
          _downSince = null;
          _downTimer?.cancel();
          _downTimer = null;
        }
        _shown = (green, reason);
      }
      var unencrypted = pcLinkState() == PcLinkState.notEncrypted;
      // Build 38: a Start button while "Service not running" shows (it was
      // a link, shown only after a manual stop); gone once it runs.
      var showStart = reason == kPcServiceNotRunning &&
          pcIsPortable() == false &&
          bind.mainIsInstalled();
      if (widget.longest) {
        green = false;
        reason = kPcServiceNotRunning;
        unencrypted = true;
        showStart = true;
      }
      const red = kPcDangerRed;
      // A stopped service is shown in a calmer amber (build 38).
      final calm = reason == kPcServiceNotRunning ? kPcCalmAmber : red;
      final dot = green ? PcColors.green : calm;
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
                boxShadow: [
                  BoxShadow(color: dot.withOpacity(.7), blurRadius: 8)
                ],
              ),
            ),
            if (reason.isNotEmpty) ...[
              const SizedBox(width: 7),
              Text(reason, style: textStyle.copyWith(color: calm)),
            ],
            if (showStart) ...[
              const SizedBox(width: 10),
              PcStartServiceButton(small: small),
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
                    padding:
                        EdgeInsets.symmetric(horizontal: oneLine ? 10 : 14),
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

/// The home background (build 38): one picture, the purple hexagons with the
/// PC Always key in its top-left corner (assets/pc_hex_bg.jpg), tinted at
/// run time to the skin's accent; there is no picture per skin. A skin
/// change in the gear menu rebuilds every widget, so it re-tints at once.
///
/// - The hexagons show only as a soft patch around the key: their opacity
///   falls along a long ease-out curve to zero, in every direction, so the
///   rest of the page is the plain skin background (no edge; Flutter dithers
///   gradients, so no banding).
/// - The key (with its sparkles) stays at full brightness; its orange
///   contacts and white label keep their own colours. Both are cut out of
///   the same picture in memory when it first loads.
/// - Anchored top-left and scaled to cover the area it fills (the home page
///   below the title bar).
class PcHexBackground extends StatefulWidget {
  const PcHexBackground({Key? key}) : super(key: key);

  static const asset = 'assets/pc_hex_bg.jpg';

  /// Picture size in pixels.
  static const pictureSize = Size(3840, 2160);

  /// The key with its sparkles, in picture pixels.
  static const keyBox = Rect.fromLTRB(60, 120, 820, 1215);

  /// The cover scale for an [area].
  static double scaleFor(Size area) => math.max(
      area.width / pictureSize.width, area.height / pictureSize.height);

  /// The key is drawn smaller than in the picture (build 38: 85%), scaled
  /// from the full-size picture towards the top-left corner, and lifted a
  /// little towards the title bar (never closer than 4 px).
  static const keyScale = .85, keyLift = 12.0;

  /// A rectangle given in picture pixels, as drawn for the key in [area].
  static Rect keyRect(Rect r, Size area) {
    final k = scaleFor(area) * keyScale;
    final lift = math.min(keyLift, math.max(0.0, keyBox.top * k - 4));
    return Rect.fromLTWH(r.left * k, r.top * k - lift, r.width * k, r.height * k);
  }

  /// A point given in picture pixels, as drawn for the key in [area].
  static Offset keyPoint(Offset p, Size area) =>
      keyRect(Rect.fromLTWH(p.dx, p.dy, 0, 0), area).topLeft;

  /// The key's box in an [area] (top-left anchored).
  static Rect keyBoxIn(Size area) => keyRect(keyBox, area);

  /// Brightness gain for the key: its brightest parts reach the full accent.
  static const keyGain = 1.7;

  /// The hexagon lines: a faint texture, about a third as bright as the key
  /// (half until the build 38 review, then about 28% less).
  static const linesGain = keyGain * .36;

  /// Each colour channel becomes the accent times the pixel's brightness, so
  /// black stays black and every line takes the skin colour.
  static ColorFilter tint(Color accent, double gain) {
    final k = gain / 3;
    final r = accent.red / 255 * k,
        g = accent.green / 255 * k,
        b = accent.blue / 255 * k;
    return ColorFilter.matrix(<double>[
      r, r, r, 0, 0, //
      g, g, g, 0, 0, //
      b, b, b, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }

  /// The patch is gone by this share of the area's width (about a third)
  /// and always before the code box (360 wide, centred): the code box,
  /// Connect and the tiles sit on the plain background.
  static const patchEnd = 1 / 3;
  static const _codeBoxWidth = kPcHomeColumnWidth, _codeBoxClear = 40.0;

  /// The contacts' centre in the picture, a little below them.
  static const _contacts = Offset(700, 1150);

  /// The patch's second lobe, round, below the contacts: a circle (as its
  /// bounding square) whose fade ends before [patchEndX] and above the
  /// bottom edge's status line and "Your code"; null when there is no room.
  static Rect? contactsLobe(Size area) {
    final c = keyPoint(_contacts, area);
    final k = keyBoxIn(area);
    final r = math.min(k.height * .5,
        math.min(patchEndX(area) - c.dx, area.height - 48 - c.dy));
    if (r < 12) return null;
    return Rect.fromCircle(center: c, radius: r);
  }

  /// Where, across the area, the patch has faded out completely.
  static double patchEndX(Size area) => math.min(
      area.width * patchEnd, (area.width - _codeBoxWidth) / 2 - _codeBoxClear);

  /// The patch's opacity at [t] (0 at the key's centre, 1 at its reach):
  /// full near the key, then a long ease-out to zero.
  static double patchOpacity(double t) {
    // A long ease-out: falls from the key outwards and flattens to zero at
    // the reach (no slope left there, so no visible edge or ring).
    final v = 1 - t.clamp(0.0, 1.0);
    return math.pow(v, 2.6).toDouble();
  }

  static Future<_PcHexArt?>? _art;

  /// Build 39: done preparing the background (the welcome splash waits for
  /// it, so its animation never runs while the screen is busy).
  static Future<void> ready() => (_art ??= _PcHexArt.load());

  /// Where the favourites column, "Your code" (with its copy and
  /// Share this controls) and the status line are, in this background's own
  /// coordinates; set by the home page after each layout. The hexagons are
  /// dimmed behind them, so they stay crisp.
  static final rightClear = ValueNotifier<List<Rect>>(const []);

  /// The right band's brightness, as a share of the left patch's.
  static const rightShare = .55;

  /// The right band's reach from the right edge: a share of the width, and
  /// always ending this far right of the centre block.
  static const rightReach = .3, _blockClear = 48.0;
  static double rightBandReach(Size area) => math.max(
      0,
      math.min(area.width * rightReach,
          (area.width - kPcHomeColumnWidth) / 2 - _blockClear));

  @override
  State<PcHexBackground> createState() => _PcHexBackgroundState();
}

/// The picture and the two cut-outs made from it.
class _PcHexArt {
  _PcHexArt(this.picture, this.keyLayer, this.ownColours);
  final ui.Image picture;

  /// The key and its sparkles, feathered (tinted at full brightness).
  final ui.Image keyLayer;

  /// The orange contacts and the white label (drawn untinted).
  final ui.Image ownColours;

  /// Where both cut-outs sit in the picture.
  static const cut = Rect.fromLTWH(60, 100, 840, 1200);

  /// The key's outline in the picture (head, shaft and plug).
  static const outline = <Offset>[
    // The head (ring end), traced from the picture.
    Offset(108, 175), Offset(128, 150), Offset(160, 136), Offset(330, 127),
    Offset(352, 136), Offset(368, 160), Offset(480, 385), Offset(482, 405),
    Offset(466, 440), Offset(478, 462),
    // The shaft and the plug, along their own edges.
    Offset(695, 905), Offset(706, 922), Offset(716, 936), Offset(799, 1101),
    Offset(797, 1113), Offset(603, 1202), Offset(590, 1196), Offset(511, 1003),
    Offset(518, 988), Offset(298, 560), Offset(262, 522), Offset(220, 505),
    Offset(170, 440), Offset(100, 300), Offset(88, 235), Offset(95, 195),
  ];

  /// Moving the picture by this much (picture pixels; twelve hexagon
  /// columns, measured at 81 px each) lands every hexagon line on another
  /// one, and takes the key well out of the way.
  static const latticeShift = Offset(972, 0);

  static Future<_PcHexArt?> load() async {
    try {
      final data = await rootBundle.load(PcHexBackground.asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final picture = (await codec.getNextFrame()).image;
      final px =
          (await picture.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final pw = picture.width;
      final w = cut.width.toInt(), h = cut.height.toInt();
      final x0 = cut.left.toInt(), y0 = cut.top.toInt();

      // The outline as a path (in the cut-out's own pixels).
      final path = Path()
        ..addPolygon(outline.map((o) => o - cut.topLeft).toList(), true);
      // The key's mask: the outline with a short feather. (A widened one
      // took in the hexagon lines meeting the key's edges, which then
      // showed as bright stubs, specks and a ragged second edge.)
      final rec2 = ui.PictureRecorder();
      final c2 = Canvas(rec2);
      final soft = Paint()
        ..color = Colors.white
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
      c2.drawPath(path, soft);
      // A hair wider (1.5 px), so the key's own rim highlight stays.
      c2.drawPath(
          path,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2));
      final tightImg = await rec2.endRecording().toImage(w, h);
      final tight =
          (await tightImg.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      // A zone about 9 px either side of the outline: where the cut-out
      // meets the hexagon lines.
      final rec3 = ui.PictureRecorder();
      Canvas(rec3).drawPath(
          path,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 18
            ..strokeJoin = StrokeJoin.round);
      final edgeImg = await rec3.endRecording().toImage(w, h);
      final edge =
          (await edgeImg.toByteData(format: ui.ImageByteFormat.rawRgba))!;

      // Build 39: off the screen thread.
      final layers = await compute(_pcCutOut, <Object>[
        Uint8List.sublistView(px),
        pw,
        w,
        h,
        x0,
        y0,
        Uint8List.sublistView(tight),
        Uint8List.sublistView(edge),
      ]);
      final key = layers[0], own = layers[1];
      Future<ui.Image> image(Uint8List bytes) {
        final done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
            bytes, w, h, ui.PixelFormat.rgba8888, done.complete);
        return done.future;
      }

      return _PcHexArt(picture, await image(key), await image(own));
    } catch (e) {
      debugPrint('PC Always background: $e');
      return null;
    }
  }
}

class _PcHexBackgroundState extends State<PcHexBackground> {
  _PcHexArt? _art;

  @override
  void initState() {
    super.initState();
    (PcHexBackground._art ??= _PcHexArt.load()).then((a) {
      if (mounted && a != null) setState(() => _art = a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = PcSkin.current;
    return ValueListenableBuilder<List<Rect>>(
      valueListenable: PcHexBackground.rightClear,
      builder: (context, clear, _) => CustomPaint(
        painter: _PcHexPainter(_art, skin.accent, skin.bg, clear),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _PcHexPainter extends CustomPainter {
  _PcHexPainter(this.art, this.accent, this.bg, this.clear);
  final _PcHexArt? art;
  final Color accent, bg;
  final List<Rect> clear;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = bg);
    final a = art;
    if (a == null) return;
    canvas.save();
    canvas.clipRect(area);
    final s = PcHexBackground.scaleFor(size);
    Rect scaled(Rect r) =>
        Rect.fromLTWH(r.left * s, r.top * s, r.width * s, r.height * s);
    final whole = Offset.zero & PcHexBackground.pictureSize;
    // The hexagons, half bright, faded out around the key.
    final k = PcHexBackground.keyBoxIn(size);
    // An oval around the key: across, from its centre to the end of the
    // patch; down, past the key's tip (the USB contacts), fading out a bit
    // below it. It stays in the left third, clear of "Your code".
    final mid = k.center + Offset(0, k.height * .12);
    final rx = math.max(PcHexBackground.patchEndX(size) - mid.dx, 1.0);
    final ry = math.max(rx, k.height * .85);
    const steps = 64;
    final fade = [
      for (var i = 0; i <= steps; i++)
        Colors.white.withOpacity(
            PcHexBackground.patchOpacity(i / steps).clamp(0.0, 1.0)),
    ];
    final stops = [for (var i = 0; i <= steps; i++) i / steps];
    // A soft oval in the mask: full at [c], easing out to exactly zero at
    // its edge (no slope left there, so no visible edge). "Lighten" joins
    // the ovals of one patch.
    void oval(Offset c, double rx, double ry) {
      if (rx < 1 || ry < 1) return;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(1, ry / rx);
      canvas.drawRect(
          Rect.fromCircle(
              center: Offset.zero, radius: rx * 4 + size.longestSide * rx / ry),
          Paint()
            ..blendMode = BlendMode.lighten
            ..shader = ui.Gradient.radial(Offset.zero, rx, fade, stops));
      canvas.restore();
    }

    // One patch: the hexagon lines at [gain], only where [mask] paints.
    // Only the lines' light is added to the plain background ("screen"):
    // the picture's black cells add nothing, so there is no darker patch
    // with an edge; each line fades to nothing on its own.
    final keyAt = PcHexBackground.keyRect(_PcHexArt.cut, size);
    void patch(double gain, void Function() mask, {bool aroundKey = false}) {
      canvas.saveLayer(area, Paint()..blendMode = BlendMode.screen);
      final lines = Paint()
        ..colorFilter = PcHexBackground.tint(accent, gain)
        ..filterQuality = FilterQuality.medium;
      canvas.drawImageRect(a.picture, whole, scaled(whole), lines);
      if (aroundKey) {
        // The key is drawn smaller than in the picture, so the picture's own
        // key is covered by hexagons: a copy of the picture moved by whole
        // hexagons (every line lands on a line), over a soft area around
        // the picture's key and its ribbons.
        canvas.saveLayer(area, Paint());
        canvas.drawImageRect(a.picture, whole,
            scaled(whole).shift(-_PcHexArt.latticeShift * s), lines);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                scaled(_PcHexArt.cut.inflate(40)), Radius.circular(80 * s)),
            Paint()
              ..color = Colors.white
              ..blendMode = BlendMode.dstIn
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 25 * s));
        canvas.restore();
        // No lines under the key itself (it is drawn over them, lightening
        // only, so they would show through its dark body).
        canvas.drawImageRect(
            a.keyLayer,
            Offset.zero & _PcHexArt.cut.size,
            keyAt,
            Paint()
              ..blendMode = BlendMode.dstOut
              ..filterQuality = FilterQuality.high);
      }
      canvas.saveLayer(area, Paint()..blendMode = BlendMode.dstIn);
      mask();
      canvas.restore();
      canvas.restore();
    }

    patch(PcHexBackground.linesGain, () {
      // The oval around the key.
      oval(mid, rx, ry);
      // Above the key's ring end, up to the top of the page (just under the
      // title bar): reaches zero exactly there, so no cut-off.
      final top = Offset(k.left + k.width * .3, k.top + k.height * .16);
      oval(
          top,
          math.min(k.width * .8, PcHexBackground.patchEndX(size) - top.dx),
          top.dy);
      // Just below the contacts, so the patch also reaches down and right.
      final lobe = PcHexBackground.contactsLobe(size);
      if (lobe != null) oval(lobe.center, lobe.width / 2, lobe.width / 2);
      // Down the left side below the key, dissolving well before the
      // bottom edge (it reaches zero 16 px above it).
      final low = Offset(k.left + k.width * .4,
          k.bottom + (size.height - k.bottom) * .25);
      final lowRy = size.height - 16 - low.dy;
      if (lowRy > 20) {
        oval(
            low,
            math.min(k.width * .7, PcHexBackground.patchEndX(size) - low.dx),
            lowRy);
      }
      // Dimmed behind the status line ("Service not running" / "Ready").
      for (final r in clear) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(r.inflate(10), const Radius.circular(14)),
            Paint()
              ..color = Colors.white.withOpacity(.85)
              ..blendMode = BlendMode.dstOut
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
      }
    }, aroundKey: true);

    // The right band: the hexagons down the whole right side, fainter,
    // strongest at the right edge and easing out towards the centre, to
    // nothing before the centre block. A short fade at the top (under the
    // title bar). Dimmed behind the favourites and "Your code".
    final reach = PcHexBackground.rightBandReach(size);
    if (reach > 24) {
      patch(PcHexBackground.linesGain * PcHexBackground.rightShare, () {
        canvas.drawRect(
            area,
            Paint()
              ..shader = ui.Gradient.linear(Offset(size.width, 0),
                  Offset(size.width - reach, 0), fade, stops));
        canvas.drawRect(
            Rect.fromLTWH(0, 0, size.width, 40),
            Paint()
              ..blendMode = BlendMode.dstIn
              ..shader = ui.Gradient.linear(const Offset(0, 0),
                  const Offset(0, 40), [Colors.transparent, Colors.white]));
        for (final r in clear) {
          canvas.drawRRect(
              RRect.fromRectAndRadius(r.inflate(10), const Radius.circular(14)),
              Paint()
                ..color = Colors.white.withOpacity(.85)
                ..blendMode = BlendMode.dstOut
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
        }
      });
    }

    // The key at full brightness, then its own colours, scaled straight
    // from the full-size picture (high quality). "Lighten": the cut-out
    // only brightens, so its feathered edge never leaves dark specks.
    final cut = Offset.zero & _PcHexArt.cut.size;
    canvas.drawImageRect(
        a.keyLayer,
        cut,
        keyAt,
        Paint()
          ..blendMode = BlendMode.lighten
          ..colorFilter = PcHexBackground.tint(accent, PcHexBackground.keyGain)
          ..filterQuality = FilterQuality.high);
    canvas.drawImageRect(a.ownColours, cut, keyAt,
        Paint()..filterQuality = FilterQuality.high);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PcHexPainter old) =>
      old.art != art ||
      old.accent != accent ||
      old.bg != bg ||
      !listEquals(old.clear, clear);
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
            constraints:
                BoxConstraints(minWidth: c.maxWidth, minHeight: c.maxHeight),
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

/// The stick's footer (build 39: "This stick connects out only." removed);
/// "install PC Always" is a link that starts the installer.
const kPcPortableNoteLead = 'To reach this PC remotely, ';
const kPcPortableNoteLink = 'install PC Always';
const kPcPortableNote = '$kPcPortableNoteLead$kPcPortableNoteLink.';

/// Hover line on the link icon at the left end of the code box.
const kPcLinkIconTip =
    'Click to type the code of the PC you want to connect to.';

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
              size: 21 * kPcFieldScale,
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

  /// The whole row, for the hover line's place (right edges aligned, so it
  /// stays inside the window in the bottom-right corner).
  static final _rowLink = LayerLink();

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
            child: const PcInstallNote(),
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
                // Hover: what the code is for, just above the row (it sits
                // in the bottom-right corner; never over the code or the
                // copy icon).
                PcSideTooltip(
                  message: kPcOwnCodeHint,
                  anchorLink: _rowLink,
                  targetAnchor: Alignment.topRight,
                  followerAnchor: Alignment.bottomRight,
                  offset: const Offset(0, -8),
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
                        fontFamilyFallback: kPcCodeFallback,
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
    return CompositedTransformTarget(link: _rowLink, child: row);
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

/// Above the code field inside the centred code column: nothing since build
/// 38 ("Your code" moved to the bottom-right corner).
const double kPcColumnTopSpacer = 0;

/// "Your code" in the bottom-right corner, level with the status line.
const double kPcOwnCodeRight = 16, kPcOwnCodeBottom = 10;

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

/// The home's centre block (the code field with its line and link icon, and
/// the Connect row): 40% larger since build 38 (was 360 wide).
// Then 15% smaller twice, to sit closer to the key's width.
const double kPcFieldScale = 1.4 * .85 * .85;
const double kPcHomeColumnWidth = 360 * kPcFieldScale;

/// The Connect key's width (build 38): 1.10 times the code field at first,
/// then 15%, 25% and 15% smaller in turn; the height always follows the
/// picture, so the scale is uniform.
/// Then a further 10% smaller; its own size from here (the field was made
/// 15% smaller at the same time, which does not shrink the key).
const double kPcConnectKeyWidth = 360 * 1.4 * (1.10 * .85 * .75 * .85) * .9;

/// The centre block's height at full size (about: the field, the gap and
/// the key with its press travel).
const double kPcHomeBlockHeight =
    80 * kPcFieldScale / 1.4 + 8 + kPcConnectKeyWidth * 454 / 1399 + 3;

/// In small windows the centre block (field and Connect key together) is
/// scaled down evenly, to no less than this; full size when there's room.
const double kPcBlockMinScale = .57;

/// Room kept below the centre block for the bottom corners (status line,
/// "Your code").
const double kPcBlockBelow = 60;

/// The centre block's scale in a home body of [size]: as large as fits
/// between the favourites column (on both sides, so it stays centred) and
/// above the bottom corners, from [kPcBlockMinScale] up to 1.
double pcHomeBlockScale(Size size) {
  final side = kPcFavoritesWidth + kPcFavoritesRight + kPcMinGap;
  final sw = (size.width - 2 * side) / kPcHomeBlockWidth;
  final sh = (size.height * (.5 - kPcColumnDrop) + kPcColumnLift - kPcBlockBelow) *
      2 /
      kPcHomeBlockHeight;
  return math.min(1.0, math.min(sw, sh)).clamp(kPcBlockMinScale, 1.0);
}

/// The centre block: the code field, or the key with room for the "?"
/// (34 px and a 10 px gap) on both sides (so the key stays centred),
/// whichever is wider.
const double kPcHomeBlockWidth =
    kPcConnectKeyWidth + 2 * (34 + 10) > kPcHomeColumnWidth
        ? kPcConnectKeyWidth + 2 * (34 + 10)
        : kPcHomeColumnWidth;

/// How far below the middle the centre block's centre sits, as a share of
/// the window's height (build 38), then lifted by [kPcColumnLift] px.
const double kPcColumnDrop = .10;
const double kPcColumnLift = 14;

/// The heading over the favourite tiles (home screen and gear menu).
const kPcFavoritesHeading = 'MY ONE-CLICK FAVORITES';

/// The heading's size and spacing (build 38: 20% larger, capitals).
const double kPcFavoritesHeadingSize = 12.6, kPcFavoritesHeadingSpacing = 1.1;

/// The heading's colour: the skin's accent, near full brightness; white
/// where the accent itself is too dark to read on the background.
Color pcFavoritesHeadingColour() {
  final a = PcColors.accent;
  return a.computeLuminance() < .18
      ? Colors.white
      : Color.lerp(a, Colors.white, .12)!;
}

/// Gap kept between any two elements at the minimum size.
const double kPcMinGap = 12;

/// Where the full layout puts things (shared with [pcHomeMinBody]).
const double kPcStatusLeft = 18, kPcStatusBottom = 16;
const double kPcFavoritesRight = 14, kPcFavoritesBottom = 12;
const double kPcFavoritesTop = kPcCaptionHeight + 10;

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
  Size ownCode = Size.zero,
}) {
  // The centre block may be scaled down to [kPcBlockMinScale].
  column = column * kPcBlockMinScale;
  final fav = favorites.width + kPcFavoritesRight + kPcMinGap;
  // Width: Favorites right of the centred column (and of the cards when there
  // are any); the status line (bottom-left) and "Your code" (bottom-right)
  // side by side.
  var w = column.width + 2 * fav;
  if (cards.height > 0) w = math.max(w, cards.width + 2 * fav);
  w = math.max(
      w,
      kPcStatusLeft +
          status.width +
          kPcMinGap +
          ownCode.width +
          kPcOwnCodeRight);
  // Height: the column, centred, clear of the title bar and the cards above
  // and of the bottom corners below.
  // A card sits at the top, level with Favorites; the code field (below the
  // column's top spacer) stays a gap below it.
  final above = math.max(
      kPcCaptionHeight + kPcMinGap,
      cards.height > 0
          ? kPcFavoritesTop + cards.height + kPcMinGap - kPcColumnTopSpacer
          : 0.0);
  final statusTop = kPcStatusBottom + status.height;
  final below =
      math.max(statusTop, kPcOwnCodeBottom + ownCode.height) + kPcMinGap;
  var h = column.height + 2 * math.max(above, below);
  // The block sits [kPcColumnDrop] of the height below the middle: room
  // below it for the corners.
  h = math.max(
      h, (column.height / 2 + below - kPcColumnLift) / (.5 - kPcColumnDrop));
  // Favorites from under the title bar down, above "Your code"; clear of the
  // status line when the two could meet side by side.
  final side = kPcStatusLeft + status.width + kPcMinGap >
      w - favorites.width - kPcFavoritesRight;
  h = math.max(
      h,
      kPcFavoritesTop +
          favorites.height +
          math.max(
              ownCode.height > 0
                  ? kPcMinGap + ownCode.height + kPcOwnCodeBottom
                  : kPcFavoritesBottom,
              side ? kPcMinGap + statusTop : 0));
  // The background's key: fully visible, left of the code column and above
  // the status line.
  bool keyClear(double w, double h) {
    final k = PcHexBackground.keyBoxIn(Size(w, h - kPcCaptionHeight));
    return k.right + kPcMinGap <= (w - column.width) / 2 &&
        k.bottom + kPcMinGap <= h - kPcCaptionHeight - statusTop;
  }

  for (var i = 0; i < 4000 && !keyClear(w, h); i++) {
    final k = PcHexBackground.keyBoxIn(Size(w, h - kPcCaptionHeight));
    if (k.right + kPcMinGap > (w - column.width) / 2) w += 1;
    if (k.bottom + kPcMinGap > h - kPcCaptionHeight - statusTop) h += 1;
  }
  // Never below the approved minimum window (908x384).
  return Size(math.max(w, kPcHomeMinFloor.width).ceilToDouble(),
      math.max(h, kPcHomeMinFloor.height).ceilToDouble());
}

/// The smallest home window ever allowed (the approved build 37 minimum).
const kPcHomeMinFloor = Size(908, 384);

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
/// header logo): "PC" about 38px tall, "ALWAYS" easy to read (build 38:
/// 20% larger, was .46).
const double kPcCaptionLogoScale = .55;

/// The strip's logo: distance from the window's left edge.
const double kPcCaptionLogoLeft = 12;

/// Home screen gear (40 px box, 24 px gear drawn in its centre): starts this
/// far from the window's left edge, so the drawn gear sits about 12 px right
/// of the visible end of the title bar's "PC Always" logo.
double pcGearLeft() =>
    kPcCaptionLogoLeft +
    PcAlwaysLogo.width(kPcCaptionLogoScale) -
    PcAlwaysLogo.trailingSpace(kPcCaptionLogoScale) +
    4;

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
              left: kPcCaptionLogoLeft,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                    child:
                        PcAlwaysLogo(scale: kPcCaptionLogoScale, bright: true)),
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
        message: unencrypted ? '$label  ·  Not encrypted' : label,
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
                  color: unencrypted ? kColorWarn : dot,
                  shape: BoxShape.circle),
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
        border: Border(right: BorderSide(color: PcColors.edge)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(.6),
              blurRadius: 30,
              offset: const Offset(6, 0))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // Starts below the title bar's logo and gear.
            padding: const EdgeInsets.fromLTRB(18, 4 + kPcCaptionHeight, 8, 8),
            child: Row(children: [
              Text('Menu',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: PcColors.strong)),
              const Spacer(),
              PcMenuCloseButton(onClose: widget.onClose),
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
                        padding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 6),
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
                      _item(
                          Icons.history, 'Recent & saved PCs', widget.onRecent),
                      if (widget.onPaired != null)
                        _item(Icons.usb_rounded, 'Paired devices',
                            widget.onPaired!),
                      if (widget.onChangePin != null)
                        _item(Icons.pin_outlined, 'Change PC PIN',
                            widget.onChangePin!),
                      if (widget.onSetupHome != null && _needsHome)
                        _item(
                            Icons.home_outlined,
                            'Set up this PC as your home PC',
                            widget.onSetupHome!),
                      if (widget.onRecover != null)
                        _item(Icons.key_rounded, 'Recover access',
                            widget.onRecover!),
                      _item(Icons.help_outline_rounded, 'Help', widget.onHelp),
                      if (widget.onAbout != null)
                        _item(Icons.info_outline_rounded, 'About',
                            widget.onAbout!),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 6),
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
                          padding:
                              EdgeInsets.symmetric(vertical: 6, horizontal: 6),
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
                        _item(
                            Icons.share_outlined,
                            'Share this PC with someone you trust',
                            widget.onShare!),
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
                  // Slides in from the left, under the gear.
                  left: -widget.width * (1 - t),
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

/// Gear menu X: icon size (was 18).
const double kPcMenuCloseIconSize = 22;

/// Gear menu X: click area, the whole square (was only the drawn icon).
const double kPcMenuCloseTapSize = 32;

/// The X beside "Menu" in the gear panel's header. Same place and look as
/// before; bigger icon, and the whole 32 px square takes the click.
class PcMenuCloseButton extends StatelessWidget {
  const PcMenuCloseButton({Key? key, required this.onClose, this.tooltip})
      : super(key: key);
  final VoidCallback onClose;

  /// Defaults to the translated "Close".
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip ?? translate('Close'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onClose,
          child: const SizedBox(
            width: kPcMenuCloseTapSize,
            height: kPcMenuCloseTapSize,
            child: Center(
                child: PcHoverIcon(
                    icon: Icons.close_rounded, size: kPcMenuCloseIconSize)),
          ),
        ),
      );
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
                            fontFamilyFallback: kPcCodeFallback,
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
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
    final color = widget.color ?? (_hover ? PcColors.accent : PcColors.text);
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
/// bar). Appears at once (build 38), goes when the pointer leaves.
/// [anchorLink]: place it by another widget (wrapped in a
/// CompositedTransformTarget with that link) instead of [child].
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
      this.opaque = true,
      this.anchorLink});
  final String message;
  final Widget child;
  final Alignment targetAnchor;
  final Alignment followerAnchor;
  final Offset offset;
  final double fontSize;
  final double maxWidth;
  final bool opaque;
  final LayerLink? anchorLink;

  @override
  State<PcSideTooltip> createState() => _PcSideTooltipState();
}

class _PcSideTooltipState extends State<PcSideTooltip> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  void _enter() {
    if (mounted && !_portal.isShowing) _portal.show();
  }

  void _exit() {
    if (_portal.isShowing) _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      // In a loose Stack, so the follower is the tooltip's own size.
      overlayChildBuilder: (context) => Stack(children: [
        CompositedTransformFollower(
          link: widget.anchorLink ?? _link,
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
      child: () {
        final hover = MouseRegion(
          opaque: widget.opaque,
          onEnter: (_) => _enter(),
          onExit: (_) => _exit(),
          child: widget.child,
        );
        return widget.anchorLink != null
            ? hover
            : CompositedTransformTarget(link: _link, child: hover);
      }(),
    );
  }
}

// ---------------------------------------------------------------------------
// Build 38: the line-art scene above the code box.

/// The line drawing of someone at a café table, linked by dotted arcs to an
/// office and a house (assets/pc_cafe_scene.png, the full-size original),
/// in the empty space above "Enter PC code". Its black becomes see-through
/// (brightness becomes opacity, so the lines' glow stays and no dark fringe
/// is left), and it is drawn in the skin's accent at [opacity], feathered
/// to nothing on every side. Uniform scale only; never behind or below the
/// code box, and clear of the favourites column.
class PcSceneBackdrop extends StatelessWidget {
  const PcSceneBackdrop({Key? key, required this.captionHeight})
      : super(key: key);

  /// The title bar's height in this widget's own pixels.
  final double captionHeight;

  /// The top of the code field in this widget's own pixels; set by the
  /// home page after each layout.
  static final fieldTop = ValueNotifier<double?>(null);

  static const asset = 'assets/pc_cafe_scene.png';
  static const pictureSize = Size(3168, 1344);

  /// The part of the picture with the drawing in it (the rest is black).
  static const art = Rect.fromLTRB(820, 110, 2400, 1170);

  /// Opacity of the brightest lines.
  static const opacity = .32;

  /// The drawing never gets shorter than this (when the gap above the box
  /// is smaller, it is cut by the soft fade instead of shrinking).
  static const minHeight = 150.0;

  /// The room the scene may use, and where the drawing goes, in an area of
  /// [size] with the title bar [caption] high and the box's top at [field].
  static (Rect, Rect) placeIn(Size size, double caption, double field) {
    final side = kPcFavoritesWidth + kPcFavoritesRight + 24;
    final room = Rect.fromLTRB(side, caption + 4, size.width - side, field - 6);
    if (room.width <= 0 || room.height <= 0) return (room, Rect.zero);
    // Larger than the gap (uniform scale): its top stays at the top of the
    // room, and the lower part (table and chair) and the outer arcs fade
    // out at the room's edges instead of it shrinking.
    var h = math.max(room.height * 1.12, minHeight);
    var w = h * art.width / art.height;
    if (w * .62 > room.width) {
      w = room.width / .62;
      h = w * art.height / art.width;
    }
    return (
      room,
      Rect.fromLTWH(room.center.dx - w / 2, room.top, w, h)
    );
  }

  /// Black to see-through, lines in [accent]: colour fixed to the accent,
  /// opacity from the picture's brightness.
  static ColorFilter tint(Color accent) {
    // A little extra gain, so the thin lines' glow reads.
    const g = 1.4 * opacity;
    return ColorFilter.matrix(<double>[
      0, 0, 0, 0, accent.red.toDouble(), //
      0, 0, 0, 0, accent.green.toDouble(),
      0, 0, 0, 0, accent.blue.toDouble(),
      .2126 * g, .7152 * g, .0722 * g, 0, 0,
    ]);
  }

  /// A smooth fade from nothing to full over [share] of each end.
  static Gradient _fade(Alignment a, Alignment b, double share,
      [double? endShare]) {
    const n = 16;
    final stops = <double>[], colours = <Color>[];
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      final v = Curves.easeInOut.transform(t);
      stops.add(t * share);
      colours.add(Colors.white.withOpacity(v));
    }
    for (var i = n; i >= 0; i--) {
      final t = i / n;
      stops.add(1 - t * (endShare ?? share));
      colours.add(Colors.white.withOpacity(Curves.easeInOut.transform(t)));
    }
    return LinearGradient(begin: a, end: b, colors: colours, stops: stops);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<double?>(
        valueListenable: fieldTop,
        builder: (context, field, _) => LayoutBuilder(builder: (context, c) {
          if (field == null) return const SizedBox.expand();
          final (room, draw) = placeIn(c.biggest, captionHeight, field);
          if (draw.isEmpty) return const SizedBox.expand();
          // The visible part: the drawing, within the room.
          final shown = draw.intersect(room);
          final k = draw.width / art.width;
          final full = Rect.fromLTWH(
              draw.left - art.left * k - shown.left,
              draw.top - art.top * k - shown.top,
              pictureSize.width * k,
              pictureSize.height * k);
          return Stack(children: [
            Positioned.fromRect(
              rect: shown,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) =>
                    _fade(Alignment.topCenter, Alignment.bottomCenter, .10,
                            .22)
                        .createShader(r),
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) =>
                      _fade(Alignment.centerLeft, Alignment.centerRight, .26)
                          .createShader(r),
                  child: ClipRect(
                    child: Stack(clipBehavior: Clip.hardEdge, children: [
                      Positioned.fromRect(
                        rect: full,
                        child: ColorFiltered(
                          colorFilter: tint(PcColors.accent),
                          child: Image.asset(asset,
                              fit: BoxFit.fill,
                              filterQuality: FilterQuality.high),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}


/// Build 39: the stick's footer, "To reach this PC remotely, install PC
/// Always.", with "install PC Always" as a link that starts the installer
/// (as "Click to upgrade" does).
class PcInstallNote extends StatefulWidget {
  const PcInstallNote({Key? key}) : super(key: key);

  @override
  State<PcInstallNote> createState() => _PcInstallNoteState();
}

class _PcInstallNoteState extends State<PcInstallNote> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final base =
        TextStyle(fontFamily: kPcUiFont, fontSize: 13, color: PcColors.soft);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(kPcPortableNoteLead, style: base),
      MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => bind.mainGotoInstall(),
          child: Text(kPcPortableNoteLink,
              style: base.copyWith(
                  color: _hover
                      ? Color.lerp(PcColors.accent, Colors.white, .25)
                      : PcColors.accent,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: PcColors.accent.withOpacity(.6))),
        ),
      ),
      Text('.', style: base),
    ]);
  }
}

/// Build 39: the key cut-out's pixel work, run off the screen thread (on a
/// slow PC or a stick it froze the window for a second or two at start-up,
/// which made the welcome splash look rushed). [a]: the picture's pixels,
/// its width, the cut-out's width, height and offset, and the tight and
/// edge masks. Returns the key layer and the own-colours layer.
List<Uint8List> _pcCutOut(List<Object> a) {
  final px = ByteData.sublistView(a[0] as Uint8List);
  final pw = a[1] as int, w = a[2] as int, h = a[3] as int;
  final x0 = a[4] as int, y0 = a[5] as int;
  final tight = ByteData.sublistView(a[6] as Uint8List);
  final edge = ByteData.sublistView(a[7] as Uint8List);
  const latticeShift = _PcHexArt.latticeShift;
    final key = Uint8List(w * h * 4);
    final own = Uint8List(w * h * 4);
    double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
    // Near the outline (both sides): how much a pixel is hexagon line.
    // Drawn at the key's brightness such bits showed as bright specks,
    // strokes and brackets on its edge. Lines are violet with little green
    // and less red than blue (measured: 93,41,123 to 30,0,61); the key's
    // rim is grey and the ribbons pink, with more red and green.
    double lineAt(int x, int y) {
      if (x < 0 || y < 0 || x >= w || y >= h) return 0;
      if (edge.getUint8((y * w + x) * 4 + 3) == 0) return 0;
      final i = ((y + y0) * pw + x + x0) * 4;
      final r = px.getUint8(i), g = px.getUint8(i + 1), b = px.getUint8(i + 2);
      return g < 110 && r < b * .8 ? clamp01((b - g * 1.4 - 10) / 30) : 0.0;
    }

    // Build 38: how much a pixel is plain pattern, by comparing it with
    // the same place one lattice shift along (pure hexagons there): 1
    // where they match (a bit of hexagon line or empty cell caught on the
    // key's edge or round a ribbon), 0 where the key or a ribbon makes it
    // differ. Such bits are left out of the key, so the pattern under it
    // draws them at its own brightness (they showed as bright stubs and
    // specks along the edges and the rings).
    final sx = PcHexBackground.pictureSize.width.toInt();
    final shift = latticeShift.dx.toInt();
    double patternAt(int gx, int gy, int r, int g, int b) {
      final rx = gx + shift;
      if (rx >= sx) return 0;
      final j = (gy * pw + rx) * 4;
      final d = math.max((r - px.getUint8(j)).abs(),
          math.max((g - px.getUint8(j + 1)).abs(), (b - px.getUint8(j + 2)).abs()));
      return clamp01(1 - (d - 20) / 30);
    }


    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = ((y + y0) * pw + x + x0) * 4;
        final r = px.getUint8(i),
            g = px.getUint8(i + 1),
            b = px.getUint8(i + 2);
        final o = (y * w + x) * 4;
        final gx = x + x0, gy = y + y0;
        // The key: inside the outline (tight around the plug), plus the
        // sparkles' bright cores (the hexagon lines are much less green).
        final ta = tight.getUint8(o + 3) / 255;
        // Build 38: the tight outline all round (the widened one drew
        // the hexagon lines and ribbon glow just outside the key at the
        // key's brightness: a ragged second edge). Outside it, the lines
        // come only from the pattern, evenly; the ribbons' bright cores
        // stay through [spark].
        var inKey = ta;
        // Just outside the outline, the widened cut-out caught bits of
        // hexagon line (strong purple, little green): left out, so they
        // don't show brighter than the lines next to them.
        // Near the outline (both sides), bits of hexagon line are left out
        // of the key: drawn at the key's brightness they showed as bright
        // specks, strokes and brackets along its edge. The lines there are
        // drawn with the rest of the pattern instead.
        // Bits of hexagon line on the key's rim (see [lineAt]): drawn at
        // about the pattern's own brightness rather than the key's (so no
        // bright speck, and no dark notch where they were cut out).
        inKey *= 1 -
            lineAt(x, y) *
                (1 - PcHexBackground.linesGain / PcHexBackground.keyGain);
        final kr = r, kg = g, kb = b;
        var spark = gy < 980 ? clamp01((g - 95) / 70) : 0.0;
        // Plain pattern on the edge and round the ribbons: left out.
        final onEdge = edge.getUint8(o + 3) > 0;
        if ((onEdge && inKey > 0) || spark > 0) {
          final bg = patternAt(gx, gy, r, g, b);
          if (onEdge) inKey *= 1 - bg;
          // On the outline's own feathered rim (not the key's face),
          // hexagon line is left out entirely.
          if (onEdge && ta < .99) inKey *= 1 - lineAt(x, y);
          spark *= 1 - bg;
        }
        // Own colours: the orange contacts and the white label.
        final rf = r / 255, gf = g / 255, bf = b / 255;
        final mx = math.max(rf, math.max(gf, bf)),
            mn = math.min(rf, math.min(gf, bf));
        var oa = 0.0;
        if (rf > gf && gf > bf && mx > .15 && y + y0 > 880) {
          final hue = 60 * (gf - bf) / (mx - mn + 1e-6);
          if (hue > 15 && hue < 60 && (mx - mn) / mx > .45) {
            oa = clamp01((mx - .12) / .35);
          }
        }
        // Under the contacts' soft edges the key is left out, so they get
        // no light purple rim from the tinted key.
        // The contacts' darker orange rims: kept in their own colour
        // too, and the key left out under them (tinted, they became a
        // light purple fringe).
        final rim = gy > 880 && inKey > 0 ? clamp01((r - b - 15) / 50) : 0.0;
        oa = math.max(oa, rim);
        final ka = math.max(inKey, spark) * (gy > 880 ? 1 - oa : 1);
        if (ka > 0) {
          key[o] = kr;
          key[o + 1] = kg;
          key[o + 2] = kb;
          key[o + 3] = (ka * 255).round();
        }
        if (gx > 340 && gx < 620 && gy > 490 && gy < 900 && mx - mn < .09) {
          oa = math.max(oa, clamp01((mn - .25) / .45));
        }
        if (oa > 0) {
          own[o] = r;
          own[o + 1] = g;
          own[o + 2] = b;
          own[o + 3] = (oa * 255).round();
        }
      }
    }
    // Build 38: stray specks. Outside the outline, every small patch
    // of the key layer that stands on its own (bits of hexagon line or
    // glow caught on the key's edge, under [maxSpeck] picture pixels) is
    // left out; the rings, long and joined up, stay whole.
    {
      const maxSpeck = 140;
      bool cand(int i) =>
          key[i * 4 + 3] >= 20 && tight.getUint8(i * 4 + 3) < 230;
      final seen = Uint8List(w * h);
      final stack = <int>[], blob = <int>[];
      for (var start = 0; start < w * h; start++) {
        if (seen[start] != 0 || !cand(start)) continue;
        stack
          ..clear()
          ..add(start);
        blob.clear();
        seen[start] = 1;
        while (stack.isNotEmpty) {
          final i = stack.removeLast();
          blob.add(i);
          final x = i % w, y = i ~/ w;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final nx = x + dx, ny = y + dy;
              if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
              final j = ny * w + nx;
              if (seen[j] == 0 && cand(j)) {
                seen[j] = 1;
                stack.add(j);
              }
            }
          }
        }
        if (blob.length <= maxSpeck) {
          for (final i in blob) {
            key[i * 4 + 3] = 0;
          }
        }
      }
    }

  return [key, own];
}
