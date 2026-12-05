import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/theme/flux_theme.dart';
import 'features/auth/auth_screen.dart';
import 'features/calls/call_screen.dart';
import 'features/calls/calls_screen.dart';
import 'features/chats/chat_screen.dart';
import 'features/chats/user_info_screen.dart';
import 'features/chats/user_search_screen.dart';
import 'features/groups/groups_screen.dart';
import 'features/notifications/notifications_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/settings/settings_screen.dart';
import 'shared/widgets/full_screen_image_viewer.dart';
import 'shared/widgets/glass_container.dart';
import 'core/services/flux_cache.dart';
import 'core/services/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );
  runApp(const FluxApp());
}

class FluxApp extends StatefulWidget {
  const FluxApp({super.key});

  @override
  State<FluxApp> createState() => _FluxAppState();
}

class _FluxAppState extends State<FluxApp> {
  ThemeMode _themeMode = ThemeMode.dark;

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flux',
      debugShowCheckedModeBanner: false,
      theme: FluxTheme.lightTheme,
      darkTheme: FluxTheme.darkTheme,
      themeMode: _themeMode,
      home: StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) {
          final session = Supabase.instance.client.auth.currentSession;
          if (session == null) {
            return const AuthScreen();
          }
          return FluxHomeShell(
            isDark: _themeMode == ThemeMode.dark,
            onToggleTheme: _toggleTheme,
          );
        },
      ),
    );
  }
}

