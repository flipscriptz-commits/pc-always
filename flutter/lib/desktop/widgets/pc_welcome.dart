// PC Always: the welcome splash (build 39, replacing build 38's fade-in).
// The PC Always logo zooms in toward the viewer, holds a moment, then
// crumbles into pieces that fall away and fade, revealing the home screen
// (about 2.6 s). A click or any key skips it. Plain Flutter painting: the
// logo is drawn once into a picture, then drawn again as pieces.
//
// Its clock starts only once the home background is ready (that work now
// runs off the screen thread too), so no part of it runs while the window
// is busy: build 38's went by too fast on a stick because its first second
// or two ran while the screen was frozen.
//
// When (decided once at start-up, before the first frame):
// - A fresh EXE install: the installer sets "pca-splash-pending" (only on a
//   fresh install, never on an upgrade). The first start after it plays the
//   splash, including "Open PC Always when done", and clears the mark as
//   the splash STARTS, so a crash mid-splash can't replay it every launch.
//   Uninstall then reinstall is a fresh install again, so it plays again.
// - An MSI install (no installer page): once, if PC Always never ran here
//   for this user (no saved home window, "pca-welcome-shown" not set).
// - A USB stick (the portable zip): once per stick, on any PC. The stick
//   keeps its own settings, and the "shown" flag holds the stick app's file
//   date, so a stick made from a new zip shows it again.
// - Debug builds: --show-welcome replays it.
//
// Build 41 (variant C): the logo is the PC Always lettering traced to
// outlines from preview/logo_ref.png (assets/pc_splash_logo.svg): black "PC"
// with a thin white outline, white "ALWAYS", and a faint white glow behind
// "PC" (assets/pc_splash_pc_glow.svg, blurred here). Never wider than fits
// in the window.

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_room.dart'
    show kPcSplashPendingKey;
import 'package:flutter_hbb/desktop/widgets/pc_stick_lock.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const _kShownKey = 'pca-welcome-shown';

/// Whether the welcome shows on this launch; set by [pcDecideWelcome].
final pcWelcomeNow = ValueNotifier<bool>(false);

/// Build 41: the splash logo (traced from preview/logo_ref.png).
const kPcSplashLogoAsset = 'assets/pc_splash_logo.svg';

/// Build 41: "PC" alone, in white, blurred behind the logo as a faint glow.
const kPcSplashGlowAsset = 'assets/pc_splash_pc_glow.svg';

/// The glow's blur (logical px at the logo's own size) and strength.
const kPcSplashGlowSigma = 3.0;
const kPcSplashGlowOpacity = .45;

/// The logo's width at full zoom, before the fit cap.
const kPcSplashLogoWidth = 420.0;

/// The logo's width in a window [maxWidth] wide: [kPcSplashLogoWidth], but
/// never wider than fits inside the window at the splash's largest zoom.
double pcSplashLogoWidth(double maxWidth) {
  const margin = 24.0, pad = 12.0;
  final fit = (maxWidth - 2 * margin) / PcWelcomeSplash.maxZoom - 2 * pad;
  return math.max(0.0, math.min(kPcSplashLogoWidth, fit));
}

/// The stick app's own stamp: its file date (kept when the zip is unpacked
/// or the stick is copied).
String _stickStamp() {
  try {
    return File(Platform.resolvedExecutable)
        .lastModifiedSync()
        .toUtc()
        .toIso8601String();
  } catch (_) {
    return 'Y';
  }
}

/// Decides whether the welcome shows now, and if so clears the installer's
/// mark / sets the "shown" flag at once (as it starts, not when it ends).
/// [noSavedWindow]: this PC has no saved home window (never ran PC Always).
bool pcDecideWelcome({required bool noSavedWindow, required bool force}) {
  var show = force;
  try {
    final shown = bind.mainGetLocalOption(key: _kShownKey);
    if (pcIsPortable()) {
      final value = _stickStamp();
      show = show || shown != value;
      if (show) bind.mainSetLocalOption(key: _kShownKey, value: value);
    } else {
      final pending = bind.mainGetLocalOption(key: kPcSplashPendingKey) == 'Y';
      show = show || pending || (noSavedWindow && shown != 'Y');
      if (pending) bind.mainSetLocalOption(key: kPcSplashPendingKey, value: '');
      if (show) bind.mainSetLocalOption(key: _kShownKey, value: 'Y');
    }
  } catch (_) {}
  pcWelcomeNow.value = show;
  return show;
}

/// The splash, laid over the whole home window body while [pcWelcomeNow]
/// is true.
class PcWelcomeSplash extends StatefulWidget {
  const PcWelcomeSplash({Key? key, this.onDone, this.debugValue})
      : super(key: key);

  final VoidCallback? onDone;

  /// Tests and previews: a fixed point of the animation (0..1), no clock.
  final double? debugValue;

  /// The whole animation.
  static const total = Duration(milliseconds: 2600);

  /// Phases, as shares of [total]: zoom in, hold, crumble.
  static const zoomEnd = .34, holdEnd = .52;

  /// The logo's largest zoom (end of the hold).
  static const maxZoom = 1.3;

  @override
  State<PcWelcomeSplash> createState() => _PcWelcomeSplashState();
}

