import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Shows an advertiser's artwork over the whole page without cutting it.
///
/// Artwork is made for a 1080 x 1920 page, but most phones are taller. A plain
/// "cover" fit would cut the words off at the sides, so the picture is enlarged a
/// little and then stretched to reach every edge. Artwork on a plain background
/// (such as white) keeps its shape: its background simply carries on to the edges.
class FullPageArtwork extends StatefulWidget {
  final String url;
  const FullPageArtwork({super.key, required this.url});

  @override
  State<FullPageArtwork> createState() => _FullPageArtworkState();
}

class _FullPageArtworkState extends State<FullPageArtwork> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (info, _) {
      _show(info);
    },
    onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    },
  );
  ImageInfo? _info;
  bool _failed = false;
  Color? _plainTop, _plainBottom; // set when the artwork's edges are one plain colour

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant FullPageArtwork old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _resolve();
  }

  void _resolve() {
    final stream = CachedNetworkImageProvider(widget.url).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _failed = false;
    _stream = stream..addListener(_listener);
  }

  Future<void> _show(ImageInfo info) async {
    final top = await _plainColour(info.image, 3);
    final bottom = await _plainColour(info.image, info.image.height - 4);
    if (!mounted) return info.dispose();
    setState(() {
      _info?.dispose();
      _info = info;
      _plainTop = top;
      _plainBottom = bottom;
    });
  }

  /// The colour of one row of the picture, or null when the row is not one plain colour.
  static Future<Color?> _plainColour(ui.Image image, int row) async {
    const n = 64;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTWH(0, row.toDouble(), image.width.toDouble(), 1),
      const Rect.fromLTWH(0, 0, n * 1.0, 1),
      Paint(),
    );
    final picture = recorder.endRecording();
    final strip = await picture.toImage(n, 1);
    picture.dispose();
    final data = await strip.toByteData();
    strip.dispose();
    if (data == null) return null;
    for (var i = 4; i < n * 4; i++) {
      if ((data.getUint8(i) - data.getUint8(i % 4)).abs() > 12) return null;
    }
    return Color.fromARGB(255, data.getUint8(0), data.getUint8(1), data.getUint8(2));
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _info?.image;
    if (image != null) return CustomPaint(painter: _ArtworkPainter(image, _plainTop, _plainBottom), size: Size.infinite);
    return ColoredBox(
      color: Colors.white,
      child: Center(
        child: _failed ? const Icon(Icons.campaign_outlined, size: 48, color: Colors.black26) : const CircularProgressIndicator(),
      ),
    );
  }
}

class _ArtworkPainter extends CustomPainter {
  final ui.Image image;
  final Color? plainTop, plainBottom;
  _ArtworkPainter(this.image, this.plainTop, this.plainBottom);

  static const _maxZoom = 1.05; // the most that is trimmed off the sides is about 2.5% each

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    canvas.clipRect(page);
    final iw = image.width.toDouble(), ih = image.height.toDouble();
    final fit = math.min(size.width / iw, size.height / ih);
    final cover = math.max(size.width / iw, size.height / ih);
    final scale = math.min(cover, fit * _maxZoom);
    final whole = Rect.fromCenter(center: page.center, width: iw * scale, height: ih * scale);
    final plain = plainTop != null && plainBottom != null && whole.top > 0;

    if (plain) {
      canvas.drawRect(Rect.fromLTRB(0, 0, size.width, page.center.dy), Paint()..color = plainTop!);
      canvas.drawRect(Rect.fromLTRB(0, page.center.dy, size.width, size.height), Paint()..color = plainBottom!);
    }
    // Pictures reach every edge of the page.
    final dst = plain ? whole : whole.expandToInclude(page);
    canvas.drawImageRect(image, Rect.fromLTWH(0, 0, iw, ih), dst, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_ArtworkPainter old) => old.image != image || old.plainTop != plainTop || old.plainBottom != plainBottom;
}
