import 'package:flutter/material.dart';

/// Bright colours for the menu, settings, tabs and action buttons (client: "colourful").
class Vivid {
  Vivid._();

  static const Color red = Color(0xFFE53935);
  static const Color pink = Color(0xFFD81B60);
  static const Color purple = Color(0xFF8E24AA);
  static const Color indigo = Color(0xFF3949AB);
  static const Color blue = Color(0xFF1E88E5);
  static const Color teal = Color(0xFF00897B);
  static const Color green = Color(0xFF2B8458);
  static const Color orange = Color(0xFFF4511E);
  static const Color amber = Color(0xFFF59E0B);
  static const Color brown = Color(0xFF6D4C41);
}

/// White icon on a coloured rounded square.
class ColorIconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const ColorIconTile({super.key, required this.icon, required this.color, this.size = 42});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.22)!, color],
          ),
          borderRadius: BorderRadius.circular(size * 0.31),
        ),
        child: Icon(icon, size: size * 0.52, color: Colors.white),
      );
}
