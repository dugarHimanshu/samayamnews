// widgets/news/news_actions.dart
//
// The Like · Share (WhatsApp) · Comment bar shown on every news page, the WhatsApp
// share helper, and the comments sheet.

import 'dart:async';

import 'package:news_app/utils/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/news_article.dart';
import '../../screens/home/onboarding/welcome_screen.dart';
import '../../services/api_client.dart';
import '../../services/app_strings.dart';
import '../../services/auth_service.dart';
import '../../services/community_service.dart';
import '../../services/like_store.dart';
import '../../services/news_service.dart';
import '../common/color_icon_tile.dart';
import '../common/text_limit.dart';

const _whatsAppGreen = Color(0xFF25D366);

/// The button colours, toned down so they do not draw the eye from the news.
Color _soft(Color c) => Color.lerp(c, const Color(0xFF616161), 0.4)!;

/// Opens WhatsApp with the story; falls back to the system share sheet.
Future<void> shareNewsToWhatsApp(NewsArticle a, {String? title, String? summary}) async {
  final text = [
    '*${(title ?? a.title).trim()}*',
    if ((summary ?? a.description).trim().isNotEmpty) (summary ?? a.description).trim(),
    '— Minute 2 Minute (M2M)',
  ].join('\n\n');
  Analytics.instance.track('share', a.id);
  final uri = Uri.parse('whatsapp://send?text=${Uri.encodeComponent(text)}');
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  await SharePlus.instance.share(ShareParams(text: text));
}

/// Icon-only action buttons: Like, Share (WhatsApp), Comment (+ small Save).
class NewsActionBar extends StatelessWidget {
  final NewsArticle article;
  final String language;
  final int commentCount;
  final bool bookmarked;
  final VoidCallback onShare;
  final VoidCallback onComment;
  final VoidCallback? onBookmark;

  const NewsActionBar({
    super.key,
    required this.article,
    required this.language,
    required this.commentCount,
    required this.onShare,
    required this.onComment,
    this.bookmarked = false,
    this.onBookmark,
  });

