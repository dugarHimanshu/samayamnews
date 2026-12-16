// widgets/news/news_brand.dart
//
// Client branding on news photos (small M2M tag bottom-left, small Samayam badge
// bottom-right) and the one font every news page uses, so all stories look alike.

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

/// Small M2M tag flush in the photo's bottom-left corner:
/// the M2M mark (no underline) and "Minute to Minute short news".
class M2MCornerTag extends StatelessWidget {
  final double height;
  const M2MCornerTag({super.key, this.height = 24});

  @override
  Widget build(BuildContext context) {
    final h = height;
    return Container(
      height: h,
      padding: EdgeInsets.fromLTRB(h * 0.12, h * 0.12, h * 0.3, h * 0.12),
      decoration: BoxDecoration(
        color: const Color(0xFF3A3A3A).withValues(alpha: 0.88),
        borderRadius: BorderRadius.only(topRight: Radius.circular(h * 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: h * 0.14),
            decoration: BoxDecoration(
              color: const Color(0xFF2E8459),
              border: Border.all(color: const Color(0xFFFFC94A), width: h * 0.06),
              borderRadius: BorderRadius.circular(h * 0.08),
            ),
            child: Text(
              'M2M',
              style: GoogleFonts.fredoka(fontSize: h * 0.46, fontWeight: FontWeight.w700, color: Colors.white, height: 1),
            ),
          ),
          SizedBox(width: h * 0.22),
          Text(
            'Minute to Minute\nshort news',
            style: GoogleFonts.inter(fontSize: h * 0.29, fontWeight: FontWeight.w700, color: Colors.white, height: 1.15),
          ),
        ],
      ),
    );
  }
}

/// Small Samayam logo on a white card, bottom-right of the photo.
class SamayamBadge extends StatelessWidget {
  final double width;
  const SamayamBadge({super.key, this.width = 70});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Image.asset('assets/public/images/brand/samayam_wide.jpg', fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
    );
  }
}
