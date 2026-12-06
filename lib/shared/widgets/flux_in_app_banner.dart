import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/config/app_prefs.dart';
import '../../core/theme/flux_theme.dart';
import 'flux_avatar.dart';

class FluxInAppBanner {
  static String? activeChatId;
  static String? activeGroupId;
  static OverlayEntry? _currentEntry;
  static Timer? _dismissTimer;

  static void show(
    BuildContext context, {
    required String title,
    required String message,
    String? avatarUrl,
    bool isGroup = false,
    required VoidCallback onTap,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismiss();
    AppPrefs.triggerMessageFeedback();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _FluxBannerWidget(
        title: title,
        message: message,
        avatarUrl: avatarUrl,
        isGroup: isGroup,
        onTap: () {
          dismiss();
          onTap();
        },
        onDismiss: dismiss,
      ),
    );

    _currentEntry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(const Duration(seconds: 4), dismiss);
  }

  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _currentEntry?.remove();
    _currentEntry = null;
  }
}

class _FluxBannerWidget extends StatefulWidget {
  final String title;
  final String message;
  final String? avatarUrl;
  final bool isGroup;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  const _FluxBannerWidget({
    required this.title,
    required this.message,
    required this.avatarUrl,
    required this.isGroup,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  State<_FluxBannerWidget> createState() => _FluxBannerWidgetState();
}

class _FluxBannerWidgetState extends State<_FluxBannerWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _scale = Tween<double>(
      begin: 0.88,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _fade = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.of(context).padding.top;

    return Positioned(
      top: topPad + 10,
      left: 16,
      right: 16,
      child: Material(
        color: Colors.transparent,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: ScaleTransition(
              scale: _scale,
              child: Dismissible(
                key: const ValueKey('flux_floating_banner'),
                direction: DismissDirection.up,
                onDismissed: (_) => widget.onDismiss(),
                child: GestureDetector(
                  onTap: widget.onTap,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: isDark
                                ? [
                                    const Color(0xFF1E1E2C)
                                        .withValues(alpha: 0.90),
                                    const Color(0xFF141420)
                                        .withValues(alpha: 0.92),
                                  ]
                                : [
                                    Colors.white.withValues(alpha: 0.94),
                                    const Color(0xFFF3F4F8)
                                        .withValues(alpha: 0.94),
                                  ],
                          ),
                          border: Border.all(
                            color: FluxTheme.accentGlow.withValues(alpha: 0.45),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: FluxTheme.accent.withValues(alpha: 0.25),
                              blurRadius: 22,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                FluxAvatar(
                                  avatarUrl: widget.avatarUrl,
                                  name: widget.title,
                                  radius: 20,
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: FluxTheme.accent,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isDark
                                            ? const Color(0xFF1A1A26)
                                            : Colors.white,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Icon(
                                      widget.isGroup
                                          ? Icons.groups_rounded
                                          : Icons.chat_bubble_rounded,
                                      size: 9,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          widget.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? Colors.white
                                                : Colors.black87,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        'now',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: FluxTheme.accentGlow,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.message,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: isDark
                                          ? Colors.white70
                                          : Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
