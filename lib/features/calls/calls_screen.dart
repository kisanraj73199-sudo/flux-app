import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import 'call_screen.dart';

class CallsScreen extends StatelessWidget {
  const CallsScreen({super.key});

  String _formatTime(dynamic rawTime) {
    if (rawTime == null) return '';
    final dt = DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day}/${dt.month}, $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final supabase = Supabase.instance.client;
    final myId = supabase.auth.currentUser!.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return StreamBuilder(
      stream: supabase
          .from('calls')
          .stream(primaryKey: ['id'])
          .order('created_at', ascending: false),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final allCalls = snapshot.data as List;
        final myCalls = allCalls.where((c) {
          final map = c as Map;
          return map['caller_id'] == myId || map['receiver_id'] == myId;
        }).toList();

        if (myCalls.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.call_outlined,
                  size: 52,
                  color: isDark ? Colors.white24 : Colors.black26,
                ),
                const SizedBox(height: 10),
                Text(
                  'No call history yet',
                  style: TextStyle(
                    fontSize: 15,
                    color: isDark ? Colors.white54 : Colors.black45,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(0, 96, 0, 112),
          itemCount: myCalls.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            indent: 76,
            endIndent: 16,
            color: (isDark ? Colors.white : Colors.black).withValues(
              alpha: isDark ? 0.08 : 0.06,
            ),
          ),
          itemBuilder: (context, i) {
            final call = myCalls[i] as Map;
            final isOutgoing = call['caller_id'] == myId;
            final otherId = isOutgoing
                ? call['receiver_id'].toString()
                : call['caller_id'].toString();
            final isVideo = call['call_type'] == 'video';
            final status = (call['status'] ?? '').toString();
            final isMissed =
                !isOutgoing && (status == 'declined' || status == 'missed');

            return FutureBuilder(
              future: supabase
                  .from('profiles')
                  .select('username, avatar_url')
                  .eq('id', otherId)
                  .maybeSingle(),
              builder: (context, userSnap) {
                final user = userSnap.data as Map?;
                final username = user?['username']?.toString() ?? '...';
                final avatarUrl = user?['avatar_url']?.toString();

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: CircleAvatar(
                    radius: 24,
                    backgroundColor: FluxTheme.accent,
                    backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                        ? NetworkImage(avatarUrl)
                        : null,
                    child: (avatarUrl == null || avatarUrl.isEmpty)
                        ? Text(
                            username.isNotEmpty
                                ? username[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                  title: Text(
                    username,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isMissed ? Colors.redAccent : null,
                    ),
                  ),
                  subtitle: Row(
                    children: [
                      Icon(
                        isOutgoing
                            ? Icons.call_made_rounded
                            : Icons.call_received_rounded,
                        size: 14,
                        color: isMissed
                            ? Colors.redAccent
                            : Colors.greenAccent.shade400,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _formatTime(call['created_at']),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? Colors.white54 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: Icon(
                      isVideo ? Icons.videocam_rounded : Icons.call_rounded,
                      color: FluxTheme.accentGlow,
                    ),
                    onPressed: () => CallScreen.startCall(
                      context: context,
                      otherUserId: otherId,
                      otherUsername: username,
                      otherAvatarUrl: avatarUrl,
                      isVideo: isVideo,
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
