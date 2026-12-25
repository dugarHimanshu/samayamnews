import 'package:flutter/material.dart';

import '../../services/community_service.dart';

/// People whose comments this reader has blocked, with a button to unblock them.
class BlockedPeopleScreen extends StatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  State<BlockedPeopleScreen> createState() => _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends State<BlockedPeopleScreen> {
  List<BlockedPerson>? _people;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final people = await CommunityService.instance.blockedPeople();
      if (!mounted) return;
      setState(() {
        _people = people;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _unblock(BlockedPerson p) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await CommunityService.instance.unblock(p.id);
      if (mounted) setState(() => _people = [for (final x in _people!) if (x.id != p.id) x]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not unblock. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked people')),
      body: _failed
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Could not load the list.'),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ]),
            )
          : people == null
              ? const Center(child: CircularProgressIndicator())
              : people.isEmpty
                  ? const Center(child: Text('You have not blocked anyone.'))
                  : ListView(children: [
                      for (final p in people)
                        ListTile(
                          leading: const Icon(Icons.person_off_rounded),
                          title: Text(p.name),
                          trailing: TextButton(onPressed: () => _unblock(p), child: const Text('Unblock')),
                        ),
                    ]),
    );
  }
}
