import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pages of the M2M website that the app opens.
class WebLinks {
  WebLinks._();
  static const privacy = 'https://minute2minute.in/privacy.html';
  static const terms = 'https://minute2minute.in/terms.html';
}

Future<void> openWebLink(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  messenger?.showSnackBar(SnackBar(content: Text('Could not open $url')));
}

/// "By continuing, you agree to our Terms & Privacy Policy." with both names opening the website.
class TermsNote extends StatefulWidget {
  const TermsNote({super.key});

  @override
  State<TermsNote> createState() => _TermsNoteState();
}

class _TermsNoteState extends State<TermsNote> {
  late final _terms = TapGestureRecognizer()..onTap = () => openWebLink(context, WebLinks.terms);
  late final _privacy = TapGestureRecognizer()..onTap = () => openWebLink(context, WebLinks.privacy);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const link = TextStyle(color: Color(0xFF424242), decoration: TextDecoration.underline);
    return Text.rich(
      TextSpan(children: [
        const TextSpan(text: 'By continuing, you agree to our '),
        TextSpan(text: 'Terms', style: link, recognizer: _terms),
        const TextSpan(text: ' & '),
        TextSpan(text: 'Privacy Policy', style: link, recognizer: _privacy),
        const TextSpan(text: '.'),
      ]),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 11.5, height: 1.6, color: Color(0xFF757575)),
    );
  }
}
