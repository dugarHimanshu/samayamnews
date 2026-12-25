import 'package:news_app/utils/app_colors.dart';
import 'dart:math' as math; // pi, sin for the curl maths
import 'dart:ui' as ui; // ui.Image (page snapshot), ui.Gradient, ui.Vertices
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart'; // SpringSimulation (settle animation after you let go)
import 'package:flutter/rendering.dart'; // RenderRepaintBoundary (used to snapshot a page)
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'dart:async';
import '../../models/advertisement.dart';
import '../../services/api_client.dart';
import '../../models/magazine.dart';
import '../../models/news_article.dart';
import '../../models/advertisement_campaign.dart';
import '../../services/like_store.dart';
import '../../services/news_service.dart';
import '../../services/saved_news_store.dart';
import '../../services/read_news_store.dart';
import '../../services/magazine_store.dart';
import '../../services/article_translator.dart';
import '../../services/story_timeline_service.dart';
import '../../utils/display_formatters.dart';
import '../../widgets/common/app_media_viewer.dart';
import '../../widgets/home/auto_sliding_ad_card.dart';
import '../../widgets/news/news_actions.dart';
import '../../widgets/home/swipe_up_button.dart';
import '../../widgets/news/news_brand.dart';
import 'news_story_page.dart';
import '../../widgets/timeline/story_timeline_sheet.dart';
import '../magazine/magazine_reader_page.dart';

// ============================================================
// LAYOUT CONFIG
// Decides the device type and sizes (hero image height, max width)
// ============================================================

enum DeviceType { mobile, foldable, tablet, desktop }

class NewsLayoutConfig {
  // Works out what kind of device we are on, based on screen width
  static DeviceType getDeviceType(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final shortest = MediaQuery.of(context).size.shortestSide;
    if (width < 320 || (width >= 280 && width <= 360 && shortest < 450)) {
      return DeviceType.foldable;
    }
    if (width < 600) return DeviceType.mobile;
    if (width < 1024) return DeviceType.tablet;
    return DeviceType.desktop;
  }

  // Maximum width of a news page (limits it on big screens)
  static double maxWidth(BuildContext context) {
    switch (getDeviceType(context)) {
      case DeviceType.foldable:
      case DeviceType.mobile:
        return double.infinity;
      case DeviceType.tablet:
        return 680;
      case DeviceType.desktop:
        return 780;
    }
  }

  // Height of the hero image at the top of each story
  static double heroHeight(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    if (h < 640) return h * 0.30;
    if (h < 750) return h * 0.33;
    if (h < 880) return h * 0.36;
    return h * 0.38; // for tall flagship devices like S25 Ultra, Pixel 9 Pro XL
  }
}

// ============================================================
// BOOK PAGE FLIP (replaces PageView)
//
// HOW IT WORKS
// 1. The current page is photographed (a snapshot image).
// 2. While you drag, that snapshot is redrawn as a bent mesh:
//    the bottom part of the page wraps around a cylinder (the curl),
//    and the end of the page lies flipped over on top (the back side).
// 3. The NEXT page is a normal live widget waiting underneath,
//    and a soft shadow is painted on it by the curl.
// ============================================================

class BookPageFlip extends StatefulWidget {
  // How many pages in total
  final int itemCount;

  // Builds the page for a given index (same idea as PageView.builder)
  final IndexedWidgetBuilder itemBuilder;

  // Called when the visible page changes (after the flip passes halfway)
  final ValueChanged<int>? onPageChanged;

  // Called every frame with the live page position (e.g. 1.37 = 37% into flipping page 1)
  final ValueChanged<double>? onPageScroll;

  // For pages that can be longer than the screen: the page's own scroll. A swipe
  // first moves the page to its end; the next swipe turns it. Null = pages never scroll.
  final ScrollController? Function(int index)? pageScroll;

  const BookPageFlip({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.onPageChanged,
    this.onPageScroll,
    this.pageScroll,
  });

  @override
  State<BookPageFlip> createState() => BookPageFlipState();
}

