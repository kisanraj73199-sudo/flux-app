import 'package:flutter/material.dart';

import '../../core/config/app_prefs.dart';
import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/glass_container.dart';

class SettingsScreen extends StatelessWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const SettingsScreen({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  void _showReactionPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1A1A22) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Double-Tap Reaction',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Kisi bhi message par double-tap karne par yahi reaction jayega.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<String>(
                valueListenable: AppPrefs.doubleTapEmoji,
                builder: (context, current, _) {
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: AppPrefs.quickReactionOptions.map((emoji) {
                      final selected = current == emoji;
                      return GestureDetector(
                        onTap: () {
                          AppPrefs.doubleTapEmoji.value = emoji;
                          Navigator.pop(ctx);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: selected
                                ? FluxTheme.accent.withValues(alpha: 0.28)
                                : (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.06),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? FluxTheme.accentGlow
                                  : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 102, 16, 112),
      children: [
        GlassContainer(
          isCrystal: true,
          borderRadius: 24,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              ValueListenableBuilder<String>(
                valueListenable: AppPrefs.doubleTapEmoji,
                builder: (context, emoji, _) {
                  return ListTile(
                    leading: const CircleAvatar(
                      radius: 18,
                      backgroundColor: Colors.pinkAccent,
                      child: Icon(
                        Icons.touch_app_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    title: const Text('Double-Tap Reaction'),
                    subtitle: const Text('Tap to change quick reaction emoji'),
                    trailing: Text(emoji, style: const TextStyle(fontSize: 22)),
                    onTap: () => _showReactionPicker(context),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 64,
                color: (isDark ? Colors.white : Colors.black).withValues(
                  alpha: 0.08,
                ),
              ),
              ListTile(
                leading: CircleAvatar(
                  radius: 18,
                  backgroundColor: Colors.indigoAccent,
                  child: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Appearance'),
                subtitle: Text(isDark ? 'Dark Mode' : 'Light Mode'),
                trailing: Switch(
                  value: isDark,
                  activeColor: FluxTheme.accentGlow,
                  onChanged: (_) => onToggleTheme(),
                ),
                onTap: onToggleTheme,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
