// lib/widgets/home/auto_sliding_ad_card.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/advertisement_campaign.dart';
import '../../data/demo_ads.dart';
import '../../utils/app_colors.dart';
import 'full_page_artwork.dart';

/// A full-page advertisement. Picture-only ads show the advertiser's artwork;
/// ads with words show them over a full-page photo and slide through their pages
/// (pausing while touched).
class AutoSlidingAdCard extends StatefulWidget {
  final AdvertisementCampaign? campaign;
  final AdvertisementItem? fallbackAd;

  const AutoSlidingAdCard({
    super.key,
    this.campaign,
    this.fallbackAd,
  });

  @override
  State<AutoSlidingAdCard> createState() => _AutoSlidingAdCardState();
}

class _AutoSlidingAdCardState extends State<AutoSlidingAdCard> {
  late final PageController _pageController;
  Timer? _autoSlideTimer;
  int _currentPage = 0;
  bool _isUserTouching = false;

  late final List<AdSlide> _slides;
  late final String _sponsor;
  late final String _ctaText;
  late final String _ctaUrl;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);

    if (widget.campaign != null && widget.campaign!.slides.isNotEmpty) {
      _slides = widget.campaign!.slides;
      _sponsor = widget.campaign!.sponsor;
      _ctaText = widget.campaign!.ctaText;
      _ctaUrl = widget.campaign!.ctaUrl;
    } else {
      final ad = widget.fallbackAd ?? demoAds[0];
      _sponsor = ad.sponsor;
      _ctaText = ad.ctaText;
      _ctaUrl = '';
      _slides = [
        AdSlide(pageIndex: 1, tag: ad.tag, headline: ad.headline, description: ad.description, imageUrl: ad.imageUrl),
      ];
    }

    _startAutoSlideTimer();
  }

  void _startAutoSlideTimer() {
    _autoSlideTimer?.cancel();
    if (_slides.length < 2) return; // nothing to slide
    _autoSlideTimer = Timer.periodic(const Duration(milliseconds: 3800), (_) {
      if (_isUserTouching || !mounted || _slides.isEmpty) return;

      final nextPage = (_currentPage + 1) % _slides.length;
      _pageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  void _onUserTouchStart() {
    setState(() => _isUserTouching = true);
  }

  void _onUserTouchEnd() {
    setState(() => _isUserTouching = false);
  }

  Future<void> _handleCta() async {
    if (_ctaUrl.isNotEmpty) {
      final uri = Uri.tryParse(_ctaUrl);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Opening sponsor link for $_sponsor...'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  /// An ad with only a picture (no headline) is the advertiser's own artwork:
  /// show it whole on the page, with no sample slides or text.
  bool get _pictureOnly =>
      widget.campaign == null && widget.fallbackAd != null && widget.fallbackAd!.headline.trim().isEmpty && widget.fallbackAd!.imageUrl.isNotEmpty;

  Widget _sponsoredTag() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(5)),
        child: const Text('SPONSORED', style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
      );

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).padding;

    // Client: ads fill the whole page, edge to edge.
    if (_pictureOnly) {
      return Stack(
        fit: StackFit.expand,
        children: [
          FullPageArtwork(url: widget.fallbackAd!.imageUrl),
          Positioned(left: 12, bottom: inset.bottom + 12, child: _sponsoredTag()),
        ],
      );
    }

    return Listener(
      onPointerDown: (_) => _onUserTouchStart(),
      onPointerUp: (_) => _onUserTouchEnd(),
      onPointerCancel: (_) => _onUserTouchEnd(),
      child: ColoredBox(
        color: AppColors.greenDeep,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: _slides.length,
              onPageChanged: (index) => setState(() => _currentPage = index),
              itemBuilder: (context, index) => _buildSlidePage(_slides[index], inset.bottom),
            ),

            // One bar per page of the ad
            if (_slides.length > 1)
              Positioned(
                top: inset.top + 4,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < _slides.length; i++)
                      Expanded(
                        child: Container(
                          height: 3,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: i <= _currentPage ? AppColors.yellow : Colors.white.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

            // The advertiser's button
            if (_ctaText.trim().isNotEmpty)
              Positioned(
                left: 20,
                right: 20,
                bottom: inset.bottom + 20,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _handleCta,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(_ctaText, style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.yellow,
                    foregroundColor: AppColors.greenDeep,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlidePage(AdSlide slide, double bottomInset) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: slide.imageUrl,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => const Center(child: Icon(Icons.campaign_outlined, size: 48, color: Colors.white38)),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.45, 1],
              colors: [Colors.transparent, Color(0xE6000000)],
            ),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: bottomInset + 88, // above the button
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _sponsoredTag(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _sponsor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansTelugu(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.yellow),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                slide.headline,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansTelugu(fontSize: 24, fontWeight: FontWeight.w800, height: 1.3, color: Colors.white),
              ),
              if (slide.description.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  slide.description,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.notoSansTelugu(fontSize: 14.5, height: 1.45, color: Colors.white),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
