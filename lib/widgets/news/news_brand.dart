// widgets/news/news_brand.dart
//
// Client branding on news photos (M2M banner bottom-left, Samayam badge
// bottom-right, both the same height) and the one font every news page uses, so all stories look alike.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// News photo height as a share of the page: 6 cm on the client's phone
/// (it was 45% = 6.5 cm).
const double kNewsPhotoFraction = 0.415;

/// Same typeface on every news page (Home, Categories, full story).
class NewsFonts {
  NewsFonts._();

  static TextStyle title(double size, {Color color = Colors.black}) =>
      GoogleFonts.notoSansTelugu(fontSize: size, fontWeight: FontWeight.w800, height: 1.3, color: color);

  static TextStyle body(double size, {double height = 1.55, Color color = const Color(0xFF222222)}) =>
      GoogleFonts.notoSansTelugu(fontSize: size, fontWeight: FontWeight.w500, height: height, color: color);
}

/// Both photo logos are exactly this tall, so they look the same size.
const double kNewsLogoHeight = 26;

/// The client's M2M banner (M2M box + "MINUTE 2 MINUTE"), bottom-left of the photo.
class M2MCornerTag extends StatelessWidget {
  final double height;
  const M2MCornerTag({super.key, this.height = kNewsLogoHeight});

  @override
  Widget build(BuildContext context) => _LogoCard(
        height: height,
        padding: 0,
        asset: 'assets/public/images/brand/m2m_banner.png',
      );
}

/// Small Samayam logo on a white card, bottom-right of the photo; same height as the M2M banner.
class SamayamBadge extends StatelessWidget {
  final double height;
  const SamayamBadge({super.key, this.height = kNewsLogoHeight});

  @override
  Widget build(BuildContext context) => _LogoCard(
        height: height,
        padding: 1.5,
        color: Colors.white,
        asset: 'assets/public/images/brand/samayam_wide.jpg',
      );
}

class _LogoCard extends StatelessWidget {
  final double height;
  final double padding;
  final Color? color;
  final String asset;
  const _LogoCard({required this.height, required this.padding, required this.asset, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.all(padding),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Image.asset(asset, height: height - padding * 2, fit: BoxFit.fitHeight, errorBuilder: (_, _, _) => const SizedBox.shrink()),
    );
  }
}
