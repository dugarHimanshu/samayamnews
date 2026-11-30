import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/news_service.dart';
import '../../models/news_article.dart';
import '../../widgets/home/news_card.dart';
import '../../services/location_service.dart';
import '../../services/app_strings.dart';
import '../../utils/display_formatters.dart';
import '../home/news_story_page.dart';

class LocationScreen extends StatefulWidget {
  final String selectedLanguage;
  final String selectedState;
  final String selectedDistrict;

  const LocationScreen({
    super.key,
    required this.selectedLanguage,
    required this.selectedState,
    required this.selectedDistrict,
  });

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  Position? _position;
  String? _errorMessage;
  bool _isLoading = true;

  late final MapController _mapController;
  final Set<String> _readMapNewsIds = {};

  final NewsRepository _repo = NewsRepository.instance;

  void _onRepoChanged() {
    if (mounted) setState(() {});
  }

  bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  // Stories from the reader's district; falls back to the whole state.
  List<NewsArticle> get _localArticles {
    final byDistrict = _repo.articles.where((a) => _same(a.districtName, widget.selectedDistrict)).toList();
    if (byDistrict.isNotEmpty) return byDistrict;
    return _repo.articles.where((a) => _same(a.stateName, widget.selectedState)).toList();
  }

  @override
  void initState() {
    super.initState();
    _repo.addListener(_onRepoChanged);
    final districtId = NewsService.instance.districtIdFor(widget.selectedState, widget.selectedDistrict);
    if (districtId != null) _repo.loadDistrict(districtId);
    _repo.refreshLatest();

    _mapController = MapController();

    _loadLocation();
  }

  @override
  void dispose() {
    _repo.removeListener(_onRepoChanged);
    _mapController.dispose();
    super.dispose();
  }

  // ============================================================
  // LOCATION
  // ============================================================

  Future<void> _loadLocation() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final position = await LocationService.instance.getCurrentPosition();

      if (!mounted) return;

      setState(() {
        _position = position;
        _isLoading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _position == null) return;

        _mapController.move(
          LatLng(_position!.latitude, _position!.longitude),
          15,
        );
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  void _recenterMap() {
    if (_position == null) return;

    _mapController.move(LatLng(_position!.latitude, _position!.longitude), 17.5);
  }

  // ============================================================
  // OPEN NEWS STORY
  // ============================================================

  void _openArticle(NewsArticle article) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (context, animation, secondaryAnimation) {
          return NewsStoryPage(
            article: article,
            selectedLanguage: widget.selectedLanguage,
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );

          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.035),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F5),
      body: SafeArea(
        child: RefreshIndicator(
          color: Colors.black,
          backgroundColor: Colors.white,
          displacement: 30,
          onRefresh: _loadLocation,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(14, 75, 14, 120),
              children: [
                _buildHeader(),

                const SizedBox(height: 22),

                _buildLocationStatus(),

                const SizedBox(height: 16),

                _buildMap(),

                const SizedBox(height: 16),

                _buildLocationDetails(),

                const SizedBox(height: 30),

                _buildLocalNewsHeader(),

                const SizedBox(height: 14),

                _buildLocalNews(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // HEADER
  // ============================================================

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.t('your_location', widget.selectedLanguage),
                style: GoogleFonts.playfairDisplay(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  color: Colors.black,
                ),
              ),

              const SizedBox(height: 8),

              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEEEE),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      size: 15,
                      color: Colors.redAccent,
                    ),
                  ),

