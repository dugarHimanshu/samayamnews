// widgets/news/news_brand.dart
//
// The client's page sizes, the logos on news photos, and the one font every
// news page uses, so all stories look alike.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:news_app/utils/app_colors.dart';

import '../../models/news_article.dart';

/// The client's page drawing: every size is given on a 1080 x 1920 page.
/// Multiply by [scale] to get the size on the reader's phone. On taller phones
/// the extra height goes to the article text.
class NewsPageSpec {
  NewsPageSpec._();

  static const double width = 1080;
  static const double height = 1920;

  static const double photo = 1000; // client: 7.5 cm (1 cm = 133.3)
  static const double headline = 190;
  static const double info = 75; // reporter name, designation, date and time
  static const double actions = 145; // like, share…
  static const double margin = 40;

  // Client: Ramabhadra 22 pt headline, Noto Serif Telugu regular 18 pt story. These are sizes
  // on the phone itself, so they are not multiplied by [scale].
  static const double headlineSize = 22, headlineLine = 1.5;
  static const double articleSize = 18, articleLine = 1.5;

  static double scale(double pageWidth, double pageHeight) => math.min(pageWidth / width, pageHeight / height);
}

/// Same typeface on every news page (Home, Categories, full story).
class NewsFonts {
  NewsFonts._();

  // Ramabhadra comes in one weight only, which is already bold.

  static TextStyle title(double size, {double height = NewsPageSpec.headlineLine, Color color = AppColors.headline}) =>
      GoogleFonts.ramabhadra(fontSize: size, fontWeight: FontWeight.w400, height: height, color: color);

  static TextStyle body(double size, {double height = NewsPageSpec.articleLine, Color color = AppColors.article, FontWeight weight = FontWeight.w400}) =>
      GoogleFonts.notoSerifTelugu(fontSize: size, fontWeight: weight, height: height, color: color);
}

/// The thin line between the headline and the story text.
class NewsHeadlineLine extends StatelessWidget {
  const NewsHeadlineLine({super.key});

  @override
  Widget build(BuildContext context) => Divider(color: Colors.black.withValues(alpha: 0.35), thickness: 1, height: 1);
}

/// Client's order on one line: reporter name · designation · date, time.
/// A long name makes the whole line slightly smaller, so nothing is cut off.
class NewsByline extends StatelessWidget {
  final NewsArticle article;
  final double size;
  final TextScaler? textScaler;
  const NewsByline({super.key, required this.article, required this.size, this.textScaler});

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          article.byline,
          maxLines: 1,
          textScaler: textScaler,
          style: NewsFonts.body(size, color: AppColors.headline, weight: FontWeight.w600),
        ),
      );
}

/// The two logos along the bottom of a news photo, both the same size:
/// M2M "Minute 2 Minute" on the left, Samayam on the right.
class NewsPhotoLogos extends StatelessWidget {
  final double scale;
  const NewsPhotoLogos({super.key, required this.scale});

  static const double logoHeight = 87, logoWidth = 340; // client: a little larger, both the same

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
