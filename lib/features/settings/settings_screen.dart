import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_prefs.dart';
import '../../core/services/flux_cache.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/glass_container.dart';

class SettingsScreen extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const SettingsScreen({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _supabase = Supabase.instance.client;
  bool _deletingAccount = false;

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _updateOnlineVisibility(bool show) async {
    AppPrefs.showOnlineStatus.value = show;
    setState(() {});
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    try {
      await _supabase
          .from('profiles')
          .update({
            'is_online': show,
            'last_seen': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', myId);
    } catch (_) {}
  }

  Future<void> _confirmDeleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Delete Account Permanently?',
          style: TextStyle(color: Colors.redAccent),
        ),
        content: const Text(
          'Aapka account, profile, chats, aur call history hamesha ke liye delete ho jayenge. Ise wapas recover nahi kiya ja sakega.',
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
            child: const Text('Delete Forever'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await _supabase.rpc('delete_user_account');
      FluxCache.clearAll();
      await _supabase.auth.signOut();
    } catch (_) {
      if (mounted) {
        setState(() => _deletingAccount = false);
        _showSnack('Account delete nahi ho paya. Dobara try karein.');
      }
    }
  }

  void _showReactionPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: widget.isDark ? const Color(0xFF1A1A22) : Colors.white,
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
              const SizedBox(height: 14),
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
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: selected
                                ? FluxTheme.accent.withValues(alpha: 0.28)
                                : (widget.isDark ? Colors.white : Colors.black)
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

  void _cycleFontSize() {
    final cur = AppPrefs.fontSize.value;
    AppPrefs.fontSize.value = cur == 'Small'
        ? 'Medium'
        : (cur == 'Medium' ? 'Large' : 'Small');
    setState(() {});
    _showSnack('Chat font size set to ${AppPrefs.fontSize.value}');
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: widget.isDark ? Colors.white54 : Colors.black54,
        ),
      ),
    );
  }

  Widget _divider() {
    return Divider(
      height: 1,
      indent: 60,
      color: (widget.isDark ? Colors.white : Colors.black).withValues(
        alpha: 0.08,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 94, 16, 118),
      children: [
        _sectionHeader('Appearance & Chats'),
        GlassContainer(
          isCrystal: true,
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.indigoAccent,
                  child: Icon(
                    Icons.dark_mode_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Dark Mode'),
                subtitle: Text(widget.isDark ? 'Liquid Dark' : 'Clean Light'),
                activeColor: FluxTheme.accentGlow,
                value: widget.isDark,
                onChanged: (_) => widget.onToggleTheme(),
              ),
              _divider(),
              ValueListenableBuilder<String>(
                valueListenable: AppPrefs.doubleTapEmoji,
                builder: (_, emoji, _) => ListTile(
                  leading: const CircleAvatar(
                    radius: 17,
                    backgroundColor: Colors.pinkAccent,
                    child: Icon(
                      Icons.touch_app_rounded,
                      size: 17,
                      color: Colors.white,
                    ),
                  ),
                  title: const Text('Double-Tap Reaction'),
                  subtitle: const Text('Quick reaction emoji'),
                  trailing: Text(emoji, style: const TextStyle(fontSize: 21)),
                  onTap: _showReactionPicker,
                ),
              ),
              _divider(),
              ListTile(
                leading: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.teal,
                  child: Icon(
                    Icons.text_fields_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Font Size'),
                subtitle: Text(AppPrefs.fontSize.value),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _cycleFontSize,
              ),
              _divider(),
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.blueAccent,
                  child: Icon(
                    Icons.keyboard_return_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Enter is Send'),
                subtitle: const Text('Enter key will send your message'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.enterIsSend.value,
                onChanged: (v) =>
                    setState(() => AppPrefs.enterIsSend.value = v),
              ),
            ],
          ),
        ),

        _sectionHeader('Privacy & Security'),
        GlassContainer(
          isCrystal: true,
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.green,
                  child: Icon(
                    Icons.visibility_outlined,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Last Seen & Online'),
                subtitle: const Text('Show when you are active'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.showOnlineStatus.value,
                onChanged: _updateOnlineVisibility,
              ),
              _divider(),
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.cyan,
                  child: Icon(
                    Icons.done_all_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Read Receipts'),
                subtitle: const Text('Show blue ticks when you read messages'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.readReceipts.value,
                onChanged: (v) =>
                    setState(() => AppPrefs.readReceipts.value = v),
              ),
              _divider(),
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.deepPurpleAccent,
                  child: Icon(
                    Icons.verified_user_outlined,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Call Screen Protection'),
                subtitle: const Text(
                  'Block screenshots & recording during calls',
                ),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.callScreenProtection.value,
                onChanged: (v) =>
                    setState(() => AppPrefs.callScreenProtection.value = v),
              ),
            ],
          ),
        ),

        _sectionHeader('Notifications & Calls'),
        GlassContainer(
          isCrystal: true,
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.orangeAccent,
                  child: Icon(
                    Icons.notifications_active_outlined,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Conversation Tones'),
                subtitle: const Text(
                  'Play sounds for incoming & outgoing messages',
                ),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.messageTones.value,
                onChanged: (v) {
                  setState(() => AppPrefs.messageTones.value = v);
                  if (v) AppPrefs.triggerMessageFeedback();
                },
              ),
              _divider(),
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.amber,
                  child: Icon(
                    Icons.vibration_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Vibrate'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.vibrate.value,
                onChanged: (v) {
                  setState(() => AppPrefs.vibrate.value = v);
                  if (v) AppPrefs.triggerMessageFeedback();
                },
              ),
              _divider(),
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.lightBlueAccent,
                  child: Icon(Icons.hd_rounded, size: 17, color: Colors.white),
                ),
                title: const Text('HD Video & Audio Calls'),
                subtitle: const Text('Use maximum quality supported by device'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.hdCalls.value,
                onChanged: (v) => setState(() => AppPrefs.hdCalls.value = v),
              ),
            ],
          ),
        ),

        _sectionHeader('Storage & App Updates'),
        GlassContainer(
          isCrystal: true,
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.blueGrey,
                  child: Icon(
                    Icons.wifi_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Auto-Download Media on Wi-Fi'),
                activeColor: FluxTheme.accentGlow,
                value: AppPrefs.autoDownloadWifi.value,
                onChanged: (v) =>
                    setState(() => AppPrefs.autoDownloadWifi.value = v),
              ),
              _divider(),
              ListTile(
                leading: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Colors.orange,
                  child: Icon(
                    Icons.cleaning_services_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Clear App Cache'),
                subtitle: const Text('Free up temporary memory'),
                onTap: () {
                  FluxCache.clearAll();
                  _showSnack('App cache cleared');
                },
              ),
              _divider(),
              ListTile(
                leading: const CircleAvatar(
                  radius: 17,
                  backgroundColor: FluxTheme.accent,
                  child: Icon(
                    Icons.system_update_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Check for Updates'),
                subtitle: const Text(
                  'Current version: v${UpdateService.currentVersion}',
                ),
                trailing: const Icon(Icons.refresh_rounded),
                onTap: () => UpdateService.checkForUpdate(
                  context,
                  showUpToDateSnack: true,
                ),
              ),
            ],
          ),
        ),

        _sectionHeader('Account'),
        GlassContainer(
          isCrystal: true,
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            leading: const CircleAvatar(
              radius: 17,
              backgroundColor: Colors.redAccent,
              child: Icon(
                Icons.delete_forever_rounded,
                size: 18,
                color: Colors.white,
              ),
            ),
            title: const Text(
              'Delete Account Permanently',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text('Permanently erase your account and data'),
            trailing: _deletingAccount
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.redAccent,
                    ),
                  )
                : const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.redAccent,
                  ),
            onTap: _deletingAccount ? null : _confirmDeleteAccount,
          ),
        ),
      ],
    );
  }
}
