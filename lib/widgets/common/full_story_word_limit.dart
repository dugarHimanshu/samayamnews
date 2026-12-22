import 'package:news_app/utils/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Maximum word count of a story's description (the server enforces the same limit).
const int kFullStoryMaxWords = 80;

/// Counts whitespace-separated words in [text].
int countWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).length;
}

/// Stories have one text, the description. Older stories may also carry a separate
/// full story: this joins both without repeating the same words, as readers see them.
String mergeStoryText(String description, String body) {
  String flat(String t) => t.replaceAll(RegExp(r'\s+'), ' ').trim();
  final d = description.trim(), b = body.trim();
  if (flat(b).contains(flat(d))) return b;
  if (flat(d).contains(flat(b))) return d;
  return '$d\n$b';
}

/// Prevents adding words beyond [maxWords] while still allowing edits/deletions
/// when existing text already exceeds the limit.
class WordLimitInputFormatter extends TextInputFormatter {
  final int maxWords;

  const WordLimitInputFormatter({this.maxWords = kFullStoryMaxWords});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final newWords = countWords(newValue.text);
    if (newWords <= maxWords) return newValue;

    final oldWords = countWords(oldValue.text);
    // Allow edits that reduce or keep the word count when editing legacy text.
    if (newWords <= oldWords && newValue.text.length <= oldValue.text.length) {
      return newValue;
    }

    // If the old text was within the limit and a paste pushed it over, trim to maxWords.
    if (oldWords < maxWords) {
      final matches = RegExp(r'\S+').allMatches(newValue.text).toList();
      if (matches.length > maxWords) {
        final cutoff = matches[maxWords - 1].end;
        final trimmed = newValue.text.substring(0, cutoff);
        return TextEditingValue(
          text: trimmed,
          selection: TextSelection.collapsed(offset: trimmed.length),
        );
      }
    }

    return oldValue;
  }
}

/// Editor "Description" field with a live word counter and 80-word cap.
class StoryDescriptionField extends StatelessWidget {
  final TextEditingController controller;
  final int maxWords;
  final int maxLines;

  const StoryDescriptionField({
    super.key,
    required this.controller,
    this.maxWords = kFullStoryMaxWords,
    this.maxLines = 7,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final words = countWords(value.text);
          final overLimit = words > maxWords;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                maxLines: maxLines,
                inputFormatters: [WordLimitInputFormatter(maxWords: maxWords)],
                style: const TextStyle(fontSize: 14, color: Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Description',
                  labelStyle: const TextStyle(color: Colors.black54, fontSize: 13),
                  filled: true,
                  fillColor: Colors.white,
                  hoverColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Colors.black87, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    overLimit
                        ? 'Exceeds $maxWords-word limit — please shorten'
                        : 'Keep the description concise (up to $maxWords words)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: overLimit ? AppColors.error : Colors.black45,
                      fontWeight: overLimit ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  Text(
                    '$words / $maxWords words',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: overLimit
                          ? AppColors.error
                          : (words >= maxWords ? AppColors.gold : Colors.black54),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
