// screens/category/category_screen.dart
//
// "Categories" tab.
//  • Every tile fits on ONE screen — no scrolling. Tile size and font shrink to
//    fit however many categories the newsroom configures.
//  • The topic categories come from the server (/v1/categories), so changing the
//    list never needs a new app release.
//  • The app adds Telangana and Andhra Pradesh tiles (stories from that state).
//    Houses and Lands / Plots open from inside Real Estate. Unread is a bottom tab.
//  • Names are always in the reader's chosen language.
//  • Opening a tile shows its news with the same page turn as Home.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/news_article.dart';
import '../../services/app_strings.dart';
import '../wishes/wishes_screen.dart';
import '../../services/category_repository.dart';
import '../../services/location_repository.dart';
import '../../services/read_news_store.dart';
import '../../services/news_service.dart';
import '../../services/saved_news_store.dart';
import '../../widgets/home/news_bottom_navigation.dart' show kNewsBottomBarSpace;
import '../home/news_home_screen.dart';

/// Colour + icon for a headline tile, chosen from its slug (fallbacks rotate).
class _Look {
  final IconData icon;
  final List<Color> colors;
  const _Look(this.icon, this.colors);
}

const Map<String, _Look> _looks = {
  'local': _Look(Icons.location_city_rounded, [Color(0xFFFF7043), Color(0xFFF4511E)]),
  'politics': _Look(Icons.account_balance_rounded, [Color(0xFF3949AB), Color(0xFF283593)]),
  'national': _Look(Icons.flag_rounded, [Color(0xFFFFA726), Color(0xFFEF6C00)]),
  'international': _Look(Icons.public_rounded, [Color(0xFF29B6F6), Color(0xFF0277BD)]),
  'business': _Look(Icons.trending_up_rounded, [Color(0xFF26A69A), Color(0xFF00796B)]),
  'sports': _Look(Icons.sports_cricket_rounded, [Color(0xFF66BB6A), Color(0xFF2E7D32)]),
  'entertainment': _Look(Icons.movie_filter_rounded, [Color(0xFFEC407A), Color(0xFFAD1457)]),
  'technology': _Look(Icons.memory_rounded, [Color(0xFF7E57C2), Color(0xFF4527A0)]),
  'health': _Look(Icons.favorite_rounded, [Color(0xFFEF5350), Color(0xFFC62828)]),
  'education': _Look(Icons.school_rounded, [Color(0xFF5C6BC0), Color(0xFF303F9F)]),
  'crime': _Look(Icons.local_police_rounded, [Color(0xFF78909C), Color(0xFF37474F)]),
  'agriculture': _Look(Icons.agriculture_rounded, [Color(0xFF9CCC65), Color(0xFF558B2F)]),
  'weather': _Look(Icons.cloud_rounded, [Color(0xFF4FC3F7), Color(0xFF0288D1)]),
  'devotional': _Look(Icons.temple_hindu_rounded, [Color(0xFFFFB74D), Color(0xFFE65100)]),
  'cinema': _Look(Icons.theaters_rounded, [Color(0xFFF06292), Color(0xFFC2185B)]),
  'movies': _Look(Icons.theaters_rounded, [Color(0xFFF06292), Color(0xFFC2185B)]),
  'world': _Look(Icons.public_rounded, [Color(0xFF29B6F6), Color(0xFF0277BD)]),
  'tg-excise': _Look(Icons.local_drink_rounded, [Color(0xFF8D6E63), Color(0xFF4E342E)]),
  'tg-revenue': _Look(Icons.account_balance_wallet_rounded, [Color(0xFF26C6DA), Color(0xFF00838F)]),
  'tg-police': _Look(Icons.local_police_rounded, [Color(0xFF5C6BC0), Color(0xFF1A237E)]),
  'real-estate': _Look(Icons.apartment_rounded, [Color(0xFFAB47BC), Color(0xFF6A1B9A)]),
  'houses': _Look(Icons.home_work_rounded, [Color(0xFFFF8A65), Color(0xFFD84315)]),
  'lands-plots': _Look(Icons.landscape_rounded, [Color(0xFF9CCC65), Color(0xFF558B2F)]),
  'jobs': _Look(Icons.work_rounded, [Color(0xFF4DB6AC), Color(0xFF00695C)]),
  // The app's own tiles
  '_all': _Look(Icons.dashboard_rounded, [Color(0xFFE53935), Color(0xFFB71C1C)]),
  '_state0': _Look(Icons.map_rounded, [Color(0xFFEC407A), Color(0xFF8E24AA)]),
  '_state1': _Look(Icons.map_rounded, [Color(0xFF26A69A), Color(0xFF00695C)]),
  '_unread': _Look(Icons.mark_email_unread_rounded, [Color(0xFF7E57C2), Color(0xFF4527A0)]),
};
const List<List<Color>> _fallbackColors = [
  [Color(0xFF8D6E63), Color(0xFF5D4037)],
  [Color(0xFF26C6DA), Color(0xFF00838F)],
  [Color(0xFFAB47BC), Color(0xFF6A1B9A)],
  [Color(0xFFFFCA28), Color(0xFFFF8F00)],
];

