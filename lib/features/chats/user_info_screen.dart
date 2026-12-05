import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/full_screen_image_viewer.dart';

class UserInfoScreen extends StatefulWidget {
  final String chatId;
  final String otherUserId;
  final String otherUsername;

  const UserInfoScreen({
    super.key,
    required this.chatId,
    required this.otherUserId,
    required this.otherUsername,
  });

  @override
  State<UserInfoScreen> createState() => _UserInfoScreenState();
}

class _UserInfoScreenState extends State<UserInfoScreen>
    with SingleTickerProviderStateMixin {
  final _supabase = Supabase.instance.client;
  late final Stream _profileStream;
  late final Stream _messagesStream;
  late final Stream _chatStream;
  late final AnimationController _dpCtrl;
  late final Animation<double> _dpAnim;

  final ValueNotifier<int> _tabNotifier = ValueNotifier<int>(0);
  final ValueNotifier<bool> _muteNotifier = ValueNotifier<bool>(false);

  static const List _timerOptions = [
    {'label': 'Off', 'seconds': 0},
    {'label': '1 minute (Test)', 'seconds': 60},
    {'label': '1 hour', 'seconds': 3600},
    {'label': '24 hours', 'seconds': 86400},
    {'label': '7 days', 'seconds': 604800},
  ];

  @override
  void initState() {
    super.initState();
    _profileStream = _supabase
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', widget.otherUserId);

    _messagesStream = _supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('chat_id', widget.chatId)
        .order('created_at', ascending: false);

    _chatStream = _supabase
        .from('chats')
        .stream(primaryKey: ['id'])
        .eq('id', widget.chatId);

    _dpCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _dpAnim = CurvedAnimation(
      parent: _dpCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _dpCtrl.dispose();
    _tabNotifier.dispose();
    _muteNotifier.dispose();
    super.dispose();
  }

  String _formatTimerLabel(int seconds) {
    if (seconds <= 0) return 'Off';
    if (seconds == 60) return '1 minute';
    if (seconds == 3600) return '1 hour';
    if (seconds == 86400) return '24 hours';
    if (seconds == 604800) return '7 days';
    return '$seconds sec';
  }

  void _showDisappearingSheet(int currentSeconds) {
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
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'Disappearing Messages',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Text(
                'Naye messages selected time ke baad dono taraf se auto-delete ho jayenge.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ),
            const SizedBox(height: 6),
            ..._timerOptions.map((opt) {
              final map = opt as Map;
              final sec = map['seconds'] as int;
              final label = map['label'].toString();
              final selected = currentSeconds == sec;
              return ListTile(
                leading: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? FluxTheme.accentGlow : null,
                ),
                title: Text(label),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _supabase
                      .from('chats')
                      .update({'disappearing_seconds': sec})
                      .eq('id', widget.chatId);
                  _showSnack(
                    sec == 0
                        ? 'Disappearing messages turned Off'
                        : 'Disappearing timer set to ${_formatTimerLabel(sec)}',
                  );
                },
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _formatTime(dynamic rawTime) {
    if (rawTime == null) return '';
    final dt = DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      if (notification.metrics.pixels < -24 && _dpCtrl.value == 0) {
        _dpCtrl.forward();
      } else if (notification.metrics.pixels > 24 && _dpCtrl.value == 1) {
        _dpCtrl.reverse();
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < -6 && _dpCtrl.value == 0) {
        _dpCtrl.forward();
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark
        ? const Color(0xFF1A1A22)
        : Colors.black.withValues(alpha: 0.05);
    final screenWidth = MediaQuery.of(context).size.width;
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      body: StreamBuilder(
        stream: _profileStream,
        builder: (context, profileSnap) {
          final rows = (profileSnap.data as List?) ?? [];
          final profile = rows.isNotEmpty ? rows.first as Map : null;
          final username =
              profile?['username']?.toString() ?? widget.otherUsername;
          final bio = (profile?['bio'] ?? '').toString();
          final avatarUrl = profile?['avatar_url']?.toString();
          final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
          final isOnline = profile?['is_online'] == true;
          final statusText = isOnline
              ? 'Online'
              : (profile?['last_seen'] != null
                    ? 'last seen ${_formatTime(profile!['last_seen'])}'
                    : 'last seen recently');

          return Stack(
            children: [
              ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _handleScroll,
                  child: CustomScrollView(
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: AnimatedBuilder(
                          animation: _dpAnim,
                          builder: (context, _) {
                            final t = _dpAnim.value;
                            final topSpace = lerpDouble(topPadding + 62, 0, t)!;
                            final dpWidth = lerpDouble(104, screenWidth, t)!;
                            final dpHeight = lerpDouble(104, 350, t)!;
                            final dpRadius = lerpDouble(52, 0, t)!;

                            return Column(
                              children: [
                                SizedBox(height: topSpace),
                                GestureDetector(
                                  onTap: () {
                                    if (t < 0.5) {
                                      _dpCtrl.forward();
                                    } else if (hasAvatar) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => FullScreenImageViewer(
                                            imageUrl: avatarUrl,
                                            title: username,
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  child: Container(
                                    width: dpWidth,
                                    height: dpHeight,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        dpRadius,
                                      ),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          FluxTheme.accent,
                                          FluxTheme.accentGlow,
                                        ],
                                      ),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (hasAvatar)
                                          Image.network(
                                            avatarUrl,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          )
                                        else
                                          Center(
                                            child: Text(
                                              username.isNotEmpty
                                                  ? username[0].toUpperCase()
                                                  : '?',
                                              style: TextStyle(
                                                fontSize: lerpDouble(
                                                  42,
                                                  92,
                                                  t,
                                                )!,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        if (t > 0.05)
                                          Opacity(
                                            opacity: t,
                                            child: const DecoratedBox(
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [
                                                    Colors.black45,
                                                    Colors.transparent,
                                                    Colors.black87,
                                                  ],
                                                  stops: [0.0, 0.45, 1.0],
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (t > 0.2)
                                          Positioned(
                                            left: 18,
                                            bottom: 16,
                                            child: Opacity(
                                              opacity: ((t - 0.2) / 0.8).clamp(
                                                0.0,
                                                1.0,
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    username,
                                                    style: const TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  Text(
                                                    statusText,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: isOnline
                                                          ? Colors
                                                                .greenAccent
                                                                .shade400
                                                          : Colors.white70,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                ClipRect(
                                  child: Align(
                                    heightFactor: (1 - t).clamp(0.0, 1.0),
                                    child: Opacity(
                                      opacity: (1 - t * 1.4).clamp(0.0, 1.0),
                                      child: Column(
                                        children: [
                                          const SizedBox(height: 12),
                                          Text(
                                            username,
                                            style: const TextStyle(
                                              fontSize: 21,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            statusText,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: isOnline
                                                  ? Colors.greenAccent.shade400
                                                  : (isDark
                                                        ? Colors.white54
                                                        : Colors.black54),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),

                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _muteNotifier,
                            builder: (context, isMuted, _) => Row(
                              children: [
                                _actionPill(
                                  icon: Icons.call_rounded,
                                  label: 'Call',
                                  color: cardColor,
                                  onTap: () =>
                                      _showSnack('Voice calls coming soon'),
                                ),
                                const SizedBox(width: 10),
                                _actionPill(
                                  icon: isMuted
                                      ? Icons.notifications_off_rounded
                                      : Icons.notifications_active_outlined,
                                  label: isMuted ? 'Unmute' : 'Mute',
                                  color: cardColor,
                                  onTap: () => _muteNotifier.value = !isMuted,
                                ),
                                const SizedBox(width: 10),
                                _actionPill(
                                  icon: Icons.search_rounded,
                                  label: 'Search',
                                  color: cardColor,
                                  onTap: () =>
                                      _showSnack('In-chat search coming soon'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Info & Settings Card (Live Disappearing Timer)
                      SliverToBoxAdapter(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: const CircleAvatar(
                                  radius: 18,
                                  backgroundColor: Colors.blueAccent,
                                  child: Icon(
                                    Icons.alternate_email_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                                title: Text('@$username'),
                                subtitle: const Text('Username'),
                                trailing: const Icon(
                                  Icons.copy_rounded,
                                  size: 18,
                                ),
                                onTap: () {
                                  Clipboard.setData(
                                    ClipboardData(text: '@$username'),
                                  );
                                  _showSnack('Username copied');
                                },
                              ),
                              if (bio.isNotEmpty) ...[
                                Divider(
                                  height: 1,
                                  indent: 64,
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.08),
                                ),
                                ListTile(
                                  leading: const CircleAvatar(
                                    radius: 18,
                                    backgroundColor: Colors.teal,
                                    child: Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: Colors.white,
                                    ),
                                  ),
                                  title: Text(bio),
                                  subtitle: const Text('Bio'),
                                ),
                              ],
                              Divider(
                                height: 1,
                                indent: 64,
                                color: (isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.08),
                              ),
                              StreamBuilder(
                                stream: _chatStream,
                                builder: (context, chatSnap) {
                                  final cRows = (chatSnap.data as List?) ?? [];
                                  final chatRow = cRows.isNotEmpty
                                      ? cRows.first as Map
                                      : null;
                                  final sec =
                                      (chatRow?['disappearing_seconds'] ?? 0)
                                          as int;
                                  return ListTile(
                                    leading: const CircleAvatar(
                                      radius: 18,
                                      backgroundColor: Colors.deepPurpleAccent,
                                      child: Icon(
                                        Icons.timer_outlined,
                                        size: 18,
                                        color: Colors.white,
                                      ),
                                    ),
                                    title: const Text('Disappearing Messages'),
                                    subtitle: Text(_formatTimerLabel(sec)),
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                    ),
                                    onTap: () => _showDisappearingSheet(sec),
                                  );
                                },
                              ),
                              Divider(
                                height: 1,
                                indent: 64,
                                color: (isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.08),
                              ),
                              ListTile(
                                leading: const CircleAvatar(
                                  radius: 18,
                                  backgroundColor: Colors.redAccent,
                                  child: Icon(
                                    Icons.block_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                                title: const Text(
                                  'Block user',
                                  style: TextStyle(color: Colors.redAccent),
                                ),
                                onTap: () =>
                                    _showSnack('Block feature coming soon'),
                              ),
                            ],
                          ),
                        ),
                      ),

                      SliverToBoxAdapter(
                        child: ValueListenableBuilder<int>(
                          valueListenable: _tabNotifier,
                          builder: (context, selectedTab, _) => Container(
                            margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Row(
                              children: [
                                _tabButton('Media', 0, selectedTab),
                                _tabButton('Files', 1, selectedTab),
                                _tabButton('Links', 2, selectedTab),
                              ],
                            ),
                          ),
                        ),
                      ),

                      StreamBuilder(
                        stream: _messagesStream,
                        builder: (context, msgSnap) {
                          final msgs = (msgSnap.data as List?) ?? [];

                          return ValueListenableBuilder<int>(
                            valueListenable: _tabNotifier,
                            builder: (context, selectedTab, _) {
                              if (selectedTab == 0) {
                                final mediaMsgs = msgs.where((m) {
                                  final map = m as Map;
                                  final img = map['image_url']?.toString();
                                  return map['is_deleted'] != true &&
                                      img != null &&
                                      img.isNotEmpty;
                                }).toList();

                                if (mediaMsgs.isEmpty) {
                                  return const SliverToBoxAdapter(
                                    child: Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(
                                        child: Text('No shared photos yet'),
                                      ),
                                    ),
                                  );
                                }

                                return SliverPadding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    32,
                                  ),
                                  sliver: SliverGrid(
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 3,
                                          mainAxisSpacing: 6,
                                          crossAxisSpacing: 6,
                                        ),
                                    delegate: SliverChildBuilderDelegate((
                                      ctx,
                                      i,
                                    ) {
                                      final m = mediaMsgs[i] as Map;
                                      final url = m['image_url'].toString();
                                      return GestureDetector(
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                FullScreenImageViewer(
                                                  imageUrl: url,
                                                  title: username,
                                                ),
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          ),
                                        ),
                                      );
                                    }, childCount: mediaMsgs.length),
                                  ),
                                );
                              }

                              if (selectedTab == 2) {
                                final linkMsgs = msgs.where((m) {
                                  final map = m as Map;
                                  final text = (map['content'] ?? '')
                                      .toString();
                                  return map['is_deleted'] != true &&
                                      (text.contains('http://') ||
                                          text.contains('https://') ||
                                          text.contains('www.'));
                                }).toList();

                                if (linkMsgs.isEmpty) {
                                  return const SliverToBoxAdapter(
                                    child: Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(
                                        child: Text('No shared links yet'),
                                      ),
                                    ),
                                  );
                                }

                                return SliverList(
                                  delegate: SliverChildBuilderDelegate((
                                    ctx,
                                    i,
                                  ) {
                                    final m = linkMsgs[i] as Map;
                                    final text = m['content'].toString();
                                    return ListTile(
                                      leading: const Icon(Icons.link_rounded),
                                      title: Text(
                                        text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onTap: () {
                                        Clipboard.setData(
                                          ClipboardData(text: text),
                                        );
                                        _showSnack('Link copied');
                                      },
                                    );
                                  }, childCount: linkMsgs.length),
                                );
                              }

                              return const SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.all(32),
                                  child: Center(
                                    child: Text('No shared files yet'),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AnimatedBuilder(
                  animation: _dpAnim,
                  builder: (context, _) {
                    final t = _dpAnim.value;
                    final iconColor = Color.lerp(
                      isDark ? Colors.white : Colors.black87,
                      Colors.white,
                      t,
                    );
                    return Container(
                      padding: EdgeInsets.fromLTRB(4, topPadding + 4, 4, 4),
                      color: (isDark ? const Color(0xFF121218) : Colors.white)
                          .withValues(alpha: (1 - t) * 0.9),
                      child: Row(
                        children: [
                          IconButton(
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: iconColor,
                            ),
                            onPressed: () {
                              if (_dpCtrl.value > 0.5) {
                                _dpCtrl.reverse();
                              } else {
                                Navigator.pop(context);
                              }
                            },
                          ),
                          Expanded(
                            child: Opacity(
                              opacity: (1 - t).clamp(0.0, 1.0),
                              child: const Text(
                                'User Info',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.more_vert_rounded,
                              color: iconColor,
                            ),
                            onPressed: () =>
                                _showSnack('More options coming soon'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Icon(icon, size: 22),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(String label, int index, int selectedTab) {
    final active = selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => _tabNotifier.value = index,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active
                ? FluxTheme.accent.withValues(alpha: 0.25)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              color: active ? FluxTheme.accentGlow : null,
            ),
          ),
        ),
      ),
    );
  }
}