class BookPageFlipState extends State<BookPageFlip>
    with SingleTickerProviderStateMixin {
  // ----------------------------------------------------------
  // TUNING KNOBS - change these numbers to adjust the feel
  // ----------------------------------------------------------

  // Size of the curl roll as a fraction of screen height.
  // 0.05 = tight thin curl, 0.10 = big soft curl.
  static const double _curlRadiusFactor = 0.075;

  // Strength of the shadow the curl casts on the page underneath (0 - 1)
  static const double _castShadowStrength = 0.45;

  // How dark the page underneath starts (0 - 1). It brightens as you flip.
  static const double _underPageDim = 0.30;

  // Fraction of the screen height you drag to flip one full page (smaller = more sensitive)
  static const double _dragDistanceFactor = 0.9;

  // Swipe speed (pixels/second) that counts as a "fling" and always flips the page
  static const double _flingVelocity = 500;

  // Sharpness of the page snapshot (device pixel ratio is capped to this).
  // Higher = sharper but uses more memory.
  static const double _maxSnapshotPixelRatio = 3.0;

  // Colour of the back of the paper (the side you see on the flipped part)
  static const Color _paperColor = Color(0xFFF3F0E8);

  // Background behind every page (same as the screen background)
  static const Color _pageBackground = Color(0xFFF8F8F6);

  // Spring used when the page settles after you let go
  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 140, // higher = faster snap
    ratio: 1.0, // 1.0 = no bounce
  );

  // ----------------------------------------------------------
  // STATE
  // ----------------------------------------------------------

  // Holds the live page position as a decimal number.
  // Example: 2.0 = page 2 fully shown, 2.5 = page 2 half flipped.
  late final AnimationController _ctrl;

  int _currentPage = 0; // last page reported through onPageChanged
  Size _size = const Size(1, 1); // available size, measured in build()
  bool _dragging = false; // true while the finger is on the screen
  bool _dirty = false; // true if the pages changed while we were moving

  // Snapshots (photos) of pages, by page index. Used while flipping.
  final Map<int, ui.Image> _snaps = {};

  // One GlobalKey per page so we can photograph that page.
  final Map<int, GlobalKey> _keys = {};

  // Cache of built page widgets (so they are not rebuilt on every frame).
  final Map<int, Widget> _pageCache = {};

  // True when nothing is moving
  bool get _isIdle => !_dragging && !_ctrl.isAnimating;

  @override
  void initState() {
    super.initState();
    // "unbounded" lets the value be any number, so we can use it as a page position
    _ctrl = AnimationController.unbounded(vsync: this, value: 0);
    _ctrl.addListener(_onTick);
    _ctrl.addStatusListener(_onStatus);
    _captureNeeded(); // take the first snapshots after the first frame
  }

  @override
  void didUpdateWidget(covariant BookPageFlip oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The parent rebuilt (news changed, liked, etc.): forget cached pages
    _pageCache.clear();
    if (_isIdle) {
      _captureNeeded(refresh: true); // re-photograph the pages
    } else {
      _dirty = true; // do it once the page stops moving
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    for (final img in _snaps.values) {
      img.dispose();
    }
    _snaps.clear();
    super.dispose();
  }

  // Runs every time the page position changes (drag or spring animation)
  void _onTick() {
    widget.onPageScroll?.call(_ctrl.value);

    // Report a page change when the position rounds to a different page
    final rounded = _ctrl.value.round();
    if (rounded != _currentPage) {
      _currentPage = rounded;
      widget.onPageChanged?.call(rounded);
    }
  }

  // Runs when the spring animation finishes
  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      final refresh = _dirty;
      _dirty = false;
      _captureNeeded(refresh: refresh);
    }
  }

  /// Turns to the next page with the same animation as a swipe.
  void flipToNext() {
    final page = _ctrl.value.round();
    if (!_isIdle || page >= widget.itemCount - 1) return;
    _ctrl.animateWith(SpringSimulation(_spring, _ctrl.value, page + 1.0, 0));
  }

  // Jump to a page instantly with no animation (used via GlobalKey)
  void jumpToPage(int page) {
    _ctrl.stop();
    _ctrl.value = page.toDouble();
    _captureNeeded(refresh: true);
  }

  // ----------------------------------------------------------
  // SNAPSHOTS (photos of pages)
  // ----------------------------------------------------------

  // Gets (or creates) the key used to photograph page [i]
  GlobalKey _keyFor(int i) => _keys.putIfAbsent(i, () => GlobalKey());

  // Photographs the pages around the current one (previous, current, next).
  // Runs after the next frame is painted, so the pages are ready to be photographed.
  void _captureNeeded({bool refresh = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final centre = _ctrl.value.round();

      for (final i in [centre, centre - 1, centre + 1]) {
        _capture(i, refresh: refresh);
      }

      // Throw away snapshots / cached pages that are far away (saves memory)
      if (_isIdle) {
        _snaps.removeWhere((i, img) {
          final far = (i - centre).abs() > 2;
          if (far) img.dispose();
          return far;
        });
        _pageCache.removeWhere((i, _) => (i - centre).abs() > 2);
      }
    });
    WidgetsBinding.instance.scheduleFrame(); // make sure a frame happens
  }

  // Takes one snapshot of page [i]
  Future<void> _capture(int i, {bool refresh = false}) async {
    if (i < 0 || i >= widget.itemCount) return;
    if (!refresh && _snaps.containsKey(i)) return; // already have it

    final boundary = _keys[i]?.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return; // page not on screen

    final ratio = MediaQuery.of(context)
        .devicePixelRatio
        .clamp(1.0, _maxSnapshotPixelRatio)
        .toDouble();

    try {
      final img = await boundary.toImage(pixelRatio: ratio);
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _snaps[i];
      // Never swap an image that might be on screen right now
      if (old != null && !_isIdle) {
        img.dispose();
        return;
      }
      _snaps[i] = img;
      old?.dispose();
    } catch (_) {
      // Snapshot failed this time; it will be retried on the next drag
    }
  }

  // ----------------------------------------------------------
  // GESTURES
  // ----------------------------------------------------------

  Drag? _scrollDrag; // set while this swipe scrolls a long page instead of turning it
  DragStartDetails? _scrollStart; // set until the first movement shows which way the swipe goes

  /// The current page's scroll position, when it has more to show in the swipe's direction.
  ScrollPosition? _scrollable(double dy) {
    final controller = widget.pageScroll?.call(_ctrl.value.round());
    if (controller == null || !controller.hasClients) return null;
    final p = controller.position;
    final more = dy < 0 ? p.extentAfter : p.extentBefore;
    return more > 1 ? p : null;
  }

  /// The page looks different after scrolling, so its old photo cannot be used for the curl.
  void _forgetSnapshot() {
    _snaps.remove(_ctrl.value.round())?.dispose();
  }

  // Finger touched and started dragging: stop any running animation
  void _onDragStart(DragStartDetails d) {
    final resting = (_ctrl.value - _ctrl.value.round()).abs() < 0.002;
    _scrollStart = widget.pageScroll != null && resting ? d : null;
    _dragging = true;
    _ctrl.stop();
    _captureNeeded(); // make sure snapshots are ready
  }

  // Finger is moving: update the page position directly
  void _onDragUpdate(DragUpdateDetails d) {
    final start = _scrollStart;
    if (start != null && d.delta.dy != 0) {
      _scrollStart = null;
      final position = _scrollable(d.delta.dy);
      if (position != null) {
        _forgetSnapshot();
        _scrollDrag = position.drag(start, () => _scrollDrag = null);
      }
    }
    if (_scrollDrag != null) {
      _scrollDrag!.update(d);
      return;
    }

    final maxPage = (widget.itemCount - 1).toDouble();

    // Dragging UP (negative dy) goes to the next page, so we subtract
    final target = (_ctrl.value - d.delta.dy / (_size.height * _dragDistanceFactor))
        .clamp(0.0, maxPage)
        .toDouble();

    // The page that will be curled needs a snapshot first.
    // If it is not ready yet, wait (it only takes a frame or two).
    final isWholePage = (target - target.round()).abs() < 0.002;
    if (!isWholePage && !_snaps.containsKey(target.floor())) {
      _captureNeeded();
      return;
    }

    _ctrl.value = target;
  }

  // Finger lifted
  void _onDragEnd(DragEndDetails d) {
    if (_scrollDrag != null) {
      _dragging = false;
      _scrollDrag!.end(d); // keeps gliding, like any list
      return;
    }
    _release(d.primaryVelocity ?? 0);
  }

  // Drag was cancelled (e.g. a system gesture took over). A plain tap also ends up
  // here without any drag having started: nothing to settle then.
  void _onDragCancel() {
    if (_scrollDrag != null) {
      _dragging = false;
      _scrollDrag!.cancel();
      return;
    }
    if (_dragging) _release(0);
  }

  // Decide which page to land on, then spring there
  void _release(double velocity) {
    _dragging = false; // velocity is px/s, negative = swiping up
    final maxPage = (widget.itemCount - 1).toDouble();

    // Default: snap to the nearest page
    double target = _ctrl.value.roundToDouble();

    // A fast swipe overrides it, so quick flicks always flip
    if (velocity < -_flingVelocity) {
      target = _ctrl.value.ceilToDouble(); // go forward
    } else if (velocity > _flingVelocity) {
      target = _ctrl.value.floorToDouble(); // go back
    }
    target = target.clamp(0.0, maxPage).toDouble();

    // Spring from the current position to the target, keeping the finger's speed
    _ctrl.animateWith(
      SpringSimulation(
        _spring,
        _ctrl.value,
        target,
        -velocity / (_size.height * _dragDistanceFactor), // px/s -> pages/s
      ),
    );
  }

  // ----------------------------------------------------------
  // BUILDING
  // ----------------------------------------------------------

  // One real (live) page. It is cached so it is not rebuilt every frame.
  // Only the top page can be touched; hidden ones ignore touches.
  Widget _page(int i, {required bool interactive}) {
    final inner = _pageCache.putIfAbsent(
      i,
      () => RepaintBoundary(
        key: _keyFor(i), // lets us take a snapshot of this page
        child: ColoredBox(
          color: _pageBackground, // makes every page fully opaque
          child: widget.itemBuilder(context, i),
        ),
      ),
    );

    return KeyedSubtree(
      key: ValueKey('page_$i'), // keeps each page's state when layers reorder
      child: IgnorePointer(ignoring: !interactive, child: inner),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Nothing to show
    if (widget.itemCount == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        _size = Size(constraints.maxWidth, constraints.maxHeight);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _onDragStart,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          onVerticalDragCancel: _onDragCancel,
          // A long page stopped scrolling: photograph it again as it looks now.
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (_) {
              if (widget.pageScroll != null && _isIdle) {
                _forgetSnapshot();
                _captureNeeded();
              }
              return false;
            },
            // ClipRect hides anything that goes outside the screen
            child: ClipRect(
              // Rebuild every time the page position changes
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) => _buildStack(),
              ),
            ),
          ),
        );
      },
    );
  }

  // Builds the layers for the current page position
  Widget _buildStack() {
    final maxPage = widget.itemCount - 1;
    final pos = _ctrl.value.clamp(0.0, maxPage.toDouble()).toDouble();

    // "settled" = the position is (almost) exactly on one page
    final nearest = pos.round();
    final settled = (pos - nearest).abs() < 0.002;

    final base = settled ? nearest : pos.floor(); // the page being flipped
    final t = settled ? 0.0 : pos - base; // flip progress: 0 = flat, 1 = gone

    // We can only draw the curl if we have a snapshot of the page
    final peeling = !settled && _snaps.containsKey(base);

    final layers = <Widget>[];

    // Previous page: hidden at the very bottom (kept ready for flipping back)
    if (base - 1 >= 0) layers.add(_page(base - 1, interactive: false));

    if (peeling) {
      // Order (bottom -> top): current (hidden), next page, curl drawing
      layers.add(_page(base, interactive: false));
      layers.add(_page(base + 1, interactive: false));
      layers.add(
        Positioned.fill(
          key: const ValueKey('curl'),
          child: IgnorePointer(
            child: CustomPaint(
              painter: _CurlPainter(
                image: _snaps[base]!,
                progress: t,
                maxRadius: _size.height * _curlRadiusFactor,
                castShadow: _castShadowStrength,
                underDim: _underPageDim,
                paperColor: _paperColor,
              ),
            ),
          ),
        ),
      );
    } else {
      // Resting: next page hidden underneath, current page live on top
      if (base + 1 <= maxPage) layers.add(_page(base + 1, interactive: false));
      layers.add(_page(base, interactive: settled));
    }

    return Stack(fit: StackFit.expand, children: layers);
  }
}