class CategoryScreen extends StatefulWidget {
  final String selectedLanguage;
  final String selectedState;
  final String selectedDistrict;

  const CategoryScreen({super.key, required this.selectedLanguage, required this.selectedState, required this.selectedDistrict});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  List<Category> _cats = const [];
  bool _loading = true;

  String get _lang => AppStrings.normalize(widget.selectedLanguage);

  String _name(Category c) => switch (_lang) {
        'telugu' => c.nameTe.isNotEmpty ? c.nameTe : c.nameEn,
        'hindi' => c.nameHi.isNotEmpty ? c.nameHi : c.nameEn,
        _ => c.nameEn,
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Future.wait([
        CategoryRepository.instance.init(),
        LocationRepository.instance.init(), // for the Telangana / Andhra Pradesh tiles
      ]);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _cats = CategoryRepository.instance.items;
      _loading = false;
    });
  }

  /// Real Estate: pick Houses or Lands / Plots, then see that news.
  void _openSubcategories(String title, _Look look, List<_TileData> subs) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => SafeArea(
        child: Padding(
          // Keep the tiles clear of the phone's gesture bar.
          padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + MediaQuery.of(sheet).viewPadding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 14),
              Text(title, style: GoogleFonts.notoSansTelugu(fontSize: 19, fontWeight: FontWeight.w800, color: look.colors.last)),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (i, t) in subs.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 130,
                        child: _HeadlineTile(
                          data: _TileData(
                            label: t.label,
                            look: t.look,
                            onTap: () {
                              Navigator.pop(sheet);
                              t.onTap();
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    _TileData feedTile(String key, String label, {String? category, int? stateId, bool unread = false, _Look? look}) {
      final l = look ?? _looks[key] ?? _Look(Icons.article_rounded, _fallbackColors[key.hashCode.abs() % _fallbackColors.length]);
      return _TileData(
        label: label,
        look: l,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => HeadlinePagesScreen(
              feedKey: key,
              categorySlug: category,
              stateId: stateId,
              unreadOnly: unread,
              colors: l.colors,
              title: label,
              language: widget.selectedLanguage,
            ),
          ),
        ),
      );
    }

    final states = LocationRepository.instance.states;
    final stateTiles = [
      for (final (i, st) in states.indexed) feedTile('_state$i', st.display(_lang), stateId: st.id, look: _looks['_state${i % 2}']),
    ];
    // Client (round 4): no All News, World or Unread tiles here (Unread is a bottom tab);
    // Houses and Lands / Plots open from inside Real Estate.
    // Round 5: National and Devotional are not shown to readers; the Telangana / Andhra Pradesh
    // categories (newsroom only) are covered by the state tiles.
    const hidden = {'world', 'international', 'houses', 'lands-plots', 'national', 'devotional', 'telangana', 'andhra-pradesh'};
    final subOf = {for (final c in _cats) c.slug: c};
    final tiles = <_TileData>[];
    var statesPlaced = false;
    for (final c in _cats) {
      if (hidden.contains(c.slug)) continue;
      if (c.slug == 'real-estate') {
        final subs = [for (final k in const ['houses', 'lands-plots']) if (subOf[k] != null) subOf[k]!];
        final look = _looks['real-estate']!;
        tiles.add(subs.isEmpty
            ? feedTile(c.slug, _name(c), category: c.slug)
            : _TileData(
                label: _name(c),
                look: look,
                onTap: () => _openSubcategories(_name(c), look, [for (final sc in subs) feedTile(sc.slug, _name(sc), category: sc.slug)]),
              ));
      } else {
        tiles.add(feedTile(c.slug, _name(c), category: c.slug));
      }
      if (c.slug == 'business' && !statesPlaced) {
        tiles.addAll(stateTiles);
        statesPlaced = true;
      }
    }
    if (!statesPlaced) tiles.addAll(stateTiles);
    // Client point 18: Birthday and Marriage Day wishes also live in Categories.
    for (final (kind, key, look) in const [
      ('birthday', 'birthday_wishes', _Look(Icons.cake_rounded, [Color(0xFFEC407A), Color(0xFFAD1457)])),
      ('anniversary', 'anniversary_wishes', _Look(Icons.favorite_rounded, [Color(0xFFFF7043), Color(0xFFC62828)])),
    ]) {
      tiles.add(_TileData(
        label: AppStrings.t(key, widget.selectedLanguage),
        look: look,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WishesScreen(kind: kind, language: widget.selectedLanguage))),
      ));
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF8E1), Color(0xFFFFFFFF)]),
      ),
      padding: EdgeInsets.fromLTRB(12, mq.padding.top + 8, 12, mq.padding.bottom + kNewsBottomBarSpace + 6),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: Center(
              child: Text(
                AppStrings.t('categories', widget.selectedLanguage),
                style: GoogleFonts.notoSansTelugu(fontSize: 20, fontWeight: FontWeight.w800, color: const Color(0xFFBF360C)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (context, box) {
                    // Pick the column count whose tiles are closest to square, then size rows to fill exactly.
                    final n = tiles.length;
                    var cols = 3;
                    var best = double.infinity;
                    for (var c = 2; c <= 4; c++) {
                      final rows = (n / c).ceil();
                      final w = box.maxWidth / c, h = box.maxHeight / rows;
                      final score = (w / h - 1.1).abs();
                      if (score < best) {
                        best = score;
                        cols = c;
                      }
                    }
                    final rows = (n / cols).ceil();
                    const gap = 8.0;
                    final tileW = (box.maxWidth - gap * (cols - 1)) / cols;
                    final tileH = (box.maxHeight - gap * (rows - 1)) / rows;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [for (final t in tiles) SizedBox(width: tileW, height: tileH, child: _HeadlineTile(data: t))],
                    );
                  }),
          ),
        ],
      ),
    );
  }
}