                  const SizedBox(width: 9),

                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LocationPill(
                        district: widget.selectedDistrict,
                        state: widget.selectedState,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(width: 14),

        _buildRefreshButton(),
      ],
    );
  }

  // ============================================================
  // REFRESH BUTTON
  // ============================================================

  Widget _buildRefreshButton() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 0,
      child: InkWell(
        onTap: _isLoading ? null : _loadLocation,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Center(
            child: _isLoading
                ? const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: Colors.black54,
                    ),
                  )
                : const Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: Colors.black87,
                  ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // LOCATION STATUS
  // ============================================================

  Widget _buildLocationStatus() {
    final hasLocation = !_isLoading && _errorMessage == null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: hasLocation ? const Color(0xFFF0F8F2) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasLocation
              ? const Color(0xFFDCEFE0)
              : const Color(0xFFF5E4CF),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: hasLocation
                  ? const Color(0xFFDFF2E3)
                  : const Color(0xFFFFEAD2),
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasLocation
                  ? Icons.my_location_rounded
                  : Icons.location_searching_rounded,
              size: 16,
              color: hasLocation
                  ? const Color(0xFF2E7D4F)
                  : const Color(0xFFB56A21),
            ),
          ),

          const SizedBox(width: 11),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isLoading
                      ? 'Finding your location'
                      : hasLocation
                      ? 'Location is enabled'
                      : 'Location unavailable',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  _isLoading
                      ? 'Getting your precise location...'
                      : hasLocation
                      ? 'Showing news around your selected area.'
                      : 'Check your location permission and try again.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    height: 1.35,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),

          if (hasLocation)
            const Icon(
              Icons.check_circle_rounded,
              size: 19,
              color: Color(0xFF3C8D5C),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // MAP
  // ============================================================

  Widget _buildMap() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: SizedBox(
          height: 300,
          child: Stack(
            children: [
              Positioned.fill(child: _buildMapContent()),

              if (!_isLoading && _errorMessage == null)
                Positioned(
                  top: 14,
                  left: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFF3C8D5C),
                            shape: BoxShape.circle,
                          ),
                        ),

                        const SizedBox(width: 7),

                        Text(
                          'CURRENT LOCATION',
                          style: GoogleFonts.inter(
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              if (!_isLoading && _errorMessage == null)
                Positioned(
                  right: 14,
                  bottom: 14,
                  child: _buildRecenterButton(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // RECENTER BUTTON
  // ============================================================

  Widget _buildRecenterButton() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      elevation: 0,
      child: InkWell(
        onTap: _recenterMap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: const Icon(
            Icons.my_location_rounded,
            size: 20,
            color: Colors.black87,
          ),
        ),
      ),
    );
  }

  // ============================================================
  // MAP CONTENT
  // ============================================================

  Widget _buildMapContent() {
    if (_isLoading) {
      return Container(
        color: const Color(0xFFEAEAE7),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: const Padding(
                padding: EdgeInsets.all(17),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black54,
                ),
              ),
            ),

            const SizedBox(height: 14),

            Text(
              'Fetching precise location...',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              'This may take a moment',
              style: GoogleFonts.inter(fontSize: 9.5, color: Colors.black38),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        color: const Color(0xFFEAEAE7),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 15,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.location_off_outlined,
                  size: 25,
                  color: Colors.black45,
                ),
              ),

              const SizedBox(height: 14),

              Text(
                'Unable to find your location',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  height: 1.4,
                  color: Colors.black54,
                ),
              ),

              const SizedBox(height: 16),

              GestureDetector(
                onTap: _loadLocation,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.refresh_rounded,
                        size: 14,
                        color: Colors.white,
                      ),

                      const SizedBox(width: 6),

                      Text(
                        AppStrings.t('retry', widget.selectedLanguage),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final position = _position!;

    final currentLatLng = LatLng(position.latitude, position.longitude);
    final double radiusMeters = position.accuracy.clamp(250, 500).toDouble();
    final nearbyNews = _nearbyMapNews(currentLatLng, radiusMeters);

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: currentLatLng,
        initialZoom: 15,
        minZoom: 3,
        maxZoom: 19,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.yourcompany.news_app',
        ),

        CircleLayer(
          circles: [
            CircleMarker(
              point: currentLatLng,
              radius: radiusMeters,
              useRadiusInMeter: true,
              color: Colors.blue.withValues(alpha: 0.12),
              borderColor: Colors.blue.withValues(alpha: 0.35),
              borderStrokeWidth: 1.5,
            ),
          ],
        ),

        MarkerLayer(
          markers: [
            Marker(
              point: currentLatLng,
              width: 56,
              height: 56,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                  ),

                  const Icon(
                    Icons.location_on_rounded,
                    color: Colors.redAccent,
                    size: 34,
                  ),
                ],
              ),
            ),
            for (final item in nearbyNews)
              Marker(
                point: item.point,
                width: 92,
                height: 100,
                alignment: Alignment.topCenter,
                child: Builder(
                  builder: (context) {
                    final readKey = item.article.id.isNotEmpty ? item.article.id : item.article.title;
                    final isRead = _readMapNewsIds.contains(readKey);
                    return GestureDetector(
                      onTap: () {
                        setState(() => _readMapNewsIds.add(readKey));
                        _showMapNewsPopup(item.article);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 92,
                            height: 92,
                            child: Container(
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.96),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.blue.withValues(alpha: 0.35),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if ((item.article.thumbUrl.isNotEmpty
                                                ? item.article.thumbUrl
                                                : item.article.imageUrl)
                                            .isNotEmpty)
                                          CachedNetworkImage(
                                            imageUrl: item.article.thumbUrl.isNotEmpty
                                                ? item.article.thumbUrl
                                                : item.article.imageUrl,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, _, _) => Container(
                                              color: const Color(0xFFE3F2FD),
                                              child: const Icon(
                                                Icons.article_outlined,
                                                size: 18,
                                                color: Color(0xFF1565C0),
                                              ),
                                            ),
                                          )
                                        else
                                          Container(
                                            color: const Color(0xFFE3F2FD),
                                            child: const Icon(
                                              Icons.article_outlined,
                                              size: 18,
                                              color: Color(0xFF1565C0),
                                            ),
                                          ),
                                        Positioned(
                                          top: 5,
                                          left: 5,
                                          child: Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              color: isRead
                                                  ? const Color(0xFF2E7D32)
                                                  : const Color(0xFFE53935),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.white,
                                                width: 1.4,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 4,
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                                      child: Text(
                                        item.article.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 8.8,
                                          height: 1.18,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF1A1A1A),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Transform.translate(
                            offset: const Offset(0, -1),
                            child: CustomPaint(
                              size: const Size(14, 8),
                              painter: _MapPopupPointerPainter(
                                fillColor: Colors.white.withValues(alpha: 0.96),
                                borderColor: Colors.blue.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _showMapNewsPopup(NewsArticle article) {
    final img = article.imageUrl.isNotEmpty ? article.imageUrl : article.thumbUrl;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340, maxHeight: 340),
          child: AspectRatio(
            aspectRatio: 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (img.isNotEmpty)
                  SizedBox(
                    height: 132,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: img,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => Container(
                            color: const Color(0xFFE3F2FD),
                            child: const Icon(
                              Icons.article_outlined,
                              size: 30,
                              color: Color(0xFF1565C0),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              article.category.isNotEmpty ? article.category : 'Local',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.pop(ctx),
                              child: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(Icons.close_rounded, size: 18, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (img.isEmpty)
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE3F2FD),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  article.category.isNotEmpty ? article.category : 'Local',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1565C0),
                                  ),
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                icon: const Icon(Icons.close_rounded, size: 20),
                                onPressed: () => Navigator.pop(ctx),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        Text(
                          article.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            height: 1.22,
                            color: const Color(0xFF1A1A1A),
                          ),
                        ),
                        if (article.description.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Expanded(
                            child: Text(
                              article.description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                height: 1.4,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        const SizedBox(height: 6),
                        Text(
                          [article.location, article.publishedAt].where((s) => s.isNotEmpty).join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(fontSize: 11, color: Colors.black54),
                        ),
                        if (!article.id.startsWith('test-map-')) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openArticle(article);
                              },
                              child: const Text('View Story'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<({NewsArticle article, LatLng point})> _nearbyMapNews(
    LatLng center,
    double radiusMeters,
  ) {
    const distanceCalc = Distance();
    final sourceArticles = _localArticles.isNotEmpty
        ? _localArticles
        : <NewsArticle>[
            NewsArticle(
              id: 'test-map-1',
              title: 'Traffic cleared near main junction after morning rush',
              description: 'Commuters reported smooth traffic flow following signal timing adjustments by local authorities.',
              category: 'Local',
              author: 'Samayam Desk',
              source: 'Samayam News',
              publishedAt: 'Just now',
              imageUrl: 'https://images.unsplash.com/photo-1486406146926-c627a92ad1ab?auto=format&fit=crop&w=600&q=80',
              location: '${widget.selectedDistrict}, ${widget.selectedState}',
              content: '',
              districtName: widget.selectedDistrict,
              stateName: widget.selectedState,
            ),
            NewsArticle(
              id: 'test-map-2',
              title: 'Community health camp opens today for local residents',
              description: 'Free general check-ups and eye screening are available until 5 PM at the ward community hall.',
              category: 'Health',
              author: 'Samayam Desk',
              source: 'Samayam News',
              publishedAt: '15m ago',
              imageUrl: 'https://images.unsplash.com/photo-1517976487507-5b3b4b45a49c?auto=format&fit=crop&w=600&q=80',
              location: '${widget.selectedDistrict}, ${widget.selectedState}',
              content: '',
              districtName: widget.selectedDistrict,
              stateName: widget.selectedState,
            ),
            NewsArticle(
              id: 'test-map-3',
              title: 'Evening weather update: light breeze expected across area',
              description: 'Temperatures are forecast to remain pleasant through the evening with clear skies.',
              category: 'Weather',
              author: 'Samayam Desk',
              source: 'Samayam News',
              publishedAt: '1h ago',
              imageUrl: 'https://images.unsplash.com/photo-1534088568595-a066f410bcda?auto=format&fit=crop&w=600&q=80',
              location: '${widget.selectedDistrict}, ${widget.selectedState}',
              content: '',
              districtName: widget.selectedDistrict,
              stateName: widget.selectedState,
            ),
          ];

    final results = <({NewsArticle article, LatLng point})>[];
    final withoutCoords = <NewsArticle>[];

    for (final article in sourceArticles) {
      if (article.latitude != null && article.longitude != null) {
        final pt = LatLng(article.latitude!, article.longitude!);
        if (distanceCalc.as(LengthUnit.Meter, center, pt) <= radiusMeters) {
          results.add((article: article, point: pt));
        }
      } else {
        withoutCoords.add(article);
      }
    }

    // Place local/test articles that only have area names strictly inside the blue radius.
    final remainingSlots = (5 - results.length).clamp(0, 5);
    for (var i = 0; i < withoutCoords.length && i < remainingSlots; i++) {
      final article = withoutCoords[i];
      final angle = (i * (2 * math.pi / remainingSlots)) + 0.45;
      final dist = radiusMeters * (0.42 + (i % 2) * 0.22);
      final pt = distanceCalc.offset(center, dist, angle * 180 / math.pi);
      results.add((article: article, point: pt));
    }

    return results.take(5).toList();
  }

  // ============================================================
  // LOCATION DETAILS
  // ============================================================

  Widget _buildLocationDetails() {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black.withValues(alpha: 0.045)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFF2F2EF),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.explore_outlined,
              size: 21,
              color: Colors.black87,
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your news area',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  DisplayFormatters.compactLocation(
                    widget.selectedDistrict,
                    widget.selectedState,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),

          if (_position != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'ACCURACY',
                  style: GoogleFonts.inter(
                    fontSize: 7,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: Colors.black38,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  '${_position!.accuracy.round()} m',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // ============================================================
  // LOCAL NEWS HEADER
  // ============================================================

  Widget _buildLocalNewsHeader() {
    final articleCount = _localArticles.length;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.t('local_news', widget.selectedLanguage),
                style: GoogleFonts.playfairDisplay(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                'Stories from your area',
                style: GoogleFonts.inter(fontSize: 10.5, color: Colors.black45),
              ),
            ],
          ),
        ),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            '$articleCount '
            '${articleCount == 1 ? 'Story' : 'Stories'}',
            style: GoogleFonts.inter(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // LOCAL NEWS
  // ============================================================

  Widget _buildLocalNews() {
    if (_localArticles.isEmpty) {
      return _buildEmptyNewsState();
    }
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _localArticles.map((article) {
          return NewsCard(
            article: article,
            onTap: () {
              _openArticle(article);
            },
          );
        }).toList(),
      ),
    );
  }

  // ============================================================
  // EMPTY STATE
  // ============================================================

  Widget _buildEmptyNewsState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.black.withValues(alpha: 0.045)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: const BoxDecoration(
              color: Color(0xFFF3F3F0),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.article_outlined,
              size: 28,
              color: Colors.black38,
            ),
          ),

          const SizedBox(height: 16),

          Text(
            'Nothing local yet',
            style: GoogleFonts.playfairDisplay(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.black87,
            ),
          ),

          const SizedBox(height: 7),

          Text(
            AppStrings.t('no_local_news', widget.selectedLanguage),
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 11,
              height: 1.5,
              color: Colors.black45,
            ),
          ),

          const SizedBox(height: 18),

          GestureDetector(
            onTap: _loadLocation,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.refresh_rounded,
                    size: 14,
                    color: Colors.white,
                  ),

                  const SizedBox(width: 6),

                  Text(
                    'CHECK AGAIN',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPopupPointerPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _MapPopupPointerPainter({
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPath = ui.Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(fillPath, Paint()..color = fillColor);

    final borderPath = ui.Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);

    canvas.drawPath(
      borderPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _MapPopupPointerPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor || oldDelegate.borderColor != borderColor;
}