// ============================================================
// CURL PAINTER
// Draws the snapshot of a page bent around a cylinder.
//
// Page coordinates: y = 0 is the top of the page, y = height is the bottom.
// "a" is the line where the curl starts (it moves from the bottom to the top).
// "r" is the radius of the curl roll.
//
//   y <= a            -> flat part of the page (stays where it is)
//   a < y < a + pi*r  -> wraps around the roll (the curved part)
//   y >= a + pi*r     -> flipped over, lying on top (back of the paper)
// ============================================================

class _CurlPainter extends CustomPainter {
  final ui.Image image; // snapshot of the page being flipped
  final double progress; // 0 = flat page, 1 = page completely gone
  final double maxRadius; // biggest radius of the roll, in pixels
  final double castShadow; // strength of the shadow on the page underneath
  final double underDim; // how dark the page underneath starts
  final Color paperColor; // colour of the back of the paper

  const _CurlPainter({
    required this.image,
    required this.progress,
    required this.maxRadius,
    required this.castShadow,
    required this.underDim,
    required this.paperColor,
  });

  // How many slices the curved part is cut into (more = smoother curve)
  static const int _steps = 28;

  // Converts a position on the flat page (y) to where it appears on screen.
  static double _screenY(double y, double a, double r) {
    final d = y - a; // distance past the start of the curl
    if (d <= 0) return y; // flat part
    if (d < math.pi * r) return a + r * math.sin(d / r); // on the roll
    return a - (d - math.pi * r); // flipped back, going upwards
  }

  // Grey colour used to darken / lighten (1 = unchanged, 0 = black)
  static Color _gray(double v, [double alpha = 1.0]) {
    final c = (v.clamp(0.0, 1.0) * 255).round();
    return Color.fromRGBO(c, c, c, alpha);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // The roll starts tight, gets fuller in the middle, tightens at the end
    final r = maxRadius * (0.55 + 0.45 * math.sin(math.pi * progress));

    // Where the curl starts. Moves from the bottom (h) to above the top (-2r).
    final a = h - progress * (h + 2 * r);

    // Ratio between snapshot pixels and screen pixels
    final sx = image.width / w;
    final sy = image.height / h;

    // Paint that uses the snapshot as its texture
    final texPaint = Paint()
      ..shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
      )
      ..filterQuality = FilterQuality.medium;

    // ------------------------------------------------------
    // 1) PAGE UNDERNEATH: darken it and add the curl's shadow
    // ------------------------------------------------------

