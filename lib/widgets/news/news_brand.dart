// widgets/news/news_brand.dart
//
// The client's page sizes, the logos on news photos, and the one font every
// news page uses, so all stories look alike.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:news_app/utils/app_colors.dart';

/// The client's page drawing: every size is given on a 1080 x 1920 page.
/// Multiply by [scale] to get the size on the reader's phone. On taller phones
/// the extra height goes to the article text.
class NewsPageSpec {
  NewsPageSpec._();

  static const double width = 1080;
  static const double height = 1920;

  static const double photo = 867; // client: 6 cm -> 6.5 cm (was 800)
  static const double headline = 190;
  static const double info = 75; // time, date and reporter name
  static const double actions = 145; // like, share…
  static const double margin = 40;

  static const double headlineSize = 42, headlineLine = 1.15;
  static const double articleSize = 34, articleLine = 1.4;

  static double scale(double pageWidth, double pageHeight) => math.min(pageWidth / width, pageHeight / height);
}

/// Same typeface on every news page (Home, Categories, full story).
class NewsFonts {
  NewsFonts._();

  static TextStyle title(double size, {double height = NewsPageSpec.headlineLine, Color color = AppColors.headline}) =>
      GoogleFonts.notoSansTelugu(fontSize: size, fontWeight: FontWeight.w700, height: height, color: color);

  static TextStyle body(double size, {double height = NewsPageSpec.articleLine, Color color = AppColors.article}) =>
      GoogleFonts.notoSansTelugu(fontSize: size, fontWeight: FontWeight.w500, height: height, color: color);
}

/// The two logos along the bottom of a news photo, both the same size:
/// M2M "Minute 2 Minute" on the left, Samayam on the right.
class NewsPhotoLogos extends StatelessWidget {
  final double scale;
  const NewsPhotoLogos({super.key, required this.scale});

  static const double logoWidth = 270, logoHeight = 69;

  static const _dir = 'assets/public/images/brand';

  @override
  Widget build(BuildContext context) {
    Widget logo(String file, double w, double h) => Image.asset(
          '$_dir/$file',
          width: w * scale,
          height: h * scale,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20 * scale, vertical: 16 * scale),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          logo('m2m_photo_logo.png', logoWidth, logoHeight), // box and words on one green strip
          const Spacer(),
          logo('samayam_photo_logo.png', logoWidth, logoHeight),
        ],
      ),
    );
  }
}
