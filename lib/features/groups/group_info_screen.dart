import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/full_screen_image_viewer.dart';

class GroupInfoScreen extends StatefulWidget {
  final String groupId;
  final String groupName;

  const GroupInfoScreen({
    super.key,
    required this.groupId,
    required this.groupName,
  });

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  final _supabase = Supabase.instance.client;
  final _picker = ImagePicker();
  bool _uploadingDp = false;

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _changeGroupDp() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
      maxWidth: 900,
    );
    if (picked == null) return;
    setState(() => _uploadingDp = true);
    try {
      final bytes = await picked.readAsBytes();
      final path =
          'group_avatars/${widget.groupId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _supabase.storage
          .from('flux-media')
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      final url = _supabase.storage.from('flux-media').getPublicUrl(path);
      await _supabase
          .from('groups')
          .update({'avatar_url': url})
          .eq('id', widget.groupId);
      _showSnack('Group photo updated');
    } catch (_) {
      _showSnack('Failed to update photo');
    } finally {
      if (mounted) setState(() => _uploadingDp = false);
    }
  }

  Future<void> _editGroupDetails(String currentName, String currentDesc) async {
    final nameCtrl = TextEditingController(text: currentName);
    final descCtrl = TextEditingController(text: currentDesc);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Group Info'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Group Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: FluxTheme.accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || nameCtrl.text.trim().isEmpty) return;
    await _supabase
        .from('groups')
        .update({
          'name': nameCtrl.text.trim(),
          'description': descCtrl.text.trim(),
        })
        .eq('id', widget.groupId);
    _showSnack('Group info updated');
  }

  Future<void> _showAddMemberSheet(Set<String> existingUserIds) async {
    final profilesData = await _supabase
        .from('profiles')
        .select('id, username, avatar_url')
        .order('username');
    final available = (profilesData as List).where((u) {
      return !existingUserIds.contains((u as Map)['id'].toString());
    }).toList();

    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Add Member',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (available.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('All users are already in this group'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: available.length,
                  itemBuilder: (_, i) {
                    final u = available[i] as Map;
                    final uid = u['id'].toString();
                    final uname = (u['username'] ?? 'User').toString();
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: FluxTheme.accent,
                        child: Text(
                          uname.isNotEmpty ? uname[0].toUpperCase() : '?',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(uname),
                      trailing: const Icon(Icons.person_add_rounded),
                      onTap: () async {
                        Navigator.pop(ctx);
                        await _supabase.from('group_members').insert({
                          'group_id': widget.groupId,
                          'user_id': uid,
                          'role': 'member',
                        });
                        _showSnack('@$uname added');
                      },
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showMemberActions({
    required String memberRowId,
    required String username,
    required String currentRole,
    required bool amIMainAdmin,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '@$username',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (amIMainAdmin && currentRole != 'admin')
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(
                  currentRole == 'co_admin'
                      ? 'Dismiss as Co-Admin'
                      : 'Make Co-Admin',
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final newRole = currentRole == 'co_admin'
                      ? 'member'
                      : 'co_admin';
                  await _supabase
                      .from('group_members')
                      .update({'role': newRole})
                      .eq('id', memberRowId);
                  _showSnack(
                    newRole == 'co_admin'
                        ? '@$username is now Co-Admin'
                        : '@$username is now Member',
                  );
                },
              ),
            if (currentRole != 'admin')
              ListTile(
                leading: const Icon(
                  Icons.person_remove_outlined,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Remove from Group',
                  style: TextStyle(color: Colors.redAccent),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _supabase
                      .from('group_members')
                      .delete()
                      .eq('id', memberRowId);
                  _showSnack('@$username removed');
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _exitGroup() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    await _supabase
        .from('group_members')
        .delete()
        .eq('group_id', widget.groupId)
        .eq('user_id', myId);
    if (mounted) {
      Navigator.pop(context);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = _supabase.auth.currentUser!.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark
        ? const Color(0xFF1A1A22)
        : Colors.black.withValues(alpha: 0.05);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: (isDark ? Colors.black : Colors.white).withValues(
          alpha: 0.7,
        ),
        elevation: 0,
        title: const Text('Group Info'),
      ),
      body: StreamBuilder(
        stream: _supabase
            .from('groups')
            .stream(primaryKey: ['id'])
            .eq('id', widget.groupId),
        builder: (context, groupSnap) {
          final gRows = (groupSnap.data as List?) ?? [];
          final group = gRows.isNotEmpty ? gRows.first as Map : null;
          final name = group?['name']?.toString() ?? widget.groupName;
          final desc = (group?['description'] ?? '').toString();
          final avatarUrl = group?['avatar_url']?.toString();
          final onlyAdminsSend = group?['only_admins_can_send'] == true;
          final hideMembers = group?['hide_members'] == true;

          return StreamBuilder(
            stream: _supabase
                .from('group_members')
                .stream(primaryKey: ['id'])
                .eq('group_id', widget.groupId),
            builder: (context, memSnap) {
              final members = (memSnap.data as List?) ?? [];
              String myRole = 'member';
              for (final m in members) {
                final map = m as Map;
                if (map['user_id'] == myId) {
                  myRole = (map['role'] ?? 'member').toString();
                  break;
                }
              }
              final isAdminOrCo = myRole == 'admin' || myRole == 'co_admin';
              final isMainAdmin = myRole == 'admin';
              final existingIds = members
                  .map((m) => (m as Map)['user_id'].toString())
                  .toSet();

              final visibleMembers = (hideMembers && !isAdminOrCo)
                  ? members.where((m) {
                      final map = m as Map;
                      return map['user_id'] == myId ||
                          map['role'] == 'admin' ||
                          map['role'] == 'co_admin';
                    }).toList()
                  : members;

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                children: [
                  Center(
                    child: Stack(
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (avatarUrl != null && avatarUrl.isNotEmpty) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FullScreenImageViewer(
                                    imageUrl: avatarUrl,
                                    title: name,
                                  ),
                                ),
                              );
                            }
                          },
                          child: CircleAvatar(
                            radius: 52,
                            backgroundColor: FluxTheme.accent,
                            backgroundImage:
                                (avatarUrl != null && avatarUrl.isNotEmpty)
                                ? NetworkImage(avatarUrl)
                                : null,
                            child: (avatarUrl == null || avatarUrl.isEmpty)
                                ? Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase()
                                        : 'G',
                                    style: const TextStyle(
                                      fontSize: 40,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        if (isAdminOrCo)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: GestureDetector(
                              onTap: _uploadingDp ? null : _changeGroupDp,
                              child: CircleAvatar(
                                radius: 18,
                                backgroundColor: FluxTheme.accentGlow,
                                child: _uploadingDp
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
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
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (isAdminOrCo)
                        IconButton(
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          onPressed: () => _editGroupDetails(name, desc),
                        ),
                    ],
                  ),
                  if (desc.isNotEmpty)
                    Text(
                      desc,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  const SizedBox(height: 18),

                  // Admin & Co-Admin Controls
                  if (isAdminOrCo) ...[
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          SwitchListTile(
                            secondary: const Icon(Icons.lock_outline_rounded),
                            title: const Text('Only Admins Can Send'),
                            subtitle: const Text(
                              'Stop normal members from sending messages',
                            ),
                            activeColor: FluxTheme.accentGlow,
                            value: onlyAdminsSend,
                            onChanged: (val) async {
                              await _supabase
                                  .from('groups')
                                  .update({'only_admins_can_send': val})
                                  .eq('id', widget.groupId);
                            },
                          ),
                          Divider(
                            height: 1,
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                          ),
                          SwitchListTile(
                            secondary: const Icon(
                              Icons.visibility_off_outlined,
                            ),
                            title: const Text('Hide Members List'),
                            subtitle: const Text(
                              'Members cannot see other members',
                            ),
                            activeColor: FluxTheme.accentGlow,
                            value: hideMembers,
                            onChanged: (val) async {
                              await _supabase
                                  .from('groups')
                                  .update({'hide_members': val})
                                  .eq('id', widget.groupId);
                            },
                          ),
                          Divider(
                            height: 1,
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                          ),
                          ListTile(
                            leading: const Icon(
                              Icons.person_add_alt_1_rounded,
                              color: FluxTheme.accentGlow,
                            ),
                            title: const Text('Add Member'),
                            onTap: () => _showAddMemberSheet(existingIds),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],

                  // Members List
                  Text(
                    hideMembers && !isAdminOrCo
                        ? 'Admins (Members list hidden by Admin)'
                        : 'Members (${members.length})',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: visibleMembers.map((m) {
                        final map = m as Map;
                        final uid = map['user_id'].toString();
                        final role = (map['role'] ?? 'member').toString();
                        final rowId = map['id'].toString();

                        return FutureBuilder(
                          future: _supabase
                              .from('profiles')
                              .select('username, avatar_url')
                              .eq('id', uid)
                              .maybeSingle(),
                          builder: (_, snap) {
                            final u = snap.data as Map?;
                            final uname = u?['username']?.toString() ?? '...';
                            final av = u?['avatar_url']?.toString();
                            final isMe = uid == myId;

                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: FluxTheme.accent,
                                backgroundImage: (av != null && av.isNotEmpty)
                                    ? NetworkImage(av)
                                    : null,
                                child: (av == null || av.isEmpty)
                                    ? Text(
                                        uname.isNotEmpty
                                            ? uname[0].toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      )
                                    : null,
                              ),
                              title: Text(isMe ? '$uname (You)' : uname),
                              trailing: role != 'member'
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: FluxTheme.accent.withValues(
                                          alpha: 0.22,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        role == 'admin' ? 'Admin' : 'Co-Admin',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: FluxTheme.accentGlow,
                                        ),
                                      ),
                                    )
                                  : null,
                              onTap: (isAdminOrCo && !isMe)
                                  ? () => _showMemberActions(
                                      memberRowId: rowId,
                                      username: uname,
                                      currentRole: role,
                                      amIMainAdmin: isMainAdmin,
                                    )
                                  : null,
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: ListTile(
                      leading: const Icon(
                        Icons.exit_to_app_rounded,
                        color: Colors.redAccent,
                      ),
                      title: const Text(
                        'Exit Group',
                        style: TextStyle(color: Colors.redAccent),
                      ),
                      onTap: _exitGroup,
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
