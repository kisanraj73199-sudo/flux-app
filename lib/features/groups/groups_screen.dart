import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/flux_avatar.dart';
import 'group_chat_screen.dart';

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  final _supabase = Supabase.instance.client;

  StreamSubscription? _membersSub;
  StreamSubscription? _groupsSub;
  StreamSubscription? _groupMsgsSub;

  Set _myGroupIds = {};
  List _allGroups = [];
  Map _unreadByGroup = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final myId = _supabase.auth.currentUser!.id;

    _membersSub = _supabase
        .from('group_members')
        .stream(primaryKey: ['id'])
        .eq('user_id', myId)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() {
              _myGroupIds = rows.map((m) => m['group_id'].toString()).toSet();
              _loading = false;
            });
          },
          onError: (_) {
            if (mounted && _loading) setState(() => _loading = false);
          },
        );

    _groupsSub = _supabase
        .from('groups')
        .stream(primaryKey: ['id'])
        .order('last_message_at', ascending: false)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() {
              _allGroups = List.from(rows);
              _loading = false;
            });
          },
          onError: (_) {
            if (mounted && _loading) setState(() => _loading = false);
          },
        );

    _groupMsgsSub = _supabase
        .from('group_messages')
        .stream(primaryKey: ['id'])
        .listen((rows) {
          if (!mounted) return;
          final counts = {};
          for (final m in rows) {
            if (m['sender_id'] == myId || m['is_deleted'] == true) continue;
            final readBy = ((m['read_by'] as List?) ?? [])
                .map((e) => e.toString())
                .toList();
            if (!readBy.contains(myId)) {
              final gid = m['group_id'].toString();
              counts[gid] = ((counts[gid] ?? 0) as int) + 1;
            }
          }
          setState(() => _unreadByGroup = counts);
        }, onError: (_) {});
  }

  @override
  void dispose() {
    _membersSub?.cancel();
    _groupsSub?.cancel();
    _groupMsgsSub?.cancel();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _togglePinGroup(String groupId, List currentPinned) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(currentPinned.map((e) => e.toString()));
    final wasPinned = updated.contains(myId);
    if (wasPinned) {
      updated.remove(myId);
    } else {
      updated.add(myId);
    }
    try {
      await _supabase
          .from('groups')
          .update({'pinned_by': updated})
          .eq('id', groupId);
      _showSnack(wasPinned ? 'Group unpinned' : 'Group pinned to top');
    } catch (_) {
      _showSnack('Pin update nahi ho paya');
    }
  }

  Future<void> _toggleMuteGroup(String groupId, List currentMuted) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(currentMuted.map((e) => e.toString()));
    final wasMuted = updated.contains(myId);
    if (wasMuted) {
      updated.remove(myId);
    } else {
      updated.add(myId);
    }
    try {
      await _supabase
          .from('groups')
          .update({'muted_by': updated})
          .eq('id', groupId);
      _showSnack(wasMuted ? 'Group unmuted' : 'Group muted');
    } catch (_) {
      _showSnack('Mute update nahi ho paya');
    }
  }

  Future<void> _confirmLeaveOrDeleteGroup(
    String groupId,
    String groupName,
    bool isCreator,
  ) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isCreator ? 'Delete $groupName?' : 'Exit $groupName?'),
        content: Text(
          isCreator
              ? 'Group aur uske saare messages permanently delete ho jayenge.'
              : 'Aap is group se bahar nikal jayenge.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isCreator ? 'Delete' : 'Exit'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    if (isCreator) {
      await _supabase.from('group_messages').delete().eq('group_id', groupId);
      await _supabase.from('group_members').delete().eq('group_id', groupId);
      await _supabase.from('groups').delete().eq('id', groupId);
      _showSnack('Group deleted');
    } else {
      await _supabase
          .from('group_members')
          .delete()
          .eq('group_id', groupId)
          .eq('user_id', myId);
      _showSnack('Exited $groupName');
    }
  }

  void _showGroupActions({
    required String groupId,
    required String groupName,
    required bool isPinned,
    required bool isMuted,
    required bool isCreator,
    required List pinnedBy,
    required List mutedBy,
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
                groupName,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ListTile(
              leading: Icon(
                isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              ),
              title: Text(isPinned ? 'Unpin Group' : 'Pin Group'),
              onTap: () {
                Navigator.pop(ctx);
                _togglePinGroup(groupId, pinnedBy);
              },
            ),
            ListTile(
              leading: Icon(
                isMuted
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
              ),
              title: Text(
                isMuted ? 'Unmute Notifications' : 'Mute Notifications',
              ),
              onTap: () {
                Navigator.pop(ctx);
                _toggleMuteGroup(groupId, mutedBy);
              },
            ),
            Divider(
              height: 1,
              color: (isDark ? Colors.white : Colors.black).withValues(
                alpha: 0.08,
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.exit_to_app_rounded,
                color: Colors.redAccent,
              ),
              title: Text(
                isCreator ? 'Delete Group' : 'Exit Group',
                style: const TextStyle(color: Colors.redAccent),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _confirmLeaveOrDeleteGroup(groupId, groupName, isCreator);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateGroupDialog() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;

    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final selectedIds = <String>{};

    final profilesData = await _supabase
        .from('profiles')
        .select('id, username, avatar_url')
        .neq('id', myId)
        .order('username');
    final allUsers = List.from(profilesData);

    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF16161E) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.black26,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'New Group',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        hintText: 'Group Name',
                        filled: true,
                        fillColor: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.06),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      decoration: InputDecoration(
                        hintText: 'Description (optional)',
                        filled: true,
                        fillColor: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.06),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Select Members (${selectedIds.length})',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: ListView.builder(
                        itemCount: allUsers.length,
                        itemBuilder: (_, i) {
                          final u = allUsers[i] as Map;
                          final uid = u['id'].toString();
                          final uname = (u['username'] ?? 'User').toString();
                          final avatar = u['avatar_url']?.toString();
                          final checked = selectedIds.contains(uid);

                          return CheckboxListTile(
                            value: checked,
                            activeColor: FluxTheme.accent,
                            secondary: FluxAvatar(
                              avatarUrl: avatar,
                              name: uname,
                              radius: 20,
                            ),
                            title: Text(uname),
                            onChanged: (val) {
                              setModalState(() {
                                if (val == true) {
                                  selectedIds.add(uid);
                                } else {
                                  selectedIds.remove(uid);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FluxTheme.accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () async {
                          final gName = nameCtrl.text.trim();
                          if (gName.isEmpty) return;

                          final group = await _supabase
                              .from('groups')
                              .insert({
                                'name': gName,
                                'description': descCtrl.text.trim(),
                                'created_by': myId,
                                'last_message': 'Group created',
                                'last_message_at': DateTime.now()
                                    .toUtc()
                                    .toIso8601String(),
                              })
                              .select('id')
                              .single();

                          final groupId = group['id'].toString();
                          final rows = [
                            {
                              'group_id': groupId,
                              'user_id': myId,
                              'role': 'admin',
                            },
                            ...selectedIds.map(
                              (uid) => {
                                'group_id': groupId,
                                'user_id': uid,
                                'role': 'member',
                              },
                            ),
                          ];
                          await _supabase.from('group_members').insert(rows);

                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text(
                          'Create Group',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatTime(dynamic rawTime) {
    if (rawTime == null) return '';
    final dt = DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null) return '';
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final p = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $p';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myId = _supabase.auth.currentUser?.id ?? '';

    final myGroups = _allGroups.where((g) {
      final map = g as Map;
      return _myGroupIds.contains(map['id'].toString());
    }).toList();

    myGroups.sort((a, b) {
      final mapA = a as Map;
      final mapB = b as Map;
      final pinA = ((mapA['pinned_by'] as List?) ?? [])
          .map((e) => e.toString())
          .contains(myId);
      final pinB = ((mapB['pinned_by'] as List?) ?? [])
          .map((e) => e.toString())
          .contains(myId);
      if (pinA && !pinB) return -1;
      if (!pinA && pinB) return 1;
      final tA = (mapA['last_message_at'] ?? '').toString();
      final tB = (mapB['last_message_at'] ?? '').toString();
      return tB.compareTo(tA);
    });

    return Stack(
      children: [
        if (_loading && myGroups.isEmpty)
          const Center(child: CircularProgressIndicator())
        else if (myGroups.isEmpty)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.groups_outlined,
                  size: 54,
                  color: isDark ? Colors.white24 : Colors.black26,
                ),
                const SizedBox(height: 10),
                Text(
                  'No groups yet',
                  style: TextStyle(
                    fontSize: 15.5,
                    color: isDark ? Colors.white54 : Colors.black45,
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _showCreateGroupDialog,
                  icon: const Icon(Icons.group_add_rounded, size: 18),
                  label: const Text('Create Group'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: FluxTheme.accent,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(0, 96, 0, 120),
            itemCount: myGroups.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              indent: 78,
              endIndent: 16,
              color: (isDark ? Colors.white : Colors.black).withValues(
                alpha: isDark ? 0.08 : 0.06,
              ),
            ),
            itemBuilder: (context, i) {
              final g = myGroups[i] as Map;
              final groupId = g['id'].toString();
              final name = (g['name'] ?? 'Group').toString();
              final avatarUrl = g['avatar_url']?.toString();
              final lastMsg = (g['last_message'] ?? '').toString();
              final timeText = _formatTime(g['last_message_at']);
              final unreadCount = (_unreadByGroup[groupId] ?? 0) as int;
              final pinnedBy = (g['pinned_by'] as List?) ?? [];
              final mutedBy = (g['muted_by'] as List?) ?? [];
              final isPinned = pinnedBy.map((e) => e.toString()).contains(myId);
              final isMuted = mutedBy.map((e) => e.toString()).contains(myId);
              final isCreator = g['created_by']?.toString() == myId;

              return GestureDetector(
                onSecondaryTap: () => _showGroupActions(
                  groupId: groupId,
                  groupName: name,
                  isPinned: isPinned,
                  isMuted: isMuted,
                  isCreator: isCreator,
                  pinnedBy: pinnedBy,
                  mutedBy: mutedBy,
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: FluxAvatar(
                    avatarUrl: avatarUrl,
                    name: name,
                    radius: 25,
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15.5,
                                ),
                              ),
                            ),
                            if (isMuted)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Icon(
                                  Icons.notifications_off_rounded,
                                  size: 14,
                                  color: isDark
                                      ? Colors.white38
                                      : Colors.black38,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        timeText,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: unreadCount > 0
                              ? FluxTheme.accentGlow
                              : (isDark ? Colors.white54 : Colors.black45),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            lastMsg.isEmpty ? 'Tap to open group' : lastMsg,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: unreadCount > 0
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: unreadCount > 0
                                  ? (isDark ? Colors.white : Colors.black87)
                                  : (isDark ? Colors.white60 : Colors.black54),
                            ),
                          ),
                        ),
                        if (isPinned)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(
                              Icons.push_pin_rounded,
                              size: 14,
                              color: isDark ? Colors.white54 : Colors.black45,
                            ),
                          ),
                        if (unreadCount > 0)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: FluxTheme.accent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              unreadCount > 99 ? '99+' : '$unreadCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  onLongPress: () => _showGroupActions(
                    groupId: groupId,
                    groupName: name,
                    isPinned: isPinned,
                    isMuted: isMuted,
                    isCreator: isCreator,
                    pinnedBy: pinnedBy,
                    mutedBy: mutedBy,
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          GroupChatScreen(groupId: groupId, groupName: name),
                    ),
                  ),
                ),
              );
            },
          ),
        Positioned(
          right: 18,
          bottom: 92,
          child: FloatingActionButton(
            heroTag: 'create_group_fab',
            backgroundColor: FluxTheme.accent,
            foregroundColor: Colors.white,
            onPressed: _showCreateGroupDialog,
            child: const Icon(Icons.group_add_rounded),
          ),
        ),
      ],
    );
  }
}