    // Overall dimming that fades away as the page is revealed
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = Colors.black.withValues(alpha: underDim * (1 - progress)),
    );

    // Soft shadow just below the lowest point of the curl
    final lowestFrontY = math.min(math.max(a + math.pi * r / 2, 0.0), h);
    final edgeY = _screenY(lowestFrontY, a, r);
    final shadowLen = r * 3 + 24;
    final shadowAlpha = castShadow * (1 - progress);
    canvas.drawRect(
      Rect.fromLTWH(0, edgeY, w, shadowLen),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, edgeY),
          Offset(0, edgeY + shadowLen),
          [
            Colors.black.withValues(alpha: shadowAlpha),
            Colors.black.withValues(alpha: shadowAlpha * 0.3),
            Colors.black.withValues(alpha: 0),
          ],
          [0.0, 0.35, 1.0],
        ),
    );

    // ------------------------------------------------------
    // 2) FRONT OF THE PAGE: flat part + the curved part facing us
    // ------------------------------------------------------

    final frontEnd = math.min(a + math.pi * r / 2, h); // roll turns sideways here
    final frontStart = math.max(a, 0.0);
    final frontYs = <double>[];
    if (frontEnd > frontStart) {
      if (a > 0) frontYs.add(0.0); // top of the page (flat part)
      for (var i = 0; i <= _steps; i++) {
        frontYs.add(frontStart + (frontEnd - frontStart) * i / _steps);
      }
    }

    // Front shading: gets darker as the paper turns away from us
    double frontShade(double y) {
      final d = y - a;
      if (d <= 0) return 1.0;
      final theta = (d / r).clamp(0.0, math.pi / 2).toDouble();
      return 1 - 0.38 * math.pow(math.sin(theta), 1.2).toDouble();
    }

    _drawStrip(
      canvas,
      frontYs,
      w: w,
      a: a,
      r: r,
      sx: sx,
      sy: sy,
      colorAt: (y) => _gray(frontShade(y)),
      texPaint: texPaint,
      mode: BlendMode.modulate, // texture x colour = shaded page
    );

    // ------------------------------------------------------
    // 3) SHADOW of the flipped part on the flat page below it
    // ------------------------------------------------------

    final hasFlatBack = h > a + math.pi * r;
    if (hasFlatBack) {
      final tip = _screenY(h, a, r); // where the end of the page is on screen
      if (tip > 0) {
        final top = math.max(0.0, tip - 40);
        canvas.drawRect(
          Rect.fromLTRB(0, top, w, tip),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, top),
              Offset(0, tip),
              [
                Colors.black.withValues(alpha: 0),
                Colors.black.withValues(alpha: 0.22),
              ],
            ),
        );
      }
    }

    // ------------------------------------------------------
    // 4) BACK OF THE PAGE: the part that is turned over
    // ------------------------------------------------------

    final backStart = math.max(a + math.pi * r / 2, 0.0);
    final backYs = <double>[];
    if (backStart < h) {
      final curveEnd = math.min(a + math.pi * r, h);
      if (curveEnd > backStart) {
        for (var i = 0; i <= _steps; i++) {
          backYs.add(backStart + (curveEnd - backStart) * i / _steps);
        }
      } else {
        backYs.add(backStart);
      }
      if (curveEnd < h) backYs.add(h); // the flat flipped end
    }

    // Back shading: dark where it turns away, lighter as it lies flat
    double backShade(double y) {
      final d = y - a;
      if (d >= math.pi * r) return 0.97;
      final u = ((d / r - math.pi / 2) / (math.pi / 2)).clamp(0.0, 1.0).toDouble();
      return 0.62 + 0.35 * math.pow(u, 0.7).toDouble();
    }

    // 4a) plain paper colour
    _drawStrip(
      canvas,
      backYs,
      w: w,
      a: a,
      r: r,
      sx: sx,
      sy: sy,
      colorAt: (y) => Color.lerp(Colors.black, paperColor, backShade(y))!,
      texPaint: null,
      mode: BlendMode.src,
    );

    // 4b) a very faint ghost of the print showing through the paper
    _drawStrip(
      canvas,
      backYs,
      w: w,
      a: a,
      r: r,
      sx: sx,
      sy: sy,
      colorAt: (y) => _gray(backShade(y), 0.14),
      texPaint: texPaint,
      mode: BlendMode.modulate,
    );
  }

  // Draws one strip of the page as a triangle mesh.
  // [ys] are the page positions of each slice (top to bottom).
  // If [texPaint] is null only colours are drawn (plain paper).
  void _drawStrip(
    Canvas canvas,
    List<double> ys, {
    required double w,
    required double a,
    required double r,
    required double sx,
    required double sy,
    required Color Function(double y) colorAt,
    required Paint? texPaint,
    required BlendMode mode,
  }) {
    if (ys.length < 2) return; // need at least one slice

    final positions = <Offset>[]; // where each point goes on screen
    final texCoords = <Offset>[]; // which pixel of the snapshot it shows
    final colors = <Color>[]; // shading colour of each point

    for (final y in ys) {
      final screenY = _screenY(y, a, r);
      final c = colorAt(y);

      // left and right point of this slice
      positions.add(Offset(0, screenY));
      positions.add(Offset(w, screenY));

      texCoords.add(Offset(0, y * sy));
      texCoords.add(Offset(w * sx, y * sy));

      colors.add(c);
      colors.add(c);
    }

    final vertices = ui.Vertices(
      ui.VertexMode.triangleStrip,
      positions,
      textureCoordinates: texPaint != null ? texCoords : null,
      colors: colors,
    );
    canvas.drawVertices(vertices, mode, texPaint ?? Paint());
  }

  @override
  bool shouldRepaint(covariant _CurlPainter old) =>
      old.progress != progress ||
      old.image != image ||
      old.maxRadius != maxRadius;
}

// ============================================================
// NEWS HOME SCREEN (the widget main_shell.dart uses)
// ============================================================

class NewsHomeScreen extends StatefulWidget {
  final String selectedLanguage;
  final String selectedState;
  final String selectedDistrict;
  final ValueChanged<bool>? onChromeVisibilityChanged;

  const NewsHomeScreen({
    super.key,
    required this.selectedLanguage,
    required this.selectedState,
    required this.selectedDistrict,
    this.onChromeVisibilityChanged,
  });

  @override
  State<NewsHomeScreen> createState() => NewsHomeScreenState();
}

