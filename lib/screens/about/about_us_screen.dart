import 'package:news_app/utils/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/app_strings.dart';

class _AboutTopic {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final List<_AboutSection> sections;
  final List<_CopyableInfo> copyableItems;

  const _AboutTopic({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.sections,
    this.copyableItems = const [],
  });
}

class _AboutSection {
  final String heading;
  final String body;

  const _AboutSection({required this.heading, required this.body});
}

class _CopyableInfo {
  final IconData icon;
  final String label;
  final String value;

  const _CopyableInfo({
    required this.icon,
    required this.label,
    required this.value,
  });
}

const List<_AboutTopic> _topics = [
  _AboutTopic(
    id: 'about_us',
    title: 'About Us',
    subtitle: 'Who we are, our mission & editorial standards',
    icon: Icons.info_outline_rounded,
    accent: AppColors.green,
    sections: [
      _AboutSection(
        heading: 'Our Mission',
        body:
            'Minute 2 Minute (M2M) is an independent regional and national digital news platform committed to delivering fast, verified, and accessible journalism in English, Hindi, and Telugu. We bring hyper-local stories from districts, mandals, and villages alongside national and global developments.',
      ),
      _AboutSection(
        heading: 'What We Cover',
        body:
            'From breaking headlines, civic updates, and weather alerts to short-form video reels, community wishes, and digital magazines, our newsroom curates stories that matter to everyday readers.',
      ),
      _AboutSection(
        heading: 'Editorial Integrity',
        body:
            'Every report submitted by our staff journalists and registered community reporters undergoes editorial review for accuracy, fairness, and source verification before publication. Corrections and clarifications are issued promptly whenever needed.',
      ),
    ],
  ),
  _AboutTopic(
    id: 'terms',
    title: 'Terms & Conditions',
    subtitle: 'Sreeja Sree Publication · rules for using the app',
    icon: Icons.gavel_rounded,
    accent: AppColors.gold,
    sections: [
      _AboutSection(
        heading: '1. Acceptance of Terms',
        body:
            'These Terms & Conditions are issued by Sreeja Sree Publication (శ్రీజశ్రీ పబ్లికేషన్), the publisher of the Telugu daily Vekuva Samayam and Minute 2 Minute Short News (M2M). By accessing or using the M2M mobile application, website, or related services, you agree to be bound by these Terms & Conditions. If you do not agree with any part of these terms, please discontinue use of the app.',
      ),
      _AboutSection(
        heading: '2. User Accounts & Submissions',
        body:
            'Readers may browse news as guests or sign in to comment, bookmark stories, and submit community content. Registered reporters and contributors are solely responsible for ensuring that submitted text, photos, and videos are original, lawful, and factually accurate.',
      ),
      _AboutSection(
        heading: '3. Acceptable Use',
        body:
            'You agree not to misuse the platform by posting defamatory, hateful, misleading, or infringing content, attempting unauthorized access to backend systems, or scraping content for commercial redistribution without written permission from Sreeja Sree Publication.',
      ),
      _AboutSection(
        heading: '4. Content & Service Updates',
        body:
            'Sreeja Sree Publication reserves the right to modify, suspend, or remove any feature or user-submitted content that violates editorial guidelines or applicable law, and to update these terms periodically.',
      ),
    ],
  ),
  _AboutTopic(
    id: 'privacy',
    title: 'Privacy Policy',
    subtitle: 'How we collect, use, and protect your data',
    icon: Icons.privacy_tip_outlined,
    accent: AppColors.green,
    sections: [
      _AboutSection(
        heading: '1. Information We Collect',
        body:
            'We collect only the information needed to provide a personalized news experience: your selected language, state, and district preferences; saved bookmarks; and, if you choose to sign in, your name, email address or phone number, and any reporter registration details you submit.',
      ),
      _AboutSection(
        heading: '2. How We Use Your Data',
        body:
            'Your preferences are used to deliver relevant regional news, headlines, and notifications. Account information is used solely for authentication, moderation of comments or story submissions, and essential service communications.',
      ),
      _AboutSection(
        heading: '3. Data Sharing & Security',
        body:
            'We do not sell your personal information to third parties. Data is transmitted over encrypted HTTPS connections and stored securely with role-based access controls.',
      ),
      _AboutSection(
        heading: '4. Your Rights & Account Deletion',
        body:
            'You can update your language or location preferences at any time, or permanently delete your account and associated personal data from the Settings screen inside the app.',
      ),
    ],
  ),
  _AboutTopic(
    id: 'contact',
    title: 'Contact Us',
    subtitle: 'Editorial desk, reader support & advertising',
    icon: Icons.support_agent_rounded,
    accent: AppColors.gold,
    sections: [
      _AboutSection(
        heading: 'Editorial & News Desk',
        body:
            'Have a news tip, press release, or correction request? Reach out to our editorial team with details, location, and supporting media. Our desk reviews reader tips daily.',
      ),
      _AboutSection(
        heading: 'Reader Support & Feedback',
        body:
            'For app assistance, account inquiries, reporter registration status, or technical feedback, contact our support team. Support hours are Monday to Saturday, 9:30 AM to 6:30 PM IST.',
      ),
      _AboutSection(
        heading: 'Advertising & Partnerships',
        body:
            'To run regional banner campaigns, sponsored stories, or community wishes in the app, connect with our commercial partnerships desk.',
      ),
    ],
    copyableItems: [
      _CopyableInfo(
        icon: Icons.email_outlined,
        label: 'Editorial Desk',
        value: 'sreejasreepublication@gmail.com',
      ),
      _CopyableInfo(
        icon: Icons.support_outlined,
        label: 'Reader Support',
        value: 'sreejasreepublication@gmail.com',
      ),
      _CopyableInfo(
        icon: Icons.campaign_outlined,
        label: 'Advertising',
        value: 'sreejasreepublication@gmail.com',
      ),
      _CopyableInfo(
        icon: Icons.phone_outlined,
        label: 'Phone',
        value: '9642113695',
      ),
    ],
  ),
  _AboutTopic(
    id: 'office',
    title: 'Office Address',
    subtitle: 'Headquarters & regional newsroom location',
    icon: Icons.location_city_rounded,
    accent: AppColors.green,
    sections: [
      _AboutSection(
        heading: 'Registered Head Office',
        body:
            'Minute2Minute Short News (M2M)\nSreeja Sree Publication\nH. No. 8-6-210/11/6/1, Padmavathi Colony,\nAyyappa Temple Road,\nMahabubnagar – 509001, Telangana, India.\nCell: 96421 13695, 98489 97085',
      ),
      _AboutSection(
        heading: 'Working Hours',
        body:
            'Newsroom Operations: 24x7 Digital Desk\nAdministrative & Visitor Hours: Monday to Saturday, 10:00 AM – 6:00 PM IST (closed on public holidays).',
      ),
    ],
    copyableItems: [
      _CopyableInfo(icon: Icons.phone_outlined, label: 'Cell', value: '9642113695'),
      _CopyableInfo(icon: Icons.phone_outlined, label: 'Cell', value: '9848997085'),
      _CopyableInfo(
        icon: Icons.place_outlined,
        label: 'Full Address',
        value:
            'Minute2Minute Short News (M2M), Sreeja Sree Publication, H. No. 8-6-210/11/6/1, Padmavathi Colony, Ayyappa Temple Road, Mahabubnagar – 509001, Telangana, India',
      ),
    ],
  ),
  _AboutTopic(
    id: 'copyright',
    title: 'Copyright Information',
    subtitle: 'Ownership, licensing & takedown policy',
    icon: Icons.copyright_rounded,
    accent: AppColors.gold,
    sections: [
      _AboutSection(
        heading: 'Copyright Notice',
        body:
            '© 2026 Sreeja Sree Publication. All rights reserved. All original articles, headlines, photographs, videos, graphics, audio, and software design elements published in the Minute 2 Minute (M2M) app are protected under Indian and international copyright laws.',
      ),
      _AboutSection(
        heading: 'Permitted Personal Use',
        body:
            'Readers may share article links using the in-app Share feature for personal, non-commercial purposes. Reproduction, republication, mirroring, or commercial distribution of any content without prior written consent from Sreeja Sree Publication is strictly prohibited.',
      ),
      _AboutSection(
        heading: 'Copyright Concerns & Takedowns',
        body:
            'If you believe any material published on our platform infringes your copyright, please write to sreejasreepublication@gmail.com with the exact article title, proof of ownership, and your contact details for prompt review.',
      ),
    ],
  ),
];

