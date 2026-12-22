import 'package:flutter/material.dart';

/// The app's colours, all taken from the M2M logo on the first page:
/// its green (#2B8458) and its yellow (#FEC74C), plus lighter and darker
/// shades of the same two. Use these instead of writing new colours.
class AppColors {
  AppColors._();

  // Green family (main colour: buttons, selected items, links)
  static const Color green = Color(0xFF2B8458);
  static const Color greenDark = Color(0xFF1F6342);
  static const Color greenDeep = Color(0xFF143F2A);
  static const Color greenMid = Color(0xFF6FB08F);
  static const Color greenSoft = Color(0xFFCBE4D6);
  static const Color greenTint = Color(0xFFEAF4EE);

  // Yellow family (accent: highlights, badges)
  static const Color yellow = Color(0xFFFEC74C);
  static const Color gold = Color(0xFF9A6B00); // yellow dark enough to read on white
  static const Color yellowSoft = Color(0xFFFBE2A4);
  static const Color yellowTint = Color(0xFFFFF6E0);

  // Errors and delete only
  static const Color error = Color(0xFFC62828);
  static const Color errorSoft = Color(0xFFF2B8B8);
  static const Color errorTint = Color(0xFFFDECEC);

  // News text (client's drawing)
  static const Color headline = Color(0xFF555555);
  static const Color article = Color(0xFF666666);
}