class NewsHomeScreenState extends State<NewsHomeScreen>
    with WidgetsBindingObserver {
  // Key lets us call jumpToPage() on the flip widget (used after reloading news)
  final GlobalKey<BookPageFlipState> _flipKey = GlobalKey<BookPageFlipState>();

  final NewsService _newsService = NewsService.instance;
  final SavedNewsStore _savedStore = SavedNewsStore.instance;
  final MagazineStore _magazineStore = MagazineStore.instance;

  // Feed items in display order:
  // NewsArticle, AdvertisementItem or Magazine (ads are placed by the API).
  final List<dynamic> _feedItems = [];

  /// Client: the magazine comes only after 20-30 pages. The server may send it
  /// earlier, so it is held back until this many pages are in front of it.
  static const int _pagesBeforeMagazine = 25;
  final List<Magazine> _heldMagazines = [];

  void _appendFeed(List<Object> items) {
    void placeMagazine() {
      if (_heldMagazines.isEmpty) return;
      final last = _feedItems.lastIndexWhere((e) => e is Magazine || e is _FeedCover);
      if (_feedItems.length - 1 - last >= _pagesBeforeMagazine) _feedItems.add(_heldMagazines.removeAt(0));
    }

    for (final item in items) {
      if (item is Magazine) {
        _heldMagazines.add(item);
      } else {
        _feedItems.add(item);
      }
      placeMagazine();
    }
  }

  List<NewsArticle> get _articles => _feedItems.whereType<NewsArticle>().toList();
  String? _nextCursor;
  bool _loadingMore = false;
  String? _latestId; // newest article id we have shown (for the "new stories" check)
  bool _hasNewStories = false;
  bool _isLoading = true;
  String? _error;
  int _currentPage = 0;
  bool _showHeader = true;
  Timer? _headTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _savedStore.load();
    _magazineStore.load();
    _loadNews();
    // Instead of a realtime DB connection per phone, check a tiny CDN-cached endpoint every minute.
    _headTimer = Timer.periodic(const Duration(seconds: 60), (_) => _checkForNewStories());
  }

  // Reload news when state / district / language changes
  @override
  void didUpdateWidget(covariant NewsHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedState != widget.selectedState ||
        oldWidget.selectedDistrict != widget.selectedDistrict ||
        oldWidget.selectedLanguage != widget.selectedLanguage) {
      _loadNews();
    }
  }

  // Check for new stories when the app comes back to the foreground
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkForNewStories();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _headTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkForNewStories() async {
    if (_isLoading || !mounted) return;
    try {
      final latest = await _newsService.latestId(
        state: widget.selectedState,
        district: widget.selectedDistrict,
      );
      if (!mounted) return;
      if (latest != null && _latestId != null && latest != _latestId) {
        // Refresh in place only while the reader is on the cover or first story; otherwise show a pill.
        if (_currentPage <= 1) {
          await _loadNews(refresh: true);
        } else {
          setState(() => _hasNewStories = true);
        }
      }
    } catch (_) {}
  }

  void _trackPage(int index) {
    if (index < 0 || index >= _feedItems.length) return;
    final item = _feedItems[index];
    if (item is NewsArticle) {
      Analytics.instance.track('view', item.id);
      ReadNewsStore.instance.markRead(item.id); // for the "Unread" category
    }
    if (item is AdvertisementItem) Analytics.instance.track('ad_impression', item.id);
  }

  // Loads the next page when the reader gets close to the end.
  Future<void> _maybeLoadMore() async {
    if (_loadingMore || _nextCursor == null || _currentPage < _feedItems.length - 4) return;
    _loadingMore = true;
    try {
      final page = await _newsService.fetchFeed(
        state: widget.selectedState,
        district: widget.selectedDistrict,
        cursor: _nextCursor,
      );
      if (!mounted) return;
      setState(() {
        _appendFeed(page.items);
        _nextCursor = page.nextCursor;
      });
      LikeStore.instance.load(page.articles);
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  // Loads the first page (with a spinner unless refresh = true)
  Future<void> _loadNews({bool refresh = false}) async {
    setState(() {
      if (!refresh) _isLoading = true;
      _error = null;
    });

    try {
      final page = await _newsService.fetchFeed(
        state: widget.selectedState,
        district: widget.selectedDistrict,
      );
      if (!mounted) return;
      setState(() {
        _feedItems.clear();
        _heldMagazines.clear();
        // Client (round 5): page 1 is the M2M logo cover, the news starts on page 2.
        if (page.items.isNotEmpty) _feedItems.add(const _FeedCover());
        _appendFeed(page.items);
        _nextCursor = page.nextCursor;
        _latestId = page.articles.isEmpty ? null : page.articles.first.id;
        _hasNewStories = false;
        _isLoading = false;
        _currentPage = 0;
      });
      LikeStore.instance.load(page.articles);
      _trackPage(0); // the first page is on screen now (later pages report through onPageChanged)
      // Go back to the first page after reloading
      _flipKey.currentState?.jumpToPage(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'We could not load the latest news.';
        _isLoading = false;
      });
    }
  }

  // Called every frame while flipping, with the live page position.
  // Client: the bottom tabs show on the logo page only; on the news pages they
  // are hidden (Back returns to the logo page and brings them back).
  void _onScroll(double page) {
    final show = page < 0.5; // the logo page (page 0)
    if (show != _showHeader) {
      _showHeader = show;
      widget.onChromeVisibilityChanged?.call(show);
    }
  }

  /// True when the reader is past the logo page (Back then returns to it).
  bool get isPastFirstPage => _currentPage > 0;

  void backToFirstPage() {
    _flipKey.currentState?.jumpToPage(0);
    setState(() => _currentPage = 0);
    _onScroll(0);
  }

  // Total pages in feed
  int _totalPages() => _feedItems.length;

  // Builds one page (a news story, an ad, or a magazine card). Passed to BookPageFlip.
  Widget _buildPage(BuildContext context, int index) {
    if (index >= _feedItems.length) return const SizedBox();

    final item = _feedItems[index];

    // Case 0: the M2M logo cover (first page)
    if (item is _FeedCover) return _FeedCoverPage(onOpenNews: () => _flipKey.currentState?.flipToNext());

    // Case 1: Ad page (4-page auto-sliding carousel)
    if (item is AdvertisementCampaign) {
      return AutoSlidingAdCard(campaign: item);
    }
    if (item is AdvertisementItem) {
      return AutoSlidingAdCard(fallbackAd: item);
    }

    // Case 2: Magazine page
    if (item is Magazine) {
      return _MagazineFeedCard(
        magazine: item,
        selectedLanguage: widget.selectedLanguage,
      );
    }

    // Case 3: News article
    final article = item as NewsArticle;
    final articleKey = article.id.isNotEmpty ? article.id : '${article.title}-$index';

    return HomeNewsStoryCard(
      key: ValueKey(articleKey),
      article: article,
      allArticles: _articles,
      bookmarked: _savedStore.isSaved(article.id),
      onBookmark: () async {
        await _savedStore.toggle(article);
        setState(() {});
      },
      selectedLanguage: widget.selectedLanguage,
      selectedDistrict: widget.selectedDistrict,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Loading spinner
    if (_isLoading) {
      return Container(
        color: const Color(0xFFF8F8F6),
        child: const Center(
          child: CircularProgressIndicator(color: Colors.black54),
        ),
      );
    }

    // Error / empty state with a refresh button
    if (_feedItems.isEmpty) {
      return Container(
        color: const Color(0xFFF8F8F6),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _error ?? 'No stories yet.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 14, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => _loadNews(),
                  child: const Text('REFRESH'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final total = _totalPages();

    return Container(
      color: const Color(0xFFF8F8F6),
      child: Stack(
        children: [
          // Drags are handled by BookPageFlip
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            child: BookPageFlip(
              key: _flipKey,
              itemCount: total,
              itemBuilder: _buildPage,
              onPageScroll: _onScroll,
              onPageChanged: (i) {
                setState(() => _currentPage = i);
                _trackPage(i);
                _maybeLoadMore();
              },
            ),
          ),

          // "New stories" pill when fresh news arrived while the reader was deep in the feed
          if (_hasNewStories)
            Positioned(
              top: MediaQuery.of(context).padding.top + 110,
              left: 0,
              right: 0,
              child: Center(
                child: ActionChip(
                  avatar: const Icon(Icons.arrow_upward_rounded, size: 16, color: Colors.white),
                  label: Text('New stories', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w700)),
                  backgroundColor: Colors.black87,
                  onPressed: () => _loadNews(refresh: true),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================
// SINGLE PAGE STORY VIEW
// One full news page: hero image, title, text, action buttons
// ============================================================

class HomeNewsStoryCard extends StatefulWidget {
  final NewsArticle article;
  final bool bookmarked;
  final VoidCallback onBookmark;
  final String selectedLanguage;
  final String selectedDistrict;
  final List<NewsArticle>? allArticles;
  final bool enableFullStoryTap;
  final double bottomSpace; // room kept for the bottom tabs, when they are showing

  /// Category pages: the whole story is always shown. When it does not fit, the page
  /// scrolls with this controller instead of ending in "…" (see [BookPageFlip.pageScroll]).
  final ScrollController? scroll;

  const HomeNewsStoryCard({
    super.key,
    required this.article,
    required this.bookmarked,
    required this.onBookmark,
    required this.selectedLanguage,
    required this.selectedDistrict,
    this.allArticles,
    this.enableFullStoryTap = false, // client: no Full Story / Read More — the page ends within 10 lines
    this.bottomSpace = 0,
    this.scroll,
  });

  @override
  State<HomeNewsStoryCard> createState() => _HomeNewsStoryCardState();
}

class _HomeNewsStoryCardState extends State<HomeNewsStoryCard> {
  bool _isTranslating = false; // true while a translation is running
  late String _lang; // currently selected reading language
  late String _title, _desc, _body; // text shown on the page (may be translated)

  @override
  void initState() {
    super.initState();
    _lang = widget.selectedLanguage;
    _commentCount = widget.article.commentCount;
    _loadWholeStory();
    // The first time, the news fonts arrive a moment later: fit the text again then.
    NewsFonts.title(NewsPageSpec.headlineSize);
    NewsFonts.body(NewsPageSpec.articleSize);
    GoogleFonts.pendingFonts().then((_) {
      if (mounted) setState(() {});
    }, onError: (_) {});
    // Stories open in the language the reader last chose with the translate
    // button (or as written if they never chose one).
    _initContent();
    ArticleTranslator.readingLanguage.addListener(_applyReadingLanguage);
    if (ArticleTranslator.readingLanguage.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyReadingLanguage());
    }
  }

  @override
  void dispose() {
    ArticleTranslator.readingLanguage.removeListener(_applyReadingLanguage);
    super.dispose();
  }

  /// Shows this story in the reader's chosen language (original text when it
  /// already is in that language).
  void _applyReadingLanguage() {
    if (!mounted) return;
    final l = ArticleTranslator.readingLanguage.value;
    if (ArticleTranslator.isOriginal(l, widget.article.language)) {
      setState(() {
        _lang = l ?? widget.selectedLanguage;
        _isTranslating = false;
        _initContent();
      });
      return;
    }
    _lang = l!;
    _translate(l);
  }

  late int _commentCount;

  String? _wholeBody; // the full text of a long story, once loaded
  bool _wholeFailed = false;

  String get _bodySource =>
      _wholeBody ?? (widget.article.content.isNotEmpty ? widget.article.content : widget.article.bodyPreview);

  /// Lists carry only the first words of an older, long story.
  bool get _bodyIsCut {
    final a = widget.article;
    return _wholeBody == null && a.content.isEmpty && a.bodyWords > RegExp(r'\S+').allMatches(a.bodyPreview).length;
  }

  /// Pages that show the whole story fetch the rest of a long one.
  Future<void> _loadWholeStory() async {
    if (widget.scroll == null || !_bodyIsCut) return;
    final id = widget.article.id;
    final full = await NewsRepository.instance.getArticle(id);
    if (!mounted || id != widget.article.id) return;
    setState(() {
      _wholeFailed = full == null || full.content.isEmpty;
      if (_wholeFailed) return;
      _wholeBody = full!.content;
    });
    if (!_wholeFailed) _applyReadingLanguage(); // shows the full text, translated when the reader chose that
  }

  /// The two texts of a story, without showing the same words twice.
  (String, String) get _storyTexts {
    var desc = _desc.trim();
    var body = _body.trim();
    // Many stories repeat the same words in both boxes: show them once.
    String flat(String t) => t.replaceAll(RegExp(r'\s+'), ' ');
    if (flat(body).contains(flat(desc))) {
      desc = '';
    } else if (widget.article.relatedArticleId == null && flat(desc).contains(flat(body))) {
      body = '';
    }
    return (desc, body);
  }

  TextSpan _storySpan(String desc, String body, TextStyle style) => TextSpan(children: [
        if (desc.isNotEmpty) TextSpan(text: desc, style: style),
        if (desc.isNotEmpty && body.isNotEmpty) TextSpan(text: '\n', style: style),
        if (body.isNotEmpty) ..._bodySpans(body, style),
      ]);

  /// Summary then story text in one style, filling the article box of the drawing.
  Widget _pageText(BoxConstraints box, TextStyle style, TextScaler scaler) {
    final (desc, body) = _storyTexts;
    int linesAt(TextStyle st) => (box.maxHeight / (scaler.scale(st.fontSize!) * st.height!)).floor().clamp(1, 60);
    // A very long story on a short phone gets slightly smaller text instead of being cut off.
    final full = style.fontSize!;
    final plain = [desc, body].where((t) => t.isNotEmpty).join('\n');
    for (final shrink in const [1.0, 0.95, 0.9, 0.85, 0.8, 0.75, 0.7, 0.65]) {
      style = style.copyWith(fontSize: full * shrink);
      final painter = TextPainter(
        text: TextSpan(text: plain, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: linesAt(style),
      )..layout(maxWidth: box.maxWidth);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) break;
    }
    final lines = linesAt(style);
    return Text.rich(
      _storySpan(desc, body, style),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      textScaler: scaler,
    );
  }

  /// Story text spans; the editor's linked word is highlighted and opens the earlier story.
  List<InlineSpan> _bodySpans(String text, TextStyle style) {
    final anchor = widget.article.relatedAnchor?.trim() ?? '';
    final relatedId = widget.article.relatedArticleId;
    final at = anchor.isEmpty ? -1 : text.indexOf(anchor);
    if (relatedId == null || at < 0) return [TextSpan(text: text, style: style)];
    return [
      TextSpan(text: text.substring(0, at), style: style),
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: GestureDetector(
          onTap: () => _openRelated(relatedId),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: const Color(0xFFEDEDED), borderRadius: BorderRadius.circular(5)),
            child: Text(
              anchor,
              style: style.copyWith(decoration: TextDecoration.underline, decorationColor: Colors.black),
            ),
          ),
        ),
      ),
      TextSpan(text: text.substring(at + anchor.length), style: style),
    ];
  }

  Future<void> _openRelated(String id) async {
    final a = await NewsRepository.instance.getArticle(id);
    if (!mounted) return;
    if (a == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The earlier story is no longer available.')));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => NewsStoryPage(article: a, selectedLanguage: widget.selectedLanguage)));
  }

  void _openFullStory() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NewsStoryPage(article: widget.article, selectedLanguage: widget.selectedLanguage),
      ),
    );
  }

  /// Photo, headline and story in one scrolling column: nothing is ever cut off.
  Widget _wholePage(Widget photo, TextStyle headline, double headlineH, double s, TextScaler scaler) {
    final margin = EdgeInsets.symmetric(horizontal: NewsPageSpec.margin * s);
    final (desc, body) = _storyTexts;
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - margin.horizontal;
      double heightOf(String text, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout(maxWidth: width);
        final h = painter.height;
        painter.dispose();
        return h;
      }

      // As on Home, slightly smaller text keeps a story on one page. Longer ones
      // stay at the normal size and scroll.
      final full = NewsFonts.body(NewsPageSpec.articleSize);
      final room = box.maxHeight - NewsPageSpec.photo * s - math.max(headlineH, heightOf(_title, headline)) - 18 * s - 1;
      final plain = [desc, body].where((t) => t.isNotEmpty).join('\n');
      var style = full;
      for (final shrink in const [1.0, 0.95, 0.9, 0.85]) {
        final smaller = full.copyWith(fontSize: full.fontSize! * shrink);
        if (heightOf(plain, smaller) <= room) {
          style = smaller;
          break;
        }
      }

      return _MoreBelow(
        child: SingleChildScrollView(
          controller: widget.scroll,
          physics: const NeverScrollableScrollPhysics(), // BookPageFlip passes the swipes on
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              photo,
              Container(
                constraints: BoxConstraints(minHeight: headlineH),
                padding: margin,
                alignment: Alignment.centerLeft,
                child: Text(_title, textScaler: scaler, style: headline),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(NewsPageSpec.margin * s, 0, NewsPageSpec.margin * s, 18 * s),
                child: const NewsHeadlineLine(),
              ),
              Padding(
                padding: margin,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTimelineBadge(),
                    Text.rich(_storySpan(desc, body, style), textScaler: scaler),
                    if (_bodyIsCut && _wholeFailed)
                      TextButton.icon(
                        onPressed: () {
                          setState(() => _wholeFailed = false);
                          _loadWholeStory();
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Could not load the rest. Tap to try again.'),
                      )
                    else if (_bodyIsCut)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  // Sets the original (untranslated) text
  void _initContent() {
    _title = widget.article.title;
    _desc = widget.article.description;
    _body = _bodySource;
  }

  // Re-initialise when the article or language changes
  @override
  void didUpdateWidget(covariant HomeNewsStoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.article.id != widget.article.id ||
        oldWidget.selectedLanguage != widget.selectedLanguage) {
      _lang = widget.selectedLanguage;
      _commentCount = widget.article.commentCount;
      if (oldWidget.article.id != widget.article.id) {
        _wholeBody = null;
        _wholeFailed = false;
        _loadWholeStory();
      }
      _initContent();
      if (ArticleTranslator.readingLanguage.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _applyReadingLanguage());
      }
    }
  }

  // Translates title, description and body into the target language
  Future<void> _translate(String target) async {
    setState(() => _isTranslating = true);
    try {
      final translatedMap = await ArticleTranslator.translateCached(
        id: widget.article.id,
        title: widget.article.title,
        description: widget.article.description,
        body: _bodySource,
        targetLanguage: target,
      );

      // The reader may have switched language again while this was loading.
      if (!mounted || target != _lang) return;
      setState(() {
        _title = translatedMap['title'] ?? _title;
        _desc = translatedMap['description'] ?? _desc;
        _body = translatedMap['body'] ?? _body;
        _isTranslating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isTranslating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not translate right now. Check your internet and try again.')),
      );
    }
  }

  // Bottom sheet to choose the reading language
  void _showLangPicker() {
    NeatLanguagePickerSheet.show(
      context,
      currentLanguage: _lang,
      onSelected: (l) {
        // Applies to every story, not just this one.
        if (ArticleTranslator.readingLanguage.value == l) {
          _applyReadingLanguage();
        } else {
          ArticleTranslator.readingLanguage.value = l;
        }
      },
    );
  }

  Widget _buildTimelineBadge() {
    return ListenableBuilder(
      listenable: StoryTimelineService.instance,
      builder: (context, _) {
        final timeline = StoryTimelineService.instance.getTimelineForArticle(widget.article.id);
        if (timeline == null || timeline.articleIds.length <= 1) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: InkWell(
            onTap: () {
              StoryTimelineSheet.show(
                context,
                articleId: widget.article.id,
                availableArticles: widget.allArticles ?? const <NewsArticle>[],
                selectedLanguage: _lang,
              );
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
              decoration: BoxDecoration(
                color: AppColors.greenTint,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.green.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.timeline_rounded,
                    size: 13,
                    color: AppColors.green,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Story Timeline (${timeline.articleIds.length} updates)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 8.5,
                    color: AppColors.green,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxW = NewsLayoutConfig.maxWidth(context);

    // Client's drawing (1080 x 1920): photo, headline, article, time/date/name, buttons.
    return LayoutBuilder(builder: (context, page) {
      final pageH = page.maxHeight.isFinite ? page.maxHeight : MediaQuery.of(context).size.height;
      final bottom = widget.bottomSpace + MediaQuery.of(context).padding.bottom;
      final s = NewsPageSpec.scale(math.min(page.maxWidth, maxW), pageH - bottom);
      // Follow the phone's text-size setting, but only a little, so the page still fits.
      final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
      final margin = EdgeInsets.symmetric(horizontal: NewsPageSpec.margin * s);
      final headline = NewsFonts.title(NewsPageSpec.headlineSize);
      // Always room for two headline lines, also on small phones.
      final headlineLineH = scaler.scale(headline.fontSize!) * NewsPageSpec.headlineLine;
      final headlineH = math.max(NewsPageSpec.headline * s, headlineLineH * 2 + 4);
      final headlineLines = (headlineH / headlineLineH).floor().clamp(2, 3);

      // PHOTO / VIDEO with the client's logos along its bottom edge
      final photo = SizedBox(
        height: NewsPageSpec.photo * s,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.article.imageUrl.isEmpty
                ? Container(color: Colors.grey.shade200)
                : AppMediaViewer(
                    url: widget.article.imageUrl,
                    fit: BoxFit.cover,
                    autoPlay: true,
                    looping: true,
                    showControls: true,
                  ),
            Positioned(left: 0, right: 0, bottom: 0, child: IgnorePointer(child: NewsPhotoLogos(scale: s))),
          ],
        ),
      );

      return Center(
        child: Container(
          constraints: BoxConstraints(maxWidth: maxW),
          color: Colors.white,
          padding: EdgeInsets.only(bottom: bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.scroll != null)
                Expanded(child: _wholePage(photo, headline, headlineH, s, scaler))
              else ...[
                photo,

                // HEADLINE
                Container(
                  height: headlineH,
                  padding: margin,
                  alignment: Alignment.centerLeft,
                  child: Text(_title, maxLines: headlineLines, overflow: TextOverflow.ellipsis, textScaler: scaler, style: headline),
                ),

                // Thin line under the headline, as in the earlier design
                Padding(
                  padding: EdgeInsets.fromLTRB(NewsPageSpec.margin * s, 0, NewsPageSpec.margin * s, 18 * s),
                  child: const NewsHeadlineLine(),
                ),

                // ARTICLE (takes any extra height on taller phones)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.enableFullStoryTap ? _openFullStory : null,
                    child: Padding(
                      padding: margin,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildTimelineBadge(),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) => _pageText(box, NewsFonts.body(NewsPageSpec.articleSize), scaler),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],

              // REPORTER NAME · DESIGNATION · DATE, TIME (with a line under it), and the translate button
              Container(
                height: NewsPageSpec.info * s,
                padding: margin,
                child: Row(
                  children: [
                    Expanded(
                      child: NewsByline(article: widget.article, size: 28 * s, textScaler: scaler),
                    ),
                    InkResponse(
                      onTap: _showLangPicker,
                      radius: 20,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: _isTranslating
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.translate_rounded, size: 18, color: Colors.black54),
                      ),
                    ),
                  ],
                ),
              ),

              Padding(padding: margin, child: const NewsHeadlineLine()),

              // LIKE / SHARE / COMMENT / SAVE
              Container(
                height: NewsPageSpec.actions * s,
                padding: margin,
                alignment: Alignment.center,
                child: NewsActionBar(
                  article: widget.article,
                  language: widget.selectedLanguage,
                  commentCount: _commentCount,
                  bookmarked: widget.bookmarked,
                  onBookmark: widget.onBookmark,
                  onShare: () => shareNewsToWhatsApp(widget.article, title: _title, summary: _desc),
                  onComment: () => CommentsSheet.show(
                    context,
                    widget.article,
                    onCountChanged: (n) => setState(() => _commentCount = n),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// Shows a small arrow at the bottom of a page while there is more of the story below.
class _MoreBelow extends StatefulWidget {
  final Widget child;
  const _MoreBelow({required this.child});

  @override
  State<_MoreBelow> createState() => _MoreBelowState();
}

class _MoreBelowState extends State<_MoreBelow> {
  bool _more = false;

  bool _update(ScrollMetrics m) {
    final more = m.extentAfter > 4;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _update(n.metrics),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_more)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 44,
                    alignment: Alignment.bottomCenter,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.white.withValues(alpha: 0), Colors.white],
                      ),
                    ),
                    child: const Icon(Icons.keyboard_double_arrow_down_rounded, size: 22, color: AppColors.green),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// MAGAZINE FEED CARD
// Spawns randomly between news articles with PDF read & actions
// ============================================================

/// Marks the cover page at the start of the feed.
class _FeedCover {
  const _FeedCover();
}

/// Page 1 of the feed: the M2M logo; the reader swipes up for the news.
class _FeedCoverPage extends StatelessWidget {
  final VoidCallback onOpenNews;
  const _FeedCoverPage({required this.onOpenNews});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            Image.asset('assets/public/images/brand/m2m_cover_logo.png', width: width * 0.8, fit: BoxFit.contain),
            const Spacer(flex: 3),
            SwipeUpButton(onTap: onOpenNews),
            const SizedBox(height: 90), // clear of the bottom tabs
          ],
        ),
      ),
    );
  }
}

class _MagazineFeedCard extends StatefulWidget {
  final Magazine magazine;
  final String selectedLanguage;

  const _MagazineFeedCard({
    required this.magazine,
    required this.selectedLanguage,
  });

  @override
  State<_MagazineFeedCard> createState() => _MagazineFeedCardState();
}

class _MagazineFeedCardState extends State<_MagazineFeedCard> {
  final MagazineStore _store = MagazineStore.instance;

  void _openReader() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, _, _) => MagazineReaderPage(magazine: widget.magazine),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.05),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _share() {
    SharePlus.instance.share(
      ShareParams(
        text: 'Read "${widget.magazine.title}" on Minute 2 Minute (M2M)!\n${widget.magazine.pdfUrl}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLiked = _store.isLiked(widget.magazine.id);
    final isSaved = _store.isSaved(widget.magazine.id);
    final screenHeight = MediaQuery.of(context).size.height;
    final isSmallScreen = screenHeight < 680;

    return Container(
      color: AppColors.greenDeep,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: isSmallScreen ? 10 : 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top magazine label pill (clear of the menu and profile buttons)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 4),
                child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_stories, size: 13, color: Colors.black),
                        SizedBox(width: 5),
                        Text(
                          'SPECIAL MAGAZINE',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      widget.magazine.category.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              ),

              SizedBox(height: isSmallScreen ? 10 : 16),

              // Interactive Magazine cover hero
              Expanded(
                child: Center(
                  child: GestureDetector(
                    onTap: _openReader,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 340),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.6),
                            blurRadius: 30,
                            offset: const Offset(0, 15),
                          ),
                          BoxShadow(
                            color: AppColors.yellow.withValues(alpha: 0.12),
                            blurRadius: 40,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CachedNetworkImage(
                              imageUrl: widget.magazine.coverImageUrl,
                              fit: BoxFit.cover,
                              errorWidget: (_, _, _) => Container(
                                color: const Color(0xFF22262F),
                                child: const Center(
                                  child: Icon(Icons.picture_as_pdf_rounded,
                                      size: 54, color: Colors.white38),
                                ),
                              ),
                            ),
                            // Gradient overlay
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.2),
                                    Colors.black.withValues(alpha: 0.85),
                                  ],
                                  stops: const [0.4, 0.7, 1.0],
                                ),
                              ),
                            ),
                            // Bottom tap badge
                            Positioned(
                              bottom: 12,
                              left: 14,
                              right: 14,
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.menu_book_rounded,
                                            size: 13, color: Colors.black),
                                        SizedBox(width: 5),
                                        Text(
                                          'TAP TO READ PDF',
                                          style: TextStyle(
                                            color: Colors.black,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              SizedBox(height: isSmallScreen ? 10 : 16),

              // Title & Issue
              Text(
                widget.magazine.issue.toUpperCase(),
                style: const TextStyle(
                  color: AppColors.yellow,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.magazine.title,
                style: GoogleFonts.playfairDisplay(
                  color: Colors.white,
                  fontSize: isSmallScreen ? 18 : 22,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                widget.magazine.subtitle,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: isSmallScreen ? 11.5 : 13,
                  height: 1.35,
                ),
                maxLines: isSmallScreen ? 1 : 2,
                overflow: TextOverflow.ellipsis,
              ),

              SizedBox(height: isSmallScreen ? 10 : 16),

              // Bottom action bar: Read PDF button, Like, Bookmark, Share
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        padding: EdgeInsets.symmetric(vertical: isSmallScreen ? 10 : 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _openReader,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text(
                        'Read Magazine',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Like
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: IconButton(
                      tooltip: 'Like',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        color: isLiked ? AppColors.error : Colors.white,
                        size: 20,
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        _store.toggleLike(widget.magazine.id);
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Bookmark
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: IconButton(
                      tooltip: 'Bookmark',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                        color: isSaved ? AppColors.yellow : Colors.white,
                        size: 20,
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        _store.toggleSave(widget.magazine.id);
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Share
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: IconButton(
                      tooltip: 'Share',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.share_outlined, color: Colors.white, size: 20),
                      onPressed: _share,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}