class AboutUsScreen extends StatelessWidget {
  final String selectedLanguage;

  const AboutUsScreen({super.key, required this.selectedLanguage});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121318) : const Color(0xFFF7F7F5);
    final cardColor = isDark ? const Color(0xFF1E2026) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1A1A1A);
    final mutedColor = isDark ? Colors.white60 : Colors.black54;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          AppStrings.t('about_us', selectedLanguage),
          style: GoogleFonts.playfairDisplay(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MINUTE 2 MINUTE (M2M)',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: AppColors.error,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Trusted Local & National Journalism',
                  style: GoogleFonts.playfairDisplay(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Select any section below to view complete information about our platform, policies, and contact channels.',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    height: 1.5,
                    color: mutedColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(_topics.length, (index) {
            final topic = _topics[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _AboutTopicDetailScreen(topic: topic),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: topic.accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(topic.icon, color: topic.accent, size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                topic.title,
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                topic.subtitle,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: mutedColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: mutedColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _AboutTopicDetailScreen extends StatelessWidget {
  final _AboutTopic topic;

  const _AboutTopicDetailScreen({required this.topic});

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copied to clipboard'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121318) : const Color(0xFFF7F7F5);
    final cardColor = isDark ? const Color(0xFF1E2026) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1A1A1A);
    final mutedColor = isDark ? Colors.white70 : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          topic.title,
          style: GoogleFonts.playfairDisplay(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: topic.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(topic.icon, color: topic.accent, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        topic.title,
                        style: GoogleFonts.playfairDisplay(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        topic.subtitle,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ...topic.sections.map(
            (section) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    section.heading,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    section.body,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      height: 1.6,
                      color: mutedColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (topic.copyableItems.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...topic.copyableItems.map(
              (item) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ListTile(
                  leading: Icon(item.icon, color: topic.accent),
                  title: Text(
                    item.label,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  subtitle: Text(
                    item.value,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    tooltip: 'Copy ${item.label}',
                    onPressed: () => _copy(context, item.label, item.value),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