class _PcWelcomeSplashState extends State<PcWelcomeSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: PcWelcomeSplash.total);
  final _logoKey = GlobalKey();
  ui.Image? _logo;
  bool _started = false;
  bool _done = false;
  bool _grabbing = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });
    if (widget.debugValue != null) {
      _c.value = widget.debugValue!;
      return;
    }
    // Start once the background is ready and two frames have gone by.
    PcHexBackground.ready().whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _done) return;
          setState(() => _started = true);
          _c.forward();
        });
      });
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _logo?.dispose();
    _c.dispose();
    super.dispose();
  }

  /// Any key skips it; the key goes no further.
  bool _onKey(KeyEvent e) {
    if (e is KeyDownEvent) _skip();
    return true;
  }

  void _skip() {
    if (!mounted || _done) return;
    _c.stop();
    _finish();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    HardwareKeyboard.instance.removeHandler(_onKey);
    pcWelcomeNow.value = false;
    widget.onDone?.call();
  }

  /// The logo as a picture, for the pieces (taken once, as the hold ends).
  Future<void> _grab() async {
    if (_logo != null) return;
    final b = _logoKey.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary || _grabbing) return;
    _grabbing = true;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final ui.Image img;
    try {
      img = await b.toImage(pixelRatio: dpr);
    } catch (_) {
      _grabbing = false;
      return;
    }
    if (!mounted) {
      img.dispose();
      return;
    }
    setState(() => _logo = img);
  }

  static double _ramp(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          const zoomEnd = PcWelcomeSplash.zoomEnd,
              holdEnd = PcWelcomeSplash.holdEnd;
          // Zoom in toward the viewer: small and far to large and near.
          final zoom = Curves.easeOutCubic.transform(_ramp(t, 0, zoomEnd));
          final hold = _ramp(t, zoomEnd, holdEnd);
          final scale = .35 + .9 * zoom + .05 * hold;
          final fadeIn = _ramp(t, 0, zoomEnd * .55);
          final crumble = _ramp(t, holdEnd, 1);
          if (t >= holdEnd - .03 && _logo == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _grab());
          }
          // The dark cover lifts as the pieces fall, showing the home
          // screen underneath.
          final cover = (_started || widget.debugValue != null)
              ? 1 - Curves.easeIn.transform(_ramp(t, holdEnd + .08, 1))
              : 1.0;
          final pieces = crumble > 0 && _logo != null;
          return Stack(fit: StackFit.expand, children: [
            Opacity(
              opacity: cover,
              child: Container(
                color: Color.lerp(PcSkin.current.bg, Colors.black, .35),
              ),
            ),
            Center(
              child: Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: pieces ? 0 : fadeIn,
                  child: RepaintBoundary(
                    key: _logoKey,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: PcSplashLogo(
                          width: pcSplashLogoWidth(
                              MediaQuery.of(context).size.width)),
                    ),
                  ),
                ),
              ),
            ),
            if (pieces)
              Positioned.fill(
                child: CustomPaint(
                  painter: _PcCrumblePainter(
                      _logo!,
                      scale / MediaQuery.of(context).devicePixelRatio,
                      Curves.easeIn.transform(crumble)),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// The logo with its faint glow behind "PC" (the glow is inside the part
/// the pieces are taken from, so it breaks apart with the letters).
class PcSplashLogo extends StatelessWidget {
  const PcSplashLogo({Key? key, required this.width}) : super(key: key);
  final double width;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: Opacity(
          key: const ValueKey('pc-splash-glow'),
          opacity: kPcSplashGlowOpacity,
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
                sigmaX: kPcSplashGlowSigma, sigmaY: kPcSplashGlowSigma),
            child: SvgPicture.asset(kPcSplashGlowAsset, width: width),
          ),
        ),
      ),
      SvgPicture.asset(kPcSplashLogoAsset, width: width),
    ]);
  }
}

/// The logo breaking into pieces: a grid of small tiles, each falling with
/// its own drift and spin and fading out; the pieces nearer the middle let
/// go a little later.
class _PcCrumblePainter extends CustomPainter {
  _PcCrumblePainter(this.logo, this.scale, this.t);
  final ui.Image logo;
  final double scale;
  final double t;

  static const cols = 26, rows = 9;

  @override
  void paint(Canvas canvas, Size size) {
    final w = logo.width.toDouble(), h = logo.height.toDouble();
    final dw = w * scale, dh = h * scale;
    final origin = Offset((size.width - dw) / 2, (size.height - dh) / 2);
    final cw = w / cols, ch = h / rows;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final seed = r * 131 + c * 17;
        final rnd = math.Random(seed);
        // Outer pieces go first.
        final fromMid = ((c + .5) / cols - .5).abs() * 2;
        final delay = (1 - fromMid) * .35 + rnd.nextDouble() * .15;
        final p = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
        if (p >= 1) continue;
        final src = Rect.fromLTWH(c * cw, r * ch, cw, ch);
        final home = origin + Offset(c * cw * scale, r * ch * scale);
        final drift = (rnd.nextDouble() - .5) * 160 + ((c + .5) / cols - .5) * 120;
        final fall = p * p * (size.height * .55 + rnd.nextDouble() * 120);
        final spin = (rnd.nextDouble() - .5) * 4 * p;
        final shrink = 1 - .5 * p;
        paint.color = Color.fromRGBO(255, 255, 255, (1 - p) * (1 - p));
        canvas.save();
        canvas.translate(home.dx + cw * scale / 2 + drift * p,
            home.dy + ch * scale / 2 + fall);
        canvas.rotate(spin);
        canvas.scale(shrink);
        canvas.drawImageRect(
            logo,
            src,
            Rect.fromCenter(
                center: Offset.zero,
                width: cw * scale + .6,
                height: ch * scale + .6),
            paint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PcCrumblePainter old) =>
      old.t != t || old.logo != logo || old.scale != scale;
}
