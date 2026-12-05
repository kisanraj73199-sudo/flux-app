import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/theme/flux_theme.dart';
import 'features/auth/auth_screen.dart';
import 'features/chats/chat_screen.dart';
import 'features/chats/user_search_screen.dart';
import 'features/profile/profile_screen.dart';
import 'shared/widgets/glass_container.dart';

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

class _FluxHomeShellState extends State<FluxHomeShell> {
  int _currentIndex = 0;
  final _supabase = Supabase.instance.client;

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
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final myId = _supabase.auth.currentUser!.id;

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
                  stream: _supabase
                      .from('chats')
                      .stream(primaryKey: ['id'])
                      .order('last_message_at', ascending: false),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final chats = snapshot.data as List;
                    if (chats.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'No chats yet',
                              style: TextStyle(
                                fontSize: 16,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const UserSearchScreen(),
                                ),
                              ),
                              icon: const Icon(Icons.search_rounded, size: 18),
                              label: const Text('Find Users'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: FluxTheme.accent,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(0, 96, 0, 112),
                      itemCount: chats.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 78,
                        endIndent: 16,
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: isDark ? 0.08 : 0.06),
                      ),
                      itemBuilder: (context, i) {
                        final chat = chats[i] as Map;
                        final otherId = chat['user1_id'] == myId
                            ? chat['user2_id'].toString()
                            : chat['user1_id'].toString();

                        return FutureBuilder(
                          future: _supabase
                              .from('profiles')
                              .select('username')
                              .eq('id', otherId)
                              .maybeSingle(),
                          builder: (context, userSnap) {
                            final userData = userSnap.data as Map?;
                            final username =
                                userData?['username']?.toString() ?? '...';
                            final lastMsg = (chat['last_message'] ?? '')
                                .toString();

                            return InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatScreen(
                                    chatId: chat['id'].toString(),
                                    otherUserId: otherId,
                                    otherUsername: username,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 25,
                                      backgroundColor: FluxTheme.accent,
                                      child: Text(
                                        username.isNotEmpty
                                            ? username[0].toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            username,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 15.5,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            lastMsg.isEmpty
                                                ? 'Tap to start chatting'
                                                : lastMsg,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              color: isDark
                                                  ? Colors.white60
                                                  : Colors.black54,
                                            ),
                                          ),
                                        ],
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
                  },
                )
              : _currentIndex == 4
              ? const ProfileScreen()
              : Center(
                  child: GlassContainer(
                    isCrystal: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 22,
                    ),
                    child: Text(
                      '${_titles[_currentIndex]} Screen',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

          // Edge-to-Edge Clean Glass Top Header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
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
                            if (_currentIndex == 0)
                              IconButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const UserSearchScreen(),
                                  ),
                                ),
                                icon: const Icon(Icons.search_rounded),
                              ),
                            IconButton(
                              onPressed: widget.onToggleTheme,
                              icon: Icon(
                                isDark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                              ),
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
