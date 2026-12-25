// screens/admin/reported_comments_screen.dart
//
// Editors / admins: comments that readers reported. Keep the comment or delete it.

import 'package:flutter/material.dart';
import 'package:news_app/utils/app_colors.dart';

import '../../services/api_client.dart';
import '../../services/community_service.dart';

class ReportedCommentsScreen extends StatefulWidget {
  const ReportedCommentsScreen({super.key});

  @override
  State<ReportedCommentsScreen> createState() => _ReportedCommentsScreenState();
}

class _ReportedCommentsScreenState extends State<ReportedCommentsScreen> {
  final _svc = CommunityService.instance;
  List<ReportedComment>? _items;
  bool _failed = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _svc.reportedComments();
      if (!mounted) return;
      setState(() {
        _items = items;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _finish(ReportedComment c, Future<void> Function(String) action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy.add(c.id));
    try {
      await action(c.id);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      if (mounted) setState(() => _items = [for (final x in _items!) if (x.id != c.id) x]);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      _load(); // someone else may have handled it already
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Something went wrong. Please try again.')));
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Reported comments')),
      body: _failed
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Could not load reported comments.'),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ]),
            )
          : items == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: items.isEmpty
                      ? ListView(children: const [
                          Padding(padding: EdgeInsets.only(top: 160), child: Center(child: Text('No reported comments.'))),
                        ])
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (_, i) => _card(items[i]),
                        ),
                ),
    );
  }

  Widget _card(ReportedComment c) {
    final busy = _busy.contains(c.id);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.author, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(c.body, style: const TextStyle(fontSize: 15, height: 1.35)),
            const SizedBox(height: 8),
            Text('On: ${c.articleTitle}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
            const SizedBox(height: 4),
            Text(
              '${c.reports} ${c.reports == 1 ? 'report' : 'reports'}: ${c.reasons.map((r) => reportReasons[r] ?? r).join(', ')}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.error),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton(onPressed: busy ? null : () => _finish(c, _svc.keepComment, 'Comment kept.'), child: const Text('Keep')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.error),
                  onPressed: busy ? null : () => _finish(c, _svc.deleteComment, 'Comment deleted.'),
                  child: const Text('Delete'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