class FluxHomeShell extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const FluxHomeShell({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<FluxHomeShell> createState() => _FluxHomeShellState();
}

class _FluxHomeShellState extends State<FluxHomeShell>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  final _supabase = Supabase.instance.client;
  final _chatScrollCtrl = ScrollController();
  final ValueNotifier<bool> _showHeaderSearch = ValueNotifier<bool>(false);
  RealtimeChannel? _incomingCallChannel;

  final List<String> _titles = [
    'Flux',
    'Groups',
    'Settings',
    'Calls',
    'Profile',
  ];

  final List<IconData> _icons = [
    Icons.chat_bubble_rounded,
    Icons.groups_rounded,
    Icons.settings_rounded,
    Icons.call_rounded,
    Icons.person_rounded,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setOnlineStatus(true);
    _chatScrollCtrl.addListener(_onChatScroll);
    _listenIncomingCalls();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateService.checkForUpdate(context);
    });
  }

  void _listenIncomingCalls() {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    _incomingCallChannel = _supabase
        .channel('incoming_calls_$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: myId,
          ),
          callback: (payload) async {
            final row = payload.newRecord;
            if (row['status'] != 'ringing' || !mounted) return;
            final callerId = row['caller_id'].toString();
            final caller = await _supabase
                .from('profiles')
                .select('username, avatar_url')
                .eq('id', callerId)
                .maybeSingle();
            if (!mounted) return;
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => CallScreen(
                  callId: row['id'].toString(),
                  otherUserId: callerId,
                  otherUsername: caller?['username']?.toString() ?? 'User',
                  otherAvatarUrl: caller?['avatar_url']?.toString(),
                  isVideo: row['call_type'] == 'video',
                  isIncoming: true,
                ),
              ),
            );
          },
        )
        .subscribe();
  }

  void _onChatScroll() {
    final shouldShow =
        _chatScrollCtrl.hasClients && _chatScrollCtrl.offset > 48;
    if (shouldShow != _showHeaderSearch.value) {
      _showHeaderSearch.value = shouldShow;
    }
  }

  @override
  void dispose() {
    if (_incomingCallChannel != null) {
      _supabase.removeChannel(_incomingCallChannel!);
    }
    _chatScrollCtrl.removeListener(_onChatScroll);
    _chatScrollCtrl.dispose();
    _showHeaderSearch.dispose();
    _setOnlineStatus(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _setOnlineStatus(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      _setOnlineStatus(false);
    }
  }

  Future<void> _setOnlineStatus(bool online) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    try {
      await _supabase
          .from('profiles')
          .update({
            'is_online': online,
            'last_seen': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', myId);
    } catch (_) {}
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  void _openSearch() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const UserSearchScreen()),
    );
  }

  Future<void> _clearCallHistory() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    await _supabase
        .from('calls')
        .delete()
        .or('caller_id.eq.$myId,receiver_id.eq.$myId');
    _showSnack('Call history cleared');
  }

  // Har tab ke liye alag floating 3-dot menu
  void _showTabMenu() {
    final isDark = widget.isDark;
    final topPad = MediaQuery.of(context).padding.top + 56;

    List<Widget> buildItems(BuildContext ctx) {
      if (_currentIndex == 0) {
        // Chats Menu
        return [
          _homeMenuTile(
            icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            label: isDark ? 'Day Mode' : 'Night Mode',
            onTap: () {
              Navigator.pop(ctx);
              widget.onToggleTheme();
            },
          ),
          Divider(
            height: 1,
            color: (isDark ? Colors.white : Colors.black).withValues(
              alpha: 0.08,
            ),
          ),
          _homeMenuTile(
            icon: Icons.person_outline_rounded,
            label: 'Contacts',
            onTap: () {
              Navigator.pop(ctx);
              _openSearch();
            },
          ),
          _homeMenuTile(
            icon: Icons.bookmark_border_rounded,
            label: 'Saved Messages',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('Saved Messages coming soon');
            },
          ),
        ];
      }

      if (_currentIndex == 1) {
        // Groups Menu
        return [
          _homeMenuTile(
            icon: Icons.mail_outline_rounded,
            label: 'Group Invites',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('Group invites coming soon');
            },
          ),
          _homeMenuTile(
            icon: Icons.shield_outlined,
            label: 'Group Privacy',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('Group privacy settings coming soon');
            },
          ),
          _homeMenuTile(
            icon: Icons.archive_outlined,
            label: 'Archived Groups',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('Archived groups coming soon');
            },
          ),
        ];
      }

      if (_currentIndex == 3) {
        // Calls Menu
        return [
          _homeMenuTile(
            icon: Icons.delete_sweep_outlined,
            label: 'Clear Call Log',
            color: Colors.redAccent,
            onTap: () {
              Navigator.pop(ctx);
              _clearCallHistory();
            },
          ),
          _homeMenuTile(
            icon: Icons.phone_locked_outlined,
            label: 'Call Privacy',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('Call privacy settings coming soon');
            },
          ),
          _homeMenuTile(
            icon: Icons.hd_outlined,
            label: 'Call Quality (HD)',
            onTap: () {
              Navigator.pop(ctx);
              _showSnack('HD max quality is enabled');
            },
          ),
        ];
      }

      // Profile Menu (_currentIndex == 4)
      return [
        _homeMenuTile(
          icon: Icons.share_outlined,
          label: 'Share Profile',
          onTap: () {
            Navigator.pop(ctx);
            _showSnack('Profile link sharing coming soon');
          },
        ),
        _homeMenuTile(
          icon: Icons.lock_outline_rounded,
          label: 'Privacy & Security',
          onTap: () {
            Navigator.pop(ctx);
            _showSnack('Profile privacy controls coming soon');
          },
        ),
        _homeMenuTile(
          icon: Icons.block_rounded,
          label: 'Blocked Users',
          onTap: () {
            Navigator.pop(ctx);
            _showSnack('Blocked users list coming soon');
          },
        ),
        Divider(
          height: 1,
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
        ),
        _homeMenuTile(
          icon: Icons.logout_rounded,
          label: 'Logout',
          color: Colors.redAccent,
          onTap: () async {
            Navigator.pop(ctx);
            await _supabase.auth.signOut();
          },
        ),
      ];
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.25),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, anim1, anim2) {
        return Stack(
          children: [
            Positioned(
              top: topPad,
              right: 12,
              child: Material(
                color: Colors.transparent,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                    child: Container(
                      width: 220,
                      decoration: BoxDecoration(
                        color: (isDark ? const Color(0xFF1C1C24) : Colors.white)
                            .withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.10),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: buildItems(ctx),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (ctx, anim, secAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
  }

  Widget _homeMenuTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _togglePinChat(String chatId, List currentPinned) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(currentPinned.map((e) => e.toString()));
    final wasPinned = updated.contains(myId);
    if (wasPinned) {
      updated.remove(myId);
    } else {
      updated.add(myId);
    }
    await _supabase
        .from('chats')
        .update({'pinned_by': updated})
        .eq('id', chatId);
    _showSnack(wasPinned ? 'Chat unpinned' : 'Chat pinned to top');
  }

  Future<void> _toggleMuteChat(String chatId, List currentMuted) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(currentMuted.map((e) => e.toString()));
    final wasMuted = updated.contains(myId);
    if (wasMuted) {
      updated.remove(myId);
    } else {
      updated.add(myId);
    }
    await _supabase
        .from('chats')
        .update({'muted_by': updated})
        .eq('id', chatId);
    _showSnack(wasMuted ? 'Notifications unmuted' : 'Chat muted');
  }

  Future<void> _markChatRead(String chatId) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    await _supabase
        .from('messages')
        .update({'is_read': true})
        .eq('chat_id', chatId)
        .neq('sender_id', myId)
        .eq('is_read', false);
  }

  Future<void> _markChatUnread(String chatId) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final latest = await _supabase
        .from('messages')
        .select('id')
        .eq('chat_id', chatId)
        .neq('sender_id', myId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    if (latest != null) {
      await _supabase
          .from('messages')
          .update({'is_read': false})
          .eq('id', latest['id']);
    }
  }

  Future<void> _confirmClearChat(String chatId, String username) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Chat?'),
        content: Text('@$username ke saath saare messages delete ho jayenge.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orangeAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _supabase.from('messages').delete().eq('chat_id', chatId);
    await _supabase.from('chats').update({'last_message': ''}).eq('id', chatId);
    _showSnack('Chat cleared');
  }

  Future<void> _confirmDeleteChat(String chatId, String username) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Chat?'),
        content: Text(
          '@$username ki poori chat aur saare messages permanently delete ho jayenge.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _supabase.from('messages').delete().eq('chat_id', chatId);
    await _supabase.from('chats').delete().eq('id', chatId);
    _showSnack('Chat deleted');
  }

  void _showDpQuickPopup({
    required String chatId,
    required String otherId,
    required String username,
    required String? avatarUrl,
  }) {
    final isDark = widget.isDark;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 280,
                color: isDark ? const Color(0xFF1A1A24) : Colors.white,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (hasAvatar) {
                          Navigator.pop(ctx);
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
                      child: SizedBox(
                        width: 280,
                        height: 280,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasAvatar)
                              Image.network(avatarUrl, fit: BoxFit.cover)
                            else
                              Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      FluxTheme.accent,
                                      FluxTheme.accentGlow,
                                    ],
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    username.isNotEmpty
                                        ? username[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                      fontSize: 82,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                color: Colors.black.withValues(alpha: 0.45),
                                child: Text(
                                  username,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 4 Quick Icons: Message, Audio Call, Video Call, User Info
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: 'Message',
                          icon: const Icon(
                            Icons.chat_bubble_outline_rounded,
                            color: FluxTheme.accentGlow,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ChatScreen(
                                  chatId: chatId,
                                  otherUserId: otherId,
                                  otherUsername: username,
                                ),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Audio Call',
                          icon: const Icon(
                            Icons.call_outlined,
                            color: FluxTheme.accentGlow,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            CallScreen.startCall(
                              context: context,
                              otherUserId: otherId,
                              otherUsername: username,
                              otherAvatarUrl: avatarUrl,
                              isVideo: false,
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Video Call',
                          icon: const Icon(
                            Icons.videocam_outlined,
                            color: FluxTheme.accentGlow,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            CallScreen.startCall(
                              context: context,
                              otherUserId: otherId,
                              otherUsername: username,
                              otherAvatarUrl: avatarUrl,
                              isVideo: true,
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'User Info',
                          icon: const Icon(
                            Icons.info_outline_rounded,
                            color: FluxTheme.accentGlow,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => UserInfoScreen(
                                  chatId: chatId,
                                  otherUserId: otherId,
                                  otherUsername: username,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, secAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.82, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  void _showChatActions({
    required String chatId,
    required String username,
    required int unreadCount,
    required bool isPinned,
    required bool isMuted,
    required List pinnedBy,
    required List mutedBy,
  }) {
    final isDark = widget.isDark;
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
            ListTile(
              leading: Icon(
                isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              ),
              title: Text(isPinned ? 'Unpin Chat' : 'Pin Chat'),
              onTap: () {
                Navigator.pop(ctx);
                _togglePinChat(chatId, pinnedBy);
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
                _toggleMuteChat(chatId, mutedBy);
              },
            ),
            ListTile(
              leading: Icon(
                unreadCount > 0
                    ? Icons.mark_chat_read_rounded
                    : Icons.mark_chat_unread_rounded,
              ),
              title: Text(unreadCount > 0 ? 'Mark as Read' : 'Mark as Unread'),
              onTap: () {
                Navigator.pop(ctx);
                if (unreadCount > 0) {
                  _markChatRead(chatId);
                } else {
                  _markChatUnread(chatId);
                }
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
                Icons.cleaning_services_outlined,
                color: Colors.orangeAccent,
              ),
              title: const Text(
                'Clear Chat',
                style: TextStyle(color: Colors.orangeAccent),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _confirmClearChat(chatId, username);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.redAccent,
              ),
              title: const Text(
                'Delete Chat',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDeleteChat(chatId, username);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _formatChatTime(dynamic rawTime) {
    if (rawTime == null) return '';
    final dt = DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final myId = _supabase.auth.currentUser!.id;
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          Positioned(
            top: -120,
            right: -90,
            child: _ambientGlow(FluxTheme.accent, 360, isDark ? 0.30 : 0.16),
          ),
          Positioned(
            bottom: 30,
            left: -110,
            child: _ambientGlow(
              FluxTheme.accentGlow,
              340,
              isDark ? 0.22 : 0.14,
            ),
          ),
          _currentIndex == 0
              ? StreamBuilder(
                  initialData: FluxCache.chats,
                  stream: _supabase
                      .from('chats')
                      .stream(primaryKey: ['id'])
                      .order('last_message_at', ascending: false),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final rawChats = List.from(snapshot.data as List);
                    FluxCache.chats = rawChats;

                    // Pinned top par, uske baad latest message time ke hisaab se top par
                    rawChats.sort((a, b) {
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

                    return ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: CustomScrollView(
                        controller: _chatScrollCtrl,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                14,
                                topPad + 70,
                                14,
                                10,
                              ),
                              child: GestureDetector(
                                onTap: _openSearch,
                                child: Container(
                                  height: 44,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (isDark ? Colors.white : Colors.black)
                                            .withValues(
                                              alpha: isDark ? 0.08 : 0.06,
                                            ),
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color:
                                          (isDark ? Colors.white : Colors.black)
                                              .withValues(alpha: 0.07),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.search_rounded,
                                        size: 20,
                                        color: isDark
                                            ? Colors.white54
                                            : Colors.black45,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        'Search Chats',
                                        style: TextStyle(
                                          fontSize: 15,
                                          color: isDark
                                              ? Colors.white54
                                              : Colors.black45,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (rawChats.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'No chats yet',
                                      style: TextStyle(
                                        fontSize: 16,
                                        color: isDark
                                            ? Colors.white60
                                            : Colors.black54,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    ElevatedButton.icon(
                                      onPressed: _openSearch,
                                      icon: const Icon(
                                        Icons.search_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Find Users'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: FluxTheme.accent,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.only(bottom: 112),
                              sliver: SliverList.separated(
                                itemCount: rawChats.length,
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  indent: 78,
                                  endIndent: 16,
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: isDark ? 0.08 : 0.06),
                                ),
                                itemBuilder: (context, i) {
                                  final chat = rawChats[i] as Map;
                                  final chatId = chat['id'].toString();
                                  final otherId = chat['user1_id'] == myId
                                      ? chat['user2_id'].toString()
                                      : chat['user1_id'].toString();
                                  final pinnedBy =
                                      (chat['pinned_by'] as List?) ?? [];
                                  final mutedBy =
                                      (chat['muted_by'] as List?) ?? [];
                                  final isPinned = pinnedBy
                                      .map((e) => e.toString())
                                      .contains(myId);
                                  final isMuted = mutedBy
                                      .map((e) => e.toString())
                                      .contains(myId);

                                  return StreamBuilder(
                                    stream: _supabase
                                        .from('profiles')
                                        .stream(primaryKey: ['id'])
                                        .eq('id', otherId),
                                    builder: (context, userSnap) {
                                      final rows =
                                          (userSnap.data as List?) ?? [];
                                      final userData = rows.isNotEmpty
                                          ? rows.first as Map
                                          : null;
                                      final username =
                                          userData?['username']?.toString() ??
                                          '...';
                                      final avatarUrl = userData?['avatar_url']
                                          ?.toString();
                                      final isOnline =
                                          userData?['is_online'] == true;
                                      final lastMsg =
                                          (chat['last_message'] ?? '')
                                              .toString();
                                      final timeText = _formatChatTime(
                                        chat['last_message_at'],
                                      );

                                      return StreamBuilder(
                                        stream: _supabase
                                            .from('messages')
                                            .stream(primaryKey: ['id'])
                                            .eq('chat_id', chatId),
                                        builder: (context, msgSnap) {
                                          final msgs =
                                              (msgSnap.data as List?) ?? [];
                                          final unreadCount = msgs.where((m) {
                                            final map = m as Map;
                                            return map['sender_id'] != myId &&
                                                map['is_read'] == false;
                                          }).length;

                                          return GestureDetector(
                                            onSecondaryTap: () =>
                                                _showChatActions(
                                                  chatId: chatId,
                                                  username: username,
                                                  unreadCount: unreadCount,
                                                  isPinned: isPinned,
                                                  isMuted: isMuted,
                                                  pinnedBy: pinnedBy,
                                                  mutedBy: mutedBy,
                                                ),
                                            child: InkWell(
                                              onLongPress: () =>
                                                  _showChatActions(
                                                    chatId: chatId,
                                                    username: username,
                                                    unreadCount: unreadCount,
                                                    isPinned: isPinned,
                                                    isMuted: isMuted,
                                                    pinnedBy: pinnedBy,
                                                    mutedBy: mutedBy,
                                                  ),
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => ChatScreen(
                                                    chatId: chatId,
                                                    otherUserId: otherId,
                                                    otherUsername: username,
                                                  ),
                                                ),
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 16,
                                                      vertical: 11,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    GestureDetector(
                                                      onTap: () =>
                                                          _showDpQuickPopup(
                                                            chatId: chatId,
                                                            otherId: otherId,
                                                            username: username,
                                                            avatarUrl:
                                                                avatarUrl,
                                                          ),
                                                      child: Stack(
                                                        children: [
                                                          CircleAvatar(
                                                            radius: 25,
                                                            backgroundColor:
                                                                FluxTheme
                                                                    .accent,
                                                            backgroundImage:
                                                                (avatarUrl !=
                                                                        null &&
                                                                    avatarUrl
                                                                        .isNotEmpty)
                                                                ? NetworkImage(
                                                                    avatarUrl,
                                                                  )
                                                                : null,
                                                            child:
                                                                (avatarUrl ==
                                                                        null ||
                                                                    avatarUrl
                                                                        .isEmpty)
                                                                ? Text(
                                                                    username.isNotEmpty
                                                                        ? username[0]
                                                                              .toUpperCase()
                                                                        : '?',
                                                                    style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold,
                                                                      fontSize:
                                                                          16,
                                                                    ),
                                                                  )
                                                                : null,
                                                          ),
                                                          if (isOnline)
                                                            Positioned(
                                                              right: 1,
                                                              bottom: 1,
                                                              child: Container(
                                                                width: 13,
                                                                height: 13,
                                                                decoration: BoxDecoration(
                                                                  color: Colors
                                                                      .greenAccent
                                                                      .shade400,
                                                                  shape: BoxShape
                                                                      .circle,
                                                                  border: Border.all(
                                                                    color:
                                                                        isDark
                                                                        ? Colors
                                                                              .black
                                                                        : Colors
                                                                              .white,
                                                                    width: 2.2,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 14),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Row(
                                                            mainAxisAlignment:
                                                                MainAxisAlignment
                                                                    .spaceBetween,
                                                            children: [
                                                              Row(
                                                                children: [
                                                                  Text(
                                                                    username,
                                                                    style: const TextStyle(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w600,
                                                                      fontSize:
                                                                          15.5,
                                                                    ),
                                                                  ),
                                                                  if (isMuted)
                                                                    Padding(
                                                                      padding:
                                                                          const EdgeInsets.only(
                                                                            left:
                                                                                6,
                                                                          ),
                                                                      child: Icon(
                                                                        Icons
                                                                            .notifications_off_rounded,
                                                                        size:
                                                                            14,
                                                                        color:
                                                                            isDark
                                                                            ? Colors.white38
                                                                            : Colors.black38,
                                                                      ),
                                                                    ),
                                                                ],
                                                              ),
                                                              if (lastMsg
                                                                  .isNotEmpty)
                                                                Text(
                                                                  timeText,
                                                                  style: TextStyle(
                                                                    fontSize:
                                                                        11.5,
                                                                    color:
                                                                        unreadCount >
                                                                            0
                                                                        ? FluxTheme
                                                                              .accentGlow
                                                                        : (isDark
                                                                              ? Colors.white54
                                                                              : Colors.black45),
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                          const SizedBox(
                                                            height: 4,
                                                          ),
                                                          Row(
                                                            children: [
                                                              Expanded(
                                                                child: _LiveChatSubtitle(
                                                                  key: ValueKey(
                                                                    'sub_$chatId',
                                                                  ),
                                                                  chatId:
                                                                      chatId,
                                                                  myId: myId,
                                                                  lastMsg:
                                                                      lastMsg,
                                                                  unreadCount:
                                                                      unreadCount,
                                                                  isDark:
                                                                      isDark,
                                                                ),
                                                              ),
                                                              if (isPinned)
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.only(
                                                                        left: 6,
                                                                      ),
                                                                  child: Icon(
                                                                    Icons
                                                                        .push_pin_rounded,
                                                                    size: 14,
                                                                    color:
                                                                        isDark
                                                                        ? Colors
                                                                              .white54
                                                                        : Colors
                                                                              .black45,
                                                                  ),
                                                                ),
                                                              if (unreadCount >
                                                                  0)
                                                                Container(
                                                                  margin:
                                                                      const EdgeInsets.only(
                                                                        left: 8,
                                                                      ),
                                                                  padding:
                                                                      const EdgeInsets.symmetric(
                                                                        horizontal:
                                                                            7,
                                                                        vertical:
                                                                            2,
                                                                      ),
                                                                  decoration: BoxDecoration(
                                                                    color: FluxTheme
                                                                        .accent,
                                                                    borderRadius:
                                                                        BorderRadius.circular(
                                                                          12,
                                                                        ),
                                                                  ),
                                                                  child: Text(
                                                                    unreadCount >
                                                                            99
                                                                        ? '99+'
                                                                        : '$unreadCount',
                                                                    style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontSize:
                                                                          11,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold,
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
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
                            ),
                        ],
                      ),
                    );
                  },
                )
              : _currentIndex == 1
              ? const GroupsScreen()
              : _currentIndex == 2
              ? SettingsScreen(
                  isDark: isDark,
                  onToggleTheme: widget.onToggleTheme,
                )
              : _currentIndex == 3
              ? const CallsScreen()
              : const ProfileScreen(),

          // Edge-to-Edge Clean Glass Top Header (Tab-Specific Icons)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 6, 10),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.black : Colors.white).withValues(
                      alpha: isDark ? 0.45 : 0.65,
                    ),
                    border: Border(
                      bottom: BorderSide(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: isDark ? 0.08 : 0.06),
                      ),
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _titles[_currentIndex],
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                        Row(
                          children: [
                            if (_currentIndex == 0) ...[
                              ValueListenableBuilder<bool>(
                                valueListenable: _showHeaderSearch,
                                builder: (context, show, _) {
                                  return AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 200),
                                    transitionBuilder: (child, anim) =>
                                        ScaleTransition(
                                          scale: anim,
                                          child: FadeTransition(
                                            opacity: anim,
                                            child: child,
                                          ),
                                        ),
                                    child: show
                                        ? IconButton(
                                            key: const ValueKey('hdr_search'),
                                            onPressed: _openSearch,
                                            icon: const Icon(
                                              Icons.search_rounded,
                                            ),
                                          )
                                        : const SizedBox.shrink(
                                            key: ValueKey('hdr_empty'),
                                          ),
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: 'Notifications',
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const NotificationsScreen(),
                                  ),
                                ),
                                icon: const Icon(Icons.favorite_border_rounded),
                              ),
                            ],
                            // Settings tab (_currentIndex == 2) par koi 3-dot nahi
                            if (_currentIndex != 2)
                              IconButton(
                                tooltip: 'Menu',
                                onPressed: _showTabMenu,
                                icon: const Icon(Icons.more_vert_rounded),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Bottom Liquid Glass Dock
          Positioned(
            bottom: 18,
            left: 16,
            right: 16,
            child: GlassContainer(
              isCrystal: true,
              borderRadius: 36,
              blur: 32,
              padding: const EdgeInsets.all(6),
              child: SizedBox(
                height: 52,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final itemWidth = constraints.maxWidth / _icons.length;
                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutCubic,
                          left: _currentIndex * itemWidth,
                          top: 0,
                          bottom: 0,
                          width: itemWidth,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    FluxTheme.accentGlow.withValues(
                                      alpha: isDark ? 0.34 : 0.25,
                                    ),
                                    FluxTheme.accent.withValues(
                                      alpha: isDark ? 0.28 : 0.20,
                                    ),
                                  ],
                                ),
                                border: Border.all(
                                  color: Colors.white.withValues(
                                    alpha: isDark ? 0.40 : 0.85,
                                  ),
                                  width: 1.1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: FluxTheme.accentGlow.withValues(
                                      alpha: isDark ? 0.35 : 0.25,
                                    ),
                                    blurRadius: 16,
                                    spreadRadius: -2,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: List.generate(_icons.length, (index) {
                            final active = _currentIndex == index;
                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    setState(() => _currentIndex = index),
                                child: Center(
                                  child: AnimatedScale(
                                    duration: const Duration(milliseconds: 260),
                                    scale: active ? 1.12 : 1.0,
                                    child: Icon(
                                      _icons[index],
                                      color: active
                                          ? (isDark
                                                ? FluxTheme.accentGlow
                                                : FluxTheme.accent)
                                          : (isDark
                                                ? Colors.white60
                                                : Colors.black54),
                                      size: 24,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ambientGlow(Color color, double size, double opacity) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: 0.0),
          ],
        ),
      ),
    );
  }
}

// Home screen par live typing... / recording... indicator dikhane wala widget
class _LiveChatSubtitle extends StatefulWidget {
  final String chatId;
  final String myId;
  final String lastMsg;
  final int unreadCount;
  final bool isDark;

  const _LiveChatSubtitle({
    super.key,
    required this.chatId,
    required this.myId,
    required this.lastMsg,
    required this.unreadCount,
    required this.isDark,
  });

  @override
  State<_LiveChatSubtitle> createState() => _LiveChatSubtitleState();
}

class _LiveChatSubtitleState extends State<_LiveChatSubtitle> {
  final _supabase = Supabase.instance.client;
  late final RealtimeChannel _ch;
  String? _activity; // 'typing...' ya 'recording audio...'
  Timer? _resetTimer;

  @override
  void initState() {
    super.initState();
    _ch = _supabase.channel('home_typing_${widget.chatId}');
    _ch
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            if (payload['user_id'] == widget.myId || !mounted) return;
            final isTyping = payload['is_typing'] == true;
            final isRecording = payload['is_recording'] == true;
            setState(() {
              _activity = isRecording
                  ? 'recording audio...'
                  : (isTyping ? 'typing...' : null);
            });
            _resetTimer?.cancel();
            if (_activity != null) {
              _resetTimer = Timer(const Duration(seconds: 3), () {
                if (mounted) setState(() => _activity = null);
              });
            }
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _supabase.removeChannel(_ch);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_activity != null) {
      return Text(
        _activity!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: Colors.cyanAccent,
        ),
      );
    }
    return Text(
      widget.lastMsg.isEmpty ? 'Tap to start chatting' : widget.lastMsg,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: widget.unreadCount > 0
            ? FontWeight.w600
            : FontWeight.normal,
        color: widget.unreadCount > 0
            ? (widget.isDark ? Colors.white : Colors.black87)
            : (widget.isDark ? Colors.white60 : Colors.black54),
      ),
    );
  }
}
