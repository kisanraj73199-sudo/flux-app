import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/full_screen_image_viewer.dart';
import '../../shared/widgets/glass_container.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _supabase = Supabase.instance.client;
  final _picker = ImagePicker();
  String _username = '...';
  String _bio = '';
  String? _avatarUrl;
  bool _loading = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final myId = _supabase.auth.currentUser!.id;
    final data = await _supabase
        .from('profiles')
        .select('username, bio, avatar_url')
        .eq('id', myId)
        .maybeSingle();

    if (mounted) {
      setState(() {
        _username = (data?['username'] ?? 'user').toString();
        _bio = (data?['bio'] ?? '').toString();
        _avatarUrl = data?['avatar_url']?.toString();
        _loading = false;
      });
    }
  }

  void _showAvatarOptions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPhoto = _avatarUrl != null && _avatarUrl!.isNotEmpty;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1A1A22) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Profile Photo',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(hasPhoto ? 'Change Photo' : 'Upload Photo'),
              onTap: () {
                Navigator.pop(ctx);
                _pickAndUploadAvatar();
              },
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Remove Photo',
                  style: TextStyle(color: Colors.redAccent),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _removeAvatar();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
      maxWidth: 800,
    );
    if (picked == null) return;

    setState(() => _uploading = true);
    try {
      final myId = _supabase.auth.currentUser!.id;
      final bytes = await picked.readAsBytes();
      final path = 'avatars/$myId.jpg';

      await _supabase.storage
          .from('flux-media')
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              upsert: true,
              contentType: 'image/jpeg',
            ),
          );

      final publicUrl =
          '${_supabase.storage.from('flux-media').getPublicUrl(path)}?t=${DateTime.now().millisecondsSinceEpoch}';

      await _supabase
          .from('profiles')
          .update({'avatar_url': publicUrl})
          .eq('id', myId);

      if (mounted) {
        setState(() => _avatarUrl = publicUrl);
        _showMsg('Profile photo updated');
      }
    } catch (_) {
      _showMsg('Upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _removeAvatar() async {
    setState(() => _uploading = true);
    try {
      final myId = _supabase.auth.currentUser!.id;
      await _supabase
          .from('profiles')
          .update({'avatar_url': null})
          .eq('id', myId);

      try {
        await _supabase.storage.from('flux-media').remove([
          'avatars/$myId.jpg',
        ]);
      } catch (_) {}

      if (mounted) {
        setState(() => _avatarUrl = null);
        _showMsg('Profile photo removed');
      }
    } catch (_) {
      _showMsg('Could not remove photo.');
    } finally {
      if (mounted) setState(() => _uploading = false);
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
          child: Stack(
            children: [
              GestureDetector(
                onTap: () {
                  if (_avatarUrl != null && _avatarUrl!.isNotEmpty) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FullScreenImageViewer(
                          imageUrl: _avatarUrl!,
                          title: '@$_username',
                        ),
                      ),
                    );
                  } else {
                    _showAvatarOptions();
                  }
                },
                child: CircleAvatar(
                  radius: 48,
                  backgroundColor: FluxTheme.accent,
                  backgroundImage:
                      (_avatarUrl != null && _avatarUrl!.isNotEmpty)
                      ? NetworkImage(_avatarUrl!)
                      : null,
                  child: (_avatarUrl == null || _avatarUrl!.isEmpty)
                      ? Text(
                          _username.isNotEmpty
                              ? _username[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  onTap: _uploading ? null : _showAvatarOptions,
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: FluxTheme.accent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark ? Colors.black : Colors.white,
                        width: 2.5,
                      ),
                    ),
                    child: _uploading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.camera_alt_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                  ),
                ),
              ),
            ],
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
