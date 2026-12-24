import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:news_app/utils/app_colors.dart';

/// "Swipe up for news" button on the logo page. It keeps moving up and down so
/// readers notice it; a tap opens the news too.
class SwipeUpButton extends StatefulWidget {
  final VoidCallback onTap;
  const SwipeUpButton({super.key, required this.onTap});

  @override
  State<SwipeUpButton> createState() => _SwipeUpButtonState();
}

class _SwipeUpButtonState extends State<SwipeUpButton> with SingleTickerProviderStateMixin {
  static const double _travel = 16; // how far the button moves up

  late final AnimationController _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))..repeat(reverse: true);
  late final Animation<double> _curve = CurvedAnimation(parent: _move, curve: Curves.easeInOut);

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(top: _travel),
        child: AnimatedBuilder(
          animation: _curve,
          builder: (_, child) => Transform.translate(offset: Offset(0, -_travel * _curve.value), child: child),
          child: Material(
            color: AppColors.green,
            elevation: 4,
            shadowColor: AppColors.green.withValues(alpha: 0.5),
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 9, 20, 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.keyboard_double_arrow_up_rounded, size: 24, color: AppColors.yellow),
                    const SizedBox(width: 6),
                    Text('Swipe up for news', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
