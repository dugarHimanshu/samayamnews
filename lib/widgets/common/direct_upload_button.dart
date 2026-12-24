import 'package:flutter/material.dart';
import 'package:news_app/utils/app_colors.dart';

import '../../screens/contributor/news_submission_form.dart';

/// The big "Direct Upload" button at the top of the Editor Desk and the Admin Console.
class DirectUploadButton extends StatelessWidget {
  final VoidCallback onPublished;
  const DirectUploadButton({super.key, required this.onPublished});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.green,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () async {
          final published = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => const NewsSubmissionForm(directPublish: true)),
          );
          if (published == true) onPublished();
        },
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Icon(Icons.add_circle_rounded, color: AppColors.yellow, size: 34),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Direct Upload', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('Publish news now, no approval needed', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
