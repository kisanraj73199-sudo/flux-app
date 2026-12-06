import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/flux_avatar.dart';
import 'chat_screen.dart';

class UserSearchScreen extends StatefulWidget {
  const UserSearchScreen({super.key});

  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends State<UserSearchScreen> {
  final _searchCtrl = TextEditingController();
  final _supabase = Supabase.instance.client;
  List _results = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _searchUsers('');
  }

  Future<void> _searchUsers(String query) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    setState(() => _loading = true);
    try {
      var req = _supabase
          .from('profiles')
          .select('id, username, bio, avatar_url')
          .neq('id', myId);

      if (query.trim().isNotEmpty) {
        req = req.ilike('username', '%${query.trim()}%');
      }

      final data = await req.order('username').limit(30);
      if (mounted) {
        setState(() {
          _results = List.from(data);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openOrCreateChat(Map<String, dynamic> user) async {
    final myId = _supabase.auth.currentUser!.id;
    final otherId = user['id'].toString();
    final otherUsername = (user['username'] ?? 'User').toString();

    final existing = await _supabase
        .from('chats')
        .select('id')
        .or(
          'and(user1_id.eq.$myId,user2_id.eq.$otherId),and(user1_id.eq.$otherId,user2_id.eq.$myId)',
        )
        .maybeSingle();

    String chatId;
    if (existing != null) {
      chatId = existing['id'].toString();
    } else {
      final inserted = await _supabase
          .from('chats')
          .insert({
            'user1_id': myId,
            'user2_id': otherId,
            'last_message': '',
            'last_message_at': DateTime.now().toUtc().toIso8601String(),
          })
          .select('id')
          .single();
      chatId = inserted['id'].toString();
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chatId,
          otherUserId: otherId,
          otherUsername: otherUsername,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: (isDark ? Colors.black : Colors.white).withValues(
          alpha: 0.7,
        ),
        elevation: 0,
        title: TextField(
          controller: _searchCtrl,
          autofocus: true,
          onChanged: _searchUsers,
          decoration: const InputDecoration(
            hintText: 'Search username...',
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_searchCtrl.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _searchCtrl.clear();
                _searchUsers('');
              },
            ),
        ],
      ),
      body: _loading && _results.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _results.isEmpty
          ? Center(
              child: Text(
                'No users found',
                style: TextStyle(
                  color: isDark ? Colors.white54 : Colors.black45,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _results.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                indent: 74,
                color: (isDark ? Colors.white : Colors.black).withValues(
                  alpha: 0.07,
                ),
              ),
              itemBuilder: (context, i) {
                final user = _results[i];
                final username = (user['username'] ?? 'User').toString();
                final bio = (user['bio'] ?? '').toString();
                final avatarUrl = user['avatar_url']?.toString();

                return ListTile(
                  leading: FluxAvatar(
                    avatarUrl: avatarUrl,
                    name: username,
                    radius: 22,
                  ),
                  title: Text(
                    username,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: bio.isNotEmpty
                      ? Text(bio, maxLines: 1, overflow: TextOverflow.ellipsis)
                      : null,
                  onTap: () => _openOrCreateChat(user),
                );
              },
            ),
    );
  }
}
