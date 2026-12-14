import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/news_article.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/api_client.dart';
import '../../services/news_service.dart';
import '../../services/article_translator.dart';
import '../../widgets/news/news_actions.dart';
import '../../data/demo_news.dart';
import '../../widgets/common/app_media_viewer.dart';
import '../../widgets/timeline/story_timeline_sheet.dart';
import '../../utils/display_formatters.dart';

class NewsStoryPage extends StatefulWidget {
  final NewsArticle article;
  final String selectedLanguage;
  /// Editor preview: shows the page exactly as readers will see it, with
  /// "Edit again" / "Looks good" instead of Like · Share · Comment.
  final bool preview;

  const NewsStoryPage({
    super.key,
    required this.article,
    required this.selectedLanguage,
    this.preview = false,
  });

  @override
  State<NewsStoryPage> createState() => _NewsStoryPageState();
}

class _NewsStoryPageState extends State<NewsStoryPage> {
  bool _liked = false;
  String _currentLanguage = 'English';
  bool _isTranslating = false;

  String _translatedTitle = '';
  String _translatedDescription = '';
  String _translatedBody = '';

  late String _originalTitle;
  late String _originalDescription;
  late String _originalBody;


  @override
  void initState() {
    super.initState();
    _currentLanguage = widget.selectedLanguage;
    _originalTitle = widget.article.title;
    _originalDescription = widget.article.description;
    _originalBody = widget.article.content.isNotEmpty
        ? widget.article.content
        : widget.article.description;

    _translatedTitle = _originalTitle;
    _translatedDescription = _originalDescription;
    _translatedBody = _originalBody;

    if (!widget.preview) Analytics.instance.track('view', widget.article.id);

    // Feed items carry only the summary; fetch the full story.
    // Always fetch the full story (body, live like/comment counts, follow-up link).
    // The story stays in its own language unless the reader taps translate.
    if (widget.article.id.isNotEmpty && !widget.preview) _loadFullArticle();
    if (ArticleTranslator.readingLanguage.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyReadingLanguage());
    }
  }

  /// Follows the language the reader chose with the translate button.
  void _applyReadingLanguage() {
    if (!mounted) return;
    final l = ArticleTranslator.readingLanguage.value;
    if (ArticleTranslator.isOriginal(l, widget.article.language)) {
      setState(() {
        _currentLanguage = l ?? widget.selectedLanguage;
        _translatedTitle = _originalTitle;
        _translatedDescription = _originalDescription;
        _translatedBody = _originalBody;
      });
      return;
    }
    setState(() => _currentLanguage = l!);
    _translateContent(l!);
  }

  NewsArticle? _full;
  int? _commentCount;
  NewsArticle get _article => _full ?? widget.article;

  Future<void> _loadFullArticle() async {
    final full = await NewsRepository.instance.getArticle(widget.article.id);
    if (!mounted) return;
    if (full != null) {
      setState(() {
        _full = full;
        if (full.content.isNotEmpty) {
          _originalBody = full.content;
          _translatedBody = full.content;
        }
      });
      // The full text just arrived: translate it too if the reader chose a language.
      if (ArticleTranslator.readingLanguage.value != null) _applyReadingLanguage();
    }
  }

  /// Body text; the follow-up anchor word is highlighted and opens the earlier story.
  Widget _bodyText(String text) {
    final style = GoogleFonts.inter(fontSize: 16.5, height: 1.8, fontWeight: FontWeight.w400, color: Colors.black87);
    final anchor = _article.relatedAnchor?.trim() ?? '';
    final relatedId = _article.relatedArticleId;
    final at = anchor.isEmpty ? -1 : text.indexOf(anchor);
    if (relatedId == null || at < 0) return Text(text, style: style);
    return Text.rich(
      TextSpan(style: style, children: [
        TextSpan(text: text.substring(0, at)),
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: GestureDetector(
            onTap: () => _openRelated(relatedId),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFFFF3CD), borderRadius: BorderRadius.circular(6)),
              child: Text(
                anchor,
                style: style.copyWith(color: const Color(0xFFD84315), fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationColor: const Color(0xFFD84315)),
              ),
            ),
          ),
        ),
        TextSpan(text: text.substring(at + anchor.length)),
      ]),
    );
  }

  Future<void> _openRelated(String id) async {
    final a = await NewsRepository.instance.getArticle(id);
    if (!mounted) return;
    if (a == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The earlier story is no longer available.')));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => NewsStoryPage(article: a, selectedLanguage: widget.selectedLanguage)));
  }

  Future<void> _translateContent(String language) async {
    setState(() => _isTranslating = true);
    try {
      // Same translator as the news pages: detects the story's language, so
      // English works for Telugu stories too.
      final t = await ArticleTranslator.translateCached(
        id: widget.article.id,
        title: _originalTitle,
        description: _originalDescription,
        body: _originalBody,
        targetLanguage: language,
      );
      if (!mounted || language != _currentLanguage) return; // reader switched again
      setState(() {
        _translatedTitle = t['title'] ?? _originalTitle;
        _translatedDescription = t['description'] ?? _originalDescription;
        _translatedBody = t['body'] ?? _originalBody;
        _isTranslating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isTranslating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not translate right now. Check your internet and try again.')),
      );
    }
  }


  Future<void> _toggleLike() async {
    HapticFeedback.lightImpact();
    setState(() => _liked = !_liked);
    if (Supabase.instance.client.auth.currentSession == null) return;
    try {
      _liked
          ? await ApiClient.instance.put('/me/likes/${widget.article.id}')
          : await ApiClient.instance.delete('/me/likes/${widget.article.id}');
    } catch (_) {}
  }

  void _showLanguageSelector() {
    NeatLanguagePickerSheet.show(
      context,
      currentLanguage: _currentLanguage,
      onSelected: (language) {
        // Applies to every story, not just this one.
        ArticleTranslator.readingLanguage.value = language;
        _applyReadingLanguage();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final screenWidth = MediaQuery.of(context).size.width;

    final displayTitle = _translatedTitle.isNotEmpty
        ? _translatedTitle
        : widget.article.title;
    final displayDescription = _translatedDescription.isNotEmpty
        ? _translatedDescription
        : widget.article.description;
    final displayBody = _translatedBody.isNotEmpty
        ? _translatedBody
        : _originalBody;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F8F6),
      body: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverAppBar(
                expandedHeight: MediaQuery.of(context).size.height * 0.45, // same 45% photo as the news pages
                pinned: true,
                backgroundColor: Colors.black,
                elevation: 0,
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppMediaViewer(
                        url: widget.article.imageUrl,
                        fit: BoxFit.cover,
                        autoPlay: true,
                        looping: true,
                        showControls: true,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.4, 0.8, 1.0],
                            colors: [
                              Colors.black.withValues(alpha: 0.15),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.3),
                              Colors.black.withValues(alpha: 0.85),
                            ],
                          ),
                        ),
                      ),

                      // Client's logos at the bottom of the photo: M2M left, Samayam right
                      Positioned(
                        left: 0,
                        bottom: 0,
                        child: M2MCornerTag(width: (screenWidth * 0.36).clamp(110.0, 170.0)),
                      ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _StoryBrandBadge(asset: 'assets/public/images/brand/samayam_wide.jpg', width: (screenWidth * 0.36).clamp(110.0, 170.0)),
                      ),

                      Positioned(
                        left: 20,
                        bottom: 20 + (screenWidth * 0.36).clamp(110.0, 170.0) * 0.36 + 10, // above the logos
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            widget.article.category.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                automaticallyImplyLeading: false,
              ),

              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 110),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title using Poppins Font
                      Text(
                        displayTitle,
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(height: 18),

                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              _initial(widget.article.author),
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.black54,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.article.author,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black87,
                                  ),
                                ),
                                Text(
                                  widget.article.publishedAt,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.black45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Tooltip(
                            message:
                                'Change language (current: $_currentLanguage)',
                            child: GestureDetector(
                              onTap: _isTranslating
                                  ? null
                                  : _showLanguageSelector,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  shape: BoxShape.circle,
                                ),
                                child: _isTranslating
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.black54,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.translate_rounded,
                                        size: 20,
                                        color: Colors.black54,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),

                      if (_isTranslating)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: CircularProgressIndicator(),
                          ),
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayDescription,
                              style: GoogleFonts.inter(
                                fontSize: 17,
                                height: 1.7,
                                fontWeight: FontWeight.w400,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _bodyText(displayBody),
                            const SizedBox(height: 24),
                            // Story Timeline & Follow-up Developments
                            StoryTimelineInlineSection(
                              currentArticleId: widget.article.id,
                              availableArticles: demoNews,
                              selectedLanguage: _currentLanguage,
                            ),
                          ],
                        ),
                      const SizedBox(height: 40),

                      Center(
                        child: Column(
                          children: [
                            Container(
                              width: 50,
                              height: 2,
                              color: Colors.black12,
                            ),
                            const SizedBox(height: 18),
                            Text(
                              '— FINISH —',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2,
                                color: Colors.black38,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Thank you for reading.',
                              style: GoogleFonts.playfairDisplay(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          Positioned(
            top: topPad + 12,
            left: 16,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 0.5,
                  ),
                ),
                child: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          ),

          // Like · Share (WhatsApp) · Comment
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 16, offset: const Offset(0, -4))],
              ),
              padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.of(context).padding.bottom),
              child: widget.preview
                  ? Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                          onPressed: () => Navigator.pop(context, false),
                          icon: const Icon(Icons.edit_rounded),
                          label: const Text('Edit again'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), backgroundColor: const Color(0xFF2E7D32)),
                          onPressed: () => Navigator.pop(context, true),
                          icon: const Icon(Icons.check_rounded),
                          label: const Text('Looks good'),
                        ),
                      ),
                    ])
                  : NewsActionBar(
                article: _article,
                liked: _liked,
                likeCount: _article.likeCount + (_liked ? 1 : 0),
                commentCount: _commentCount ?? _article.commentCount,
                onLike: _toggleLike,
                onShare: () => shareNewsToWhatsApp(_article, title: _translatedTitle, summary: _translatedDescription),
                onComment: () => CommentsSheet.show(context, _article, onCountChanged: (n) => setState(() => _commentCount = n)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _initial(String name) {
    return name.trim().isEmpty ? '•' : name.trim()[0].toUpperCase();
  }
}

/// A client logo on the story photo, on a white card so it reads on any picture.
class _StoryBrandBadge extends StatelessWidget {
  final String asset;
  final double width;
  const _StoryBrandBadge({required this.asset, required this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.asset(asset, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    );
  }
}

/// The M2M tag, styled like the client's reference: flush in the photo's
/// bottom-left corner, no frame, slightly see-through, rounded only on the inside corner.
class M2MCornerTag extends StatelessWidget {
  final double width;
  const M2MCornerTag({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.92,
      child: ClipRRect(
        borderRadius: const BorderRadius.only(topRight: Radius.circular(8)),
        child: Image.asset('assets/public/images/brand/m2m_banner.jpg', width: width, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    );
  }
}
