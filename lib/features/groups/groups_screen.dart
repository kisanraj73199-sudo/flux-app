import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import 'group_chat_screen.dart';

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  final _supabase = Supabase.instance.client;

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
                            secondary: CircleAvatar(
                              backgroundColor: FluxTheme.accent,
                              backgroundImage:
                                  (avatar != null && avatar.isNotEmpty)
                                  ? NetworkImage(avatar)
                                  : null,
                              child: (avatar == null || avatar.isEmpty)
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
    final myId = _supabase.auth.currentUser!.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        StreamBuilder(
          stream: _supabase
              .from('group_members')
              .stream(primaryKey: ['id'])
              .eq('user_id', myId),
          builder: (context, memberSnap) {
            if (!memberSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final memberships = memberSnap.data as List;
            final myGroupIds = memberships
                .map((m) => (m as Map)['group_id'].toString())
                .toSet();

            if (myGroupIds.isEmpty) {
              return Center(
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
              );
            }

            return StreamBuilder(
              stream: _supabase
                  .from('groups')
                  .stream(primaryKey: ['id'])
                  .order('last_message_at', ascending: false),
              builder: (context, groupSnap) {
                if (!groupSnap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final allGroups = groupSnap.data as List;
                final myGroups = allGroups.where((g) {
                  final map = g as Map;
                  return myGroupIds.contains(map['id'].toString());
                }).toList();

                return ListView.separated(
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

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      leading: CircleAvatar(
                        radius: 25,
                        backgroundColor: FluxTheme.accent,
                        backgroundImage:
                            (avatarUrl != null && avatarUrl.isNotEmpty)
                            ? NetworkImage(avatarUrl)
                            : null,
                        child: (avatarUrl == null || avatarUrl.isEmpty)
                            ? Text(
                                name.isNotEmpty ? name[0].toUpperCase() : 'G',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              )
                            : null,
                      ),
                      title: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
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
                          Text(
                            timeText,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? Colors.white54 : Colors.black45,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        lastMsg.isEmpty ? 'Tap to open group' : lastMsg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GroupChatScreen(
                            groupId: groupId,
                            groupName: name,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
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
