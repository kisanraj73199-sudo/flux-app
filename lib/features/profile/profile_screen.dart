import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/glass_container.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _supabase = Supabase.instance.client;
  String _username = '...';
  String _bio = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final myId = _supabase.auth.currentUser!.id;
    final data = await _supabase
        .from('profiles')
        .select('username, bio')
        .eq('id', myId)
        .maybeSingle();

    if (mounted) {
      setState(() {
        _username = (data?['username'] ?? 'user').toString();
        _bio = (data?['bio'] ?? '').toString();
        _loading = false;
      });
    }
  }

  Future<void> _showRenameDialog() async {
    final ctrl = TextEditingController(text: _username);
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Change Username'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'New username',
              prefixText: '@',
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final newName = ctrl.text.trim().toLowerCase();
                      if (newName == _username) {
                        Navigator.pop(ctx);
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        await _supabase.rpc(
                          'rename_username',
                          params: {'new_username': newName},
                        );
                        await _supabase.auth.refreshSession();
                        if (mounted) {
                          setState(() => _username = newName);
                          Navigator.pop(ctx);
                          _showMsg('Username updated to @$newName');
                        }
                      } catch (e) {
                        setDialogState(() => saving = false);
                        _showMsg(
                          e
                              .toString()
                              .replaceAll('PostgrestException(message: ', '')
                              .split(',')
                              .first,
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: FluxTheme.accent,
                foregroundColor: Colors.white,
              ),
              child: saving
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBioDialog() async {
    final ctrl = TextEditingController(text: _bio);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Bio'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'Write something about you...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newBio = ctrl.text.trim();
              final myId = _supabase.auth.currentUser!.id;
              await _supabase
                  .from('profiles')
                  .update({'bio': newBio})
                  .eq('id', myId);
              if (mounted) {
                setState(() => _bio = newBio);
                Navigator.pop(ctx);
                _showMsg('Bio updated');
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: FluxTheme.accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 108, 18, 112),
      children: [
        Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: FluxTheme.accent,
            child: Text(
              _username.isNotEmpty ? _username[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '@$_username',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          _bio.isEmpty ? 'No bio yet' : _bio,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: isDark ? Colors.white60 : Colors.black54,
          ),
        ),
        const SizedBox(height: 26),
        GlassContainer(
          isCrystal: true,
          borderRadius: 24,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              ListTile(
                onTap: _showRenameDialog,
                leading: const Icon(Icons.alternate_email_rounded),
                title: const Text('Change Username'),
                subtitle: Text('@$_username'),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
              Divider(
                height: 1,
                indent: 56,
                color: (isDark ? Colors.white : Colors.black).withValues(
                  alpha: 0.08,
                ),
              ),
              ListTile(
                onTap: _showBioDialog,
                leading: const Icon(Icons.edit_note_rounded),
                title: const Text('Edit Bio'),
                subtitle: Text(
                  _bio.isEmpty ? 'Add a bio' : _bio,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed: () => _supabase.auth.signOut(),
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: const Text('Logout'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
      ],
    );
  }
}
