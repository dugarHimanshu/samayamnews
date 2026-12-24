import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:news_app/utils/app_colors.dart';

/// Client's limits for a story, the same for everyone who posts or edits news.
/// Every character counts (letters, vowel signs, spaces), as in Word.
const int kHeadlineMaxLength = 70;
const int kDescriptionMaxLength = 400;

/// Set on the app's MaterialApp, so the "too long" message shows above any page,
/// sheet or dialog.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Refuses typing or pasting that would take the text over the limit: nothing is
/// added, and a message says why. Text that was already too long (older stories)
/// can still be shortened.
class TextLimit extends TextInputFormatter {
  final int maxChars;
  final int? maxWords;

  const TextLimit(this.maxChars, {this.maxWords});

  static int words(String text) => RegExp(r'\S+').allMatches(text).length;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final chars = newValue.text.length;
    if (chars <= oldValue.text.length) return newValue; // deleting, or only moving the cursor
    if (chars > maxChars) {
      LimitNotice.show('Too long: this would be $chars characters. The limit is $maxChars.');
      return oldValue;
    }
    final limit = maxWords;
    if (limit != null) {
      final count = words(newValue.text);
      if (count > limit && count > words(oldValue.text)) {
        LimitNotice.show('Too long: this would be $count words. The limit is $limit.');
        return oldValue;
      }
    }
    return newValue;
  }
}

/// "123/400" under a text box; red when an older text is over the limit.
class LimitCounter extends StatelessWidget {
  final TextEditingController controller;
  final int max;
  const LimitCounter(this.controller, this.max, {super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (_, value, _) => Text(
          '${value.text.length}/$max',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: value.text.length >= max ? AppColors.error : Colors.black54,
          ),
        ),
      );
}

/// Short message at the top of the screen, clear of the keyboard.
class LimitNotice {
  LimitNotice._();

  static OverlayEntry? _entry;
  static Timer? _timer;

  static void show(String message) {
    final overlay = appNavigatorKey.currentState?.overlay;
    if (overlay == null) return;
    hide();
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.paddingOf(context).top + 12,
        left: 16,
        right: 16,
        child: IgnorePointer(
          child: Material(
            color: AppColors.error,
            elevation: 6,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Icon(Icons.block_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(message, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    _timer = Timer(const Duration(seconds: 3), hide);
  }

  static void hide() {
    _timer?.cancel();
    _entry?.remove();
    _entry = null;
  }
}
