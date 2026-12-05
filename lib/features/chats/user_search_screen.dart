import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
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

  Future<void> _search(String query) async {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) {
      setState(() => _results = []);
      return;
    }

    setState(() => _loading = true);
    try {
      final myId = _supabase.auth.currentUser!.id;
      final data = await _supabase
          .from('profiles')
          .select('id, username, bio')
          .ilike('username', '%$clean%')
          .neq('id', myId)
          .limit(20);

      if (mounted) {
        setState(() => _results = List.from(data));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openChat(Map user) async {
    final myId = _supabase.auth.currentUser!.id;
    final otherId = user['id'].toString();
    final ids = [myId, otherId]..sort();

    final existing = await _supabase
        .from('chats')
        .select('id')
        .eq('user1_id', ids[0])
        .eq('user2_id', ids[1])
        .maybeSingle();

    String chatId;
    if (existing != null) {
      chatId = existing['id'].toString();
    } else {
      final created = await _supabase
          .from('chats')
          .insert({'user1_id': ids[0], 'user2_id': ids[1]})
          .select('id')
          .single();
      chatId = created['id'].toString();
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chatId,
          otherUserId: otherId,
          otherUsername: user['username'].toString(),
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
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: TextField(
          controller: _searchCtrl,
          autofocus: true,
          onChanged: _search,
          decoration: const InputDecoration(
            hintText: 'Search username...',
            border: InputBorder.none,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _results.isEmpty
          ? Center(
              child: Text(
                _searchCtrl.text.isEmpty
                    ? 'Type a username to start chatting'
                    : 'No users found',
                style: TextStyle(
                  color: isDark ? Colors.white54 : Colors.black45,
                ),
              ),
            )
          : ListView.separated(
              itemCount: _results.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                indent: 72,
                color: (isDark ? Colors.white : Colors.black).withValues(
                  alpha: 0.08,
                ),
              ),
              itemBuilder: (context, i) {
                final user = _results[i] as Map;
                final username = user['username'].toString();
                return ListTile(
                  onTap: () => _openChat(user),
                  leading: CircleAvatar(
                    backgroundColor: FluxTheme.accent,
                    child: Text(
                      username[0].toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    username,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    (user['bio'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            ),
    );
  }
}
