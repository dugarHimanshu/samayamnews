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

import 'package:news_app/utils/app_colors.dart';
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

// Tiles use the M2M logo's green and yellow, taking turns across the grid.
const _tileGreen = [AppColors.green, AppColors.greenDark];
const _tileYellow = [AppColors.yellow, Color(0xFFF2B227)];
const _tileDeep = [AppColors.greenDark, AppColors.greenDeep];
const _tileShades = [_tileGreen, _tileYellow, _tileDeep];

const Map<String, _Look> _looks = {
  'local': _Look(Icons.location_city_rounded, _tileGreen),
  'politics': _Look(Icons.account_balance_rounded, _tileGreen),
  'national': _Look(Icons.flag_rounded, _tileGreen),
  'international': _Look(Icons.public_rounded, _tileGreen),
  'business': _Look(Icons.trending_up_rounded, _tileGreen),
  'sports': _Look(Icons.sports_cricket_rounded, _tileGreen),
  'entertainment': _Look(Icons.movie_filter_rounded, _tileGreen),
  'technology': _Look(Icons.memory_rounded, _tileGreen),
  'health': _Look(Icons.favorite_rounded, _tileGreen),
  'education': _Look(Icons.school_rounded, _tileGreen),
  'crime': _Look(Icons.local_police_rounded, _tileGreen),
  'agriculture': _Look(Icons.agriculture_rounded, _tileGreen),
  'weather': _Look(Icons.cloud_rounded, _tileGreen),
  'devotional': _Look(Icons.temple_hindu_rounded, _tileGreen),
  'cinema': _Look(Icons.theaters_rounded, _tileGreen),
  'movies': _Look(Icons.theaters_rounded, _tileGreen),
  'world': _Look(Icons.public_rounded, _tileGreen),
  'tg-excise': _Look(Icons.local_drink_rounded, _tileGreen),
  'tg-revenue': _Look(Icons.account_balance_wallet_rounded, _tileGreen),
  'tg-police': _Look(Icons.local_police_rounded, _tileGreen),
  'real-estate': _Look(Icons.apartment_rounded, _tileGreen),
  'houses': _Look(Icons.home_work_rounded, _tileGreen),
  'lands-plots': _Look(Icons.landscape_rounded, _tileGreen),
  'jobs': _Look(Icons.work_rounded, _tileGreen),
  // The app's own tiles
  '_all': _Look(Icons.dashboard_rounded, _tileGreen),
  '_state0': _Look(Icons.map_rounded, _tileGreen),
  '_state1': _Look(Icons.map_rounded, _tileGreen),
  '_unread': _Look(Icons.mark_email_unread_rounded, _tileGreen),
};
const List<List<Color>> _fallbackColors = [_tileGreen];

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
                          shade: i,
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
      ('birthday', 'birthday_wishes', _Look(Icons.cake_rounded, _tileGreen)),
      ('anniversary', 'anniversary_wishes', _Look(Icons.favorite_rounded, _tileGreen)),
    ]) {
      tiles.add(_TileData(
        label: AppStrings.t(key, widget.selectedLanguage),
        look: look,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WishesScreen(kind: kind, language: widget.selectedLanguage))),
      ));
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.greenTint, Colors.white]),
      ),
      padding: EdgeInsets.fromLTRB(12, mq.padding.top + 8, 12, mq.padding.bottom + kNewsBottomBarSpace + 6),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: Center(
              child: Text(
                AppStrings.t('categories', widget.selectedLanguage),
                style: GoogleFonts.notoSansTelugu(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.greenDark),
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
                    // A last row with fewer tiles is stretched, so no empty (uncoloured) box is left.
                    final lastRow = n - cols * (rows - 1);
                    double tileW(int i) {
                      final inRow = i ~/ cols == rows - 1 ? lastRow : cols;
                      return ((box.maxWidth - gap * (inRow - 1)) / inRow).floorToDouble();
                    }

                    final tileH = (box.maxHeight - gap * (rows - 1)) / rows;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final (i, t) in tiles.indexed)
                          SizedBox(width: tileW(i), height: tileH, child: _HeadlineTile(data: t, shade: i % cols + i ~/ cols)),
                      ],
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
  final int shade; // position in the green / yellow / dark green rotation
  const _HeadlineTile({required this.data, this.shade = 0});

  @override
  Widget build(BuildContext context) {
    final colors = _tileShades[shade % _tileShades.length];
    final fg = colors == _tileYellow ? AppColors.greenDeep : Colors.white;
    return LayoutBuilder(builder: (context, box) {
      final s = math.min(box.maxWidth, box.maxHeight);
      // The colour is painted by the box itself, so it can never show up empty.
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.first,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: colors.last.withValues(alpha: 0.25), blurRadius: 3, offset: const Offset(0, 1.5))],
        ),
        child: Material(
          type: MaterialType.transparency,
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
                    child: Icon(data.look.icon, color: fg, size: s * 0.28),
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
                          style: GoogleFonts.notoSansTelugu(fontSize: (s * 0.13).clamp(11.0, 16.0), fontWeight: FontWeight.w800, color: fg, height: 1.15),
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
                      bottomSpace: widget.embedded ? kNewsBottomBarSpace : 0,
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