class _TileData {
  final String label;
  final _Look look;
  final VoidCallback onTap;
  const _TileData({required this.label, required this.look, required this.onTap});
}

class _HeadlineTile extends StatelessWidget {
  final _TileData data;
  const _HeadlineTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final s = math.min(box.maxWidth, box.maxHeight);
      return Material(
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        elevation: 2,
        shadowColor: data.look.colors.last.withValues(alpha: 0.4),
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: data.look.colors)),
          child: InkWell(
            onTap: data.onTap,
            child: Padding(
              padding: EdgeInsets.all(s * 0.08),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.all(s * 0.08),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), shape: BoxShape.circle),
                    child: Icon(data.look.icon, color: Colors.white, size: s * 0.28),
                  ),
                  SizedBox(height: s * 0.06),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: box.maxWidth * 0.95),
                        child: Text(
                          data.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: GoogleFonts.notoSansTelugu(fontSize: (s * 0.13).clamp(11.0, 16.0), fontWeight: FontWeight.w800, color: Colors.white, height: 1.15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

// ============================================================================
// One category's news, with the same cards and the same page turn as Home
// ============================================================================

class HeadlinePagesScreen extends StatefulWidget {
  final String feedKey; // category slug, or the app's own tile key (_all, _state0, _unread)
  final String? categorySlug; // only this category's news
  final int? stateId; // only news from this state
  final bool unreadOnly; // only stories this phone hasn't shown yet
  final bool embedded; // shown as a bottom tab (Unread): no app bar, room for the tabs
  final List<Color> colors;
  final String title;
  final String language;

  const HeadlinePagesScreen({
    super.key,
    required this.feedKey,
    this.categorySlug,
    this.stateId,
    this.unreadOnly = false,
    this.embedded = false,
    required this.colors,
    required this.title,
    required this.language,
  });

  @override
  State<HeadlinePagesScreen> createState() => _HeadlinePagesScreenState();
}

class _HeadlinePagesScreenState extends State<HeadlinePagesScreen> {
  final List<NewsArticle> _items = [];
  final Set<String> _likedIds = {};
  final Set<String> _initiallyLiked = {};
  final SavedNewsStore _savedStore = SavedNewsStore.instance;
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // The story on screen counts as read (for Unread); load more near the end.
  void _onPage(int i) {
    if (i < 0 || i >= _items.length) return;
    ReadNewsStore.instance.markRead(_items[i].id);
    if (!_loadingMore && _cursor != null && i >= _items.length - 4) _load(more: true);
  }

  Future<void> _load({bool more = false}) async {
    if (more) setState(() => _loadingMore = true);
    try {
      if (widget.unreadOnly) await ReadNewsStore.instance.init();
      final added = <NewsArticle>[];
      String? cursor = more ? _cursor : null;
      // Unread skips stories already seen, so it may need a few pages to fill the screen.
      for (var tries = 0; tries < (widget.unreadOnly ? 6 : 1); tries++) {
        final res = await NewsRepository.instance.page(category: widget.categorySlug, stateId: widget.stateId, cursor: cursor, limit: 24);
        added.addAll(widget.unreadOnly ? res.items.where((a) => !ReadNewsStore.instance.isRead(a.id)) : res.items);
        cursor = res.nextCursor;
        if (cursor == null || added.length >= 6) break;
      }
      if (!mounted) return;
      setState(() {
        _items.addAll(added);
        _cursor = cursor;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final bottomInset = 12 + MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F5),
      appBar: widget.embedded
          ? null
          : AppBar(
              backgroundColor: colors.last,
              foregroundColor: Colors.white,
              title: Text(widget.title, style: GoogleFonts.notoSansTelugu(fontWeight: FontWeight.w800, fontSize: 18)),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(child: Text(widget.unreadOnly ? AppStrings.t('all_read', widget.language) : 'No news in this category yet', style: GoogleFonts.notoSansTelugu(color: Colors.black54)))
              // Same page turn (speed and animation) as the Home news.
              : BookPageFlip(
                  itemCount: _items.length,
                  onPageChanged: _onPage,
                  itemBuilder: (_, index) {
                    final article = _items[index];
                    final articleKey = article.id.isNotEmpty ? article.id : '${article.title}-$index';
                    return HomeNewsStoryCard(
                      key: ValueKey('cat_${widget.feedKey}_$articleKey'),
                      article: article,
                      allArticles: _items,
                      liked: _likedIds.contains(articleKey),
                      likedInitially: _initiallyLiked.contains(articleKey),
                      bookmarked: _savedStore.isSaved(article.id),
                      enableFullStoryTap: false,
                      bottomPadding: widget.embedded ? bottomInset + kNewsBottomBarSpace : bottomInset,
                      onLike: () {
                        HapticFeedback.lightImpact();
                        setState(() {
                          if (!_likedIds.add(articleKey)) {
                            _likedIds.remove(articleKey);
                          }
                        });
                      },
                      onBookmark: () async {
                        await _savedStore.toggle(article);
                        if (mounted) setState(() {});
                      },
                      selectedLanguage: widget.language,
                      selectedDistrict: article.districtName,
                    );
                  },
                ),
    );
  }
}