  Future<void> _like(BuildContext context) async {
    HapticFeedback.lightImpact();
    if (!LikeStore.instance.signedIn) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(AppStrings.t('like_sign_in_title', language)),
          content: Text(AppStrings.t('like_sign_in_body', language)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.t('not_now', language))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.green),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(AppStrings.t('sign_in', language)),
            ),
          ],
        ),
      );
      if (go == true && context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const WelcomeScreen()));
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!await LikeStore.instance.toggle(article)) {
      messenger?.showSnackBar(SnackBar(content: Text(AppStrings.t('like_failed', language))));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Client: icons only (no words), quiet buttons: a grey tile with a softly coloured icon.
    return Row(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: LikeStore.instance,
            builder: (context, _) {
              final liked = LikeStore.instance.isLiked(article.id);
              final count = LikeStore.instance.count(article);
              return _ActionPill(
                icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: 24, color: _soft(Vivid.red)),
                label: count > 0 ? 'Like, $count' : 'Like',
                count: count,
                onTap: () => _like(context),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ActionPill(
            icon: FaIcon(FontAwesomeIcons.whatsapp, size: 24, color: _soft(_whatsAppGreen)),
            label: 'Share',
            onTap: onShare,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ActionPill(
            icon: Icon(Icons.mode_comment_rounded, size: 22, color: _soft(Vivid.blue)),
            label: 'Comment',
            onTap: onComment,
          ),
        ),
        if (onBookmark != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: _ActionPill(
              icon: Icon(bookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, size: 24, color: _soft(Vivid.amber)),
              label: 'Save',
              onTap: onBookmark!,
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionPill extends StatelessWidget {
  final Widget icon;
  final String label; // read out by screen readers only
  final int count; // shown beside the icon when above 0
  final VoidCallback onTap;

  const _ActionPill({required this.icon, required this.label, required this.onTap, this.count = 0});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: const Color(0xFFF2F2F2),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 42,
            child: Center(
              child: count <= 0
                  ? icon
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        icon,
                        const SizedBox(width: 5),
                        ExcludeSemantics(
                          child: Text(shortCount(count), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF424242))),
                        ),
                      ]),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet with the article's comments and a box to add one.
class CommentsSheet extends StatefulWidget {
  final NewsArticle article;
  final ValueChanged<int>? onCountChanged;

  const CommentsSheet({super.key, required this.article, this.onCountChanged});

  static Future<void> show(BuildContext context, NewsArticle article, {ValueChanged<int>? onCountChanged}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CommentsSheet(article: article, onCountChanged: onCountChanged),
    );
  }

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _input = TextEditingController();
  final List<NewsComment> _items = [];
  String? _cursor;
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _myId;
  String? _myRole;
  String? _message;
  Timer? _messageTimer;

  bool get _signedIn => Supabase.instance.client.auth.currentSession != null;

  @override
  void initState() {
    super.initState();
    _myId = Supabase.instance.client.auth.currentUser?.id;
    if (_signedIn) {
      AuthService.instance.getCurrentUserProfile().then((p) {
        if (mounted) setState(() => _myRole = p?['role']?.toString());
      }).catchError((_) {});
    }
    _load();
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    try {
      final res = await CommunityService.instance.comments(widget.article.id, cursor: more ? _cursor : null);
      if (!mounted) return;
      setState(() {
        if (!more) _items.clear();
        _items.addAll(res.items);
        _cursor = res.nextCursor;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
        _loading = false;
        _error = 'Could not load comments.';
      });
      }
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      final c = await CommunityService.instance.addComment(widget.article.id, text);
      _input.clear();
      setState(() => _items.insert(0, c));
      widget.onCountChanged?.call(_items.length);
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not post your comment. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(NewsComment c) async {
    try {
      await CommunityService.instance.deleteComment(c.id);
      setState(() => _items.removeWhere((x) => x.id == c.id));
      widget.onCountChanged?.call(_items.length);
    } catch (_) {
      _snack('Could not delete the comment.');
    }
  }

  Future<void> _report(NewsComment c) async {
    if (!_signedIn) return _snack('Please sign in to report a comment.');
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Why are you reporting this comment?'),
        children: [
          for (final r in reportReasons.entries)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              onPressed: () => Navigator.pop(ctx, r.key),
              child: Text(r.value, style: const TextStyle(fontSize: 15)),
            ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await CommunityService.instance.reportComment(c.id, reason);
      _snack('Thank you. Our editors will check this comment.');
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not send the report. Please try again.');
    }
  }

  Future<void> _block(NewsComment c) async {
    if (!_signedIn) return _snack('Please sign in to block a person.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Block ${c.author}?'),
        content: const Text('You will not see their comments any more. You can unblock them in Settings.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Block')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await CommunityService.instance.block(c.userId);
      if (mounted) setState(() => _items.removeWhere((x) => x.userId == c.userId));
      _snack('${c.author} is blocked.');
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not block this person. Please try again.');
    }
  }

  /// The sheet covers the page's own snack bar, so messages are shown inside the sheet.
  void _snack(String m) {
    if (!mounted) return;
    setState(() => _message = m);
    _messageTimer?.cancel();
    _messageTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _message = null);
    });
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '${d.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(4))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
              child: Row(
                children: [
                  Text('Comments', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  Text('${_items.length}${_cursor != null ? '+' : ''}', style: GoogleFonts.inter(color: Colors.black45, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && _items.isEmpty
                      ? Center(child: Text(_error!, style: GoogleFonts.inter(color: Colors.black54)))
                      : _items.isEmpty
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.forum_outlined, size: 44, color: Colors.black26),
                                const SizedBox(height: 8),
                                Text('Be the first to comment', style: GoogleFonts.inter(color: Colors.black54)),
                              ]),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                              itemCount: _items.length + (_cursor != null ? 1 : 0),
                              separatorBuilder: (_, _) => const SizedBox(height: 12),
                              itemBuilder: (_, i) {
                                if (i == _items.length) {
                                  return TextButton(onPressed: () => _load(more: true), child: const Text('Load more'));
                                }
                                final c = _items[i];
                                final canDelete = c.userId == _myId || _myRole == 'admin' || _myRole == 'editor';
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 17,
                                      backgroundColor: AppColors.greenTint,
                                      child: Text(c.author.isEmpty ? '?' : c.author[0].toUpperCase(), style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppColors.green)),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(children: [
                                            Flexible(child: Text(c.author, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13))),
                                            const SizedBox(width: 6),
                                            Text(_ago(c.createdAt), style: GoogleFonts.inter(fontSize: 11, color: Colors.black45)),
                                          ]),
                                          const SizedBox(height: 2),
                                          Text(c.body, style: GoogleFonts.inter(fontSize: 14, height: 1.35)),
                                        ],
                                      ),
                                    ),
                                    if (canDelete)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.black38),
                                        onPressed: () => _delete(c),
                                      ),
                                    if (c.userId != _myId)
                                      PopupMenuButton<VoidCallback>(
                                        tooltip: 'Report or block',
                                        icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.black45),
                                        onSelected: (action) => action(),
                                        itemBuilder: (_) => [
                                          PopupMenuItem(value: () => _report(c), child: const Text('Report comment')),
                                          PopupMenuItem(value: () => _block(c), child: Text('Block ${c.author}', overflow: TextOverflow.ellipsis)),
                                        ],
                                      ),
                                  ],
                                );
                              },
                            ),
            ),
            if (_message != null)
              Container(
                width: double.infinity,
                color: const Color(0xFF323232),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Text(_message!, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
              ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: _signedIn
                    ? Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _input,
                              inputFormatters: const [TextLimit(1000)],
                              minLines: 1,
                              maxLines: 4,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              decoration: InputDecoration(
                                hintText: 'Write a comment…',
                                filled: true,
                                fillColor: const Color(0xFFF3F4F6),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: const Color(0xFF111827)),
                            onPressed: _sending ? null : _send,
                            icon: _sending
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                          ),
                        ],
                      )
                    : SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const WelcomeScreen()));
                          },
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('Sign in to comment'),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
