import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_prefs.dart';
import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/full_screen_image_viewer.dart';
import '../calls/call_screen.dart';
import 'user_info_screen.dart';
import 'widgets/flux_attachment_sheet.dart';
import 'widgets/flux_emoji_picker.dart';
import '../../core/services/flux_cache.dart';

class ChatScreen extends StatefulWidget {
  final String chatId;
  final String otherUserId;
  final String otherUsername;

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.otherUserId,
    required this.otherUsername,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();
  final _picker = ImagePicker();
  final _supabase = Supabase.instance.client;
  late final Stream _messagesStream;
  late final Stream _otherProfileStream;
  late final Stream _chatStream;
  late final RealtimeChannel _typingChannel;

  bool _otherIsOnline = false;
  bool _otherIsTyping = false;
  bool _showEmojiBar = false;
  bool _hasText = false;
  bool _uploadingImage = false;
  bool _isSearching = false;
  String _searchQuery = '';

  int _disappearingSeconds = 0;
  int _pinnedIndex = 0;
  List _mutedBy = [];
  List _blockedBy = [];

  Timer? _typingTimer;
  Timer? _remoteTypingTimer;
  Timer? _expiryCheckTimer;

  String? _replyToText;
  String? _editingMessageId;

  final List<String> _reactionEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
  final List<String> _moreReactions = [
    '🔥',
    '💯',
    '🎉',
    '👏',
    '😍',
    '😎',
    '🤔',
    '😡',
    '🤝',
    '✨',
    '💀',
    '👀',
  ];

  static const List _timerOptions = [
    {'label': 'Off', 'seconds': 0},
    {'label': 'Just Seen (Delete on read)', 'seconds': -1},
    {'label': '1 minute (Test)', 'seconds': 60},
    {'label': '1 hour', 'seconds': 3600},
    {'label': '24 hours', 'seconds': 86400},
    {'label': '7 days', 'seconds': 604800},
  ];

  @override
  void initState() {
    super.initState();
    _messagesStream = _supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('chat_id', widget.chatId)
        .order('created_at', ascending: false);

    _otherProfileStream = _supabase
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', widget.otherUserId);

    _chatStream = _supabase
        .from('chats')
        .stream(primaryKey: ['id'])
        .eq('id', widget.chatId);

    _setupTypingChannel();
    _markMessagesAsRead();
    _cleanupExpiredMessages();

    _expiryCheckTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _cleanupExpiredMessages(),
    );
  }

  Future<void> _cleanupExpiredMessages() async {
    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await _supabase
          .from('messages')
          .delete()
          .eq('chat_id', widget.chatId)
          .lt('expires_at', nowIso);
    } catch (_) {}
  }

  String _formatTimerShort(int sec) {
    if (sec == -1) return 'Seen';
    if (sec == 60) return '1m';
    if (sec == 3600) return '1h';
    if (sec == 86400) return '24h';
    if (sec == 604800) return '7d';
    return '${sec}s';
  }

  String _formatTimerLabel(int seconds) {
    if (seconds == -1) return 'Just Seen';
    if (seconds <= 0) return 'Off';
    if (seconds == 60) return '1 minute';
    if (seconds == 3600) return '1 hour';
    if (seconds == 86400) return '24 hours';
    if (seconds == 604800) return '7 days';
    return '$seconds sec';
  }

  void _setupTypingChannel() {
    final myId = _supabase.auth.currentUser?.id;
    _typingChannel = _supabase.channel('typing_${widget.chatId}');
    _typingChannel
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            if (payload['user_id'] != myId && mounted) {
              setState(() => _otherIsTyping = payload['is_typing'] == true);
              _remoteTypingTimer?.cancel();
              if (_otherIsTyping) {
                _remoteTypingTimer = Timer(const Duration(seconds: 3), () {
                  if (mounted) setState(() => _otherIsTyping = false);
                });
              }
            }
          },
        )
        .subscribe();
  }

  void _onTextChanged(String val) {
    final hasContent = val.trim().isNotEmpty;
    if (hasContent != _hasText) {
      setState(() => _hasText = hasContent);
    }

    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;

    _typingChannel.sendBroadcastMessage(
      event: 'typing',
      payload: {'user_id': myId, 'is_typing': hasContent},
    );

    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _typingChannel.sendBroadcastMessage(
        event: 'typing',
        payload: {'user_id': myId, 'is_typing': false},
      );
    });
  }

  Future<void> _markMessagesAsRead() async {
    if (!AppPrefs.readReceipts.value) return;
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    await _supabase
        .from('messages')
        .update({'is_read': true, 'is_delivered': true})
        .eq('chat_id', widget.chatId)
        .neq('sender_id', myId)
        .eq('is_read', false);

    if (_disappearingSeconds == -1) {
      Future.delayed(const Duration(seconds: 2), () async {
        try {
          await _supabase
              .from('messages')
              .delete()
              .eq('chat_id', widget.chatId)
              .neq('sender_id', myId)
              .eq('is_read', true);
        } catch (_) {}
      });
    }
  }

  Future<void> _sendMessage() async {
    if (_blockedBy.isNotEmpty) return;
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;

    final myId = _supabase.auth.currentUser!.id;
    _msgCtrl.clear();
    AppPrefs.triggerMessageFeedback();
    _onTextChanged('');

    if (_editingMessageId != null) {
      final editId = _editingMessageId!;
      setState(() => _editingMessageId = null);
      await _supabase
          .from('messages')
          .update({'content': text, 'is_edited': true})
          .eq('id', editId);
      return;
    }

    final replyText = _replyToText;
    setState(() => _replyToText = null);

    final String? expiresAt = _disappearingSeconds > 0
        ? DateTime.now()
              .toUtc()
              .add(Duration(seconds: _disappearingSeconds))
              .toIso8601String()
        : null;

    await _supabase.from('messages').insert({
      'chat_id': widget.chatId,
      'sender_id': myId,
      'content': text,
      'is_delivered': _otherIsOnline,
      if (replyText != null) 'reply_to_text': replyText,
      if (expiresAt != null) 'expires_at': expiresAt,
    });

    await _supabase
        .from('chats')
        .update({
          'last_message': text,
          'last_message_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', widget.chatId);
  }

  void _showDisappearingSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.of(context).padding.top + 54;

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
                      width: 240,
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(16, 13, 16, 8),
                            child: Text(
                              'Auto-delete Messages',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: FluxTheme.accentGlow,
                              ),
                            ),
                          ),
                          Divider(
                            height: 1,
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                          ),
                          ..._timerOptions.map((opt) {
                            final map = opt as Map;
                            final sec = map['seconds'] as int;
                            final label = map['label'].toString();
                            final selected = _disappearingSeconds == sec;
                            return InkWell(
                              onTap: () async {
                                Navigator.pop(ctx);
                                await _supabase
                                    .from('chats')
                                    .update({'disappearing_seconds': sec})
                                    .eq('id', widget.chatId);
                                _showSnack(
                                  sec == 0
                                      ? 'Auto-delete turned Off'
                                      : 'Auto-delete set to ${_formatTimerLabel(sec)}',
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_off_rounded,
                                      size: 18,
                                      color: selected
                                          ? FluxTheme.accentGlow
                                          : (isDark
                                                ? Colors.white54
                                                : Colors.black45),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                        ],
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

  Future<void> _toggleMute() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(_mutedBy.map((e) => e.toString()));
    final wasMuted = updated.contains(myId);
    if (wasMuted) {
      updated.remove(myId);
    } else {
      updated.add(myId);
    }
    await _supabase
        .from('chats')
        .update({'muted_by': updated})
        .eq('id', widget.chatId);
    _showSnack(wasMuted ? 'Notifications unmuted' : 'Chat muted');
  }

  Future<void> _toggleBlock() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    final updated = List<String>.from(_blockedBy.map((e) => e.toString()));
    final isBlocked = updated.contains(myId);

    if (!isBlocked) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Block @${widget.otherUsername}?'),
          content: const Text(
            'Blocked user aapko messages ya calls nahi kar payega. Aap kabhi bhi unblock kar sakte hain.',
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
              child: const Text('Block'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      updated.add(myId);
    } else {
      updated.remove(myId);
    }

    await _supabase
        .from('chats')
        .update({'blocked_by': updated})
        .eq('id', widget.chatId);
    _showSnack(
      isBlocked
          ? '@${widget.otherUsername} unblocked'
          : '@${widget.otherUsername} blocked',
    );
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear History?'),
        content: Text(
          '@${widget.otherUsername} ke saath saare messages delete ho jayenge.',
        ),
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

    await _supabase.from('messages').delete().eq('chat_id', widget.chatId);
    await _supabase
        .from('chats')
        .update({'last_message': ''})
        .eq('id', widget.chatId);
    _showSnack('Chat history cleared');
  }

  Future<void> _confirmDeleteChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Chat?'),
        content: Text(
          '@${widget.otherUsername} ki poori chat aur saare messages permanently delete ho jayenge.',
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

    await _supabase.from('messages').delete().eq('chat_id', widget.chatId);
    await _supabase.from('chats').delete().eq('id', widget.chatId);
    if (mounted) Navigator.pop(context);
  }

  void _startCallSafe(bool isVideo) {
    final myId = _supabase.auth.currentUser?.id;
    if (_blockedBy.isNotEmpty) {
      final iBlocked =
          myId != null && _blockedBy.map((e) => e.toString()).contains(myId);
      _showSnack(
        iBlocked
            ? 'Unblock @${widget.otherUsername} to call'
            : 'Cannot call this user',
      );
      return;
    }
    CallScreen.startCall(
      context: context,
      otherUserId: widget.otherUserId,
      otherUsername: widget.otherUsername,
      isVideo: isVideo,
    );
  }

  void _showChatTopMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.of(context).padding.top + 54;
    final myId = _supabase.auth.currentUser?.id;
    final isMuted =
        myId != null && _mutedBy.map((e) => e.toString()).contains(myId);
    final iBlocked =
        myId != null && _blockedBy.map((e) => e.toString()).contains(myId);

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
                      width: 225,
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
                        children: [
                          _menuItem(
                            icon: Icons.timer_outlined,
                            label: _disappearingSeconds != 0
                                ? 'Auto-delete (${_formatTimerShort(_disappearingSeconds)})'
                                : 'Auto-delete',
                            onTap: () {
                              Navigator.pop(ctx);
                              _showDisappearingSheet();
                            },
                          ),
                          Divider(
                            height: 1,
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                          ),
                          _menuItem(
                            icon: Icons.search_rounded,
                            label: 'Search',
                            onTap: () {
                              Navigator.pop(ctx);
                              setState(() => _isSearching = true);
                            },
                          ),
                          _menuItem(
                            icon: isMuted
                                ? Icons.notifications_active_outlined
                                : Icons.notifications_off_outlined,
                            label: isMuted ? 'Unmute' : 'Mute',
                            onTap: () {
                              Navigator.pop(ctx);
                              _toggleMute();
                            },
                          ),
                          _menuItem(
                            icon: Icons.call_outlined,
                            label: 'Call',
                            onTap: () {
                              Navigator.pop(ctx);
                              _startCallSafe(false);
                            },
                          ),
                          _menuItem(
                            icon: Icons.videocam_outlined,
                            label: 'Video Call',
                            onTap: () {
                              Navigator.pop(ctx);
                              _startCallSafe(true);
                            },
                          ),
                          _menuItem(
                            icon: Icons.wallpaper_rounded,
                            label: 'Change Wallpaper',
                            onTap: () {
                              Navigator.pop(ctx);
                              _showSnack('Chat wallpaper coming soon');
                            },
                          ),
                          _menuItem(
                            icon: iBlocked
                                ? Icons.lock_open_rounded
                                : Icons.block_rounded,
                            label: iBlocked ? 'Unblock user' : 'Block user',
                            color: iBlocked ? Colors.greenAccent : null,
                            onTap: () {
                              Navigator.pop(ctx);
                              _toggleBlock();
                            },
                          ),
                          Divider(
                            height: 1,
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                          ),
                          _menuItem(
                            icon: Icons.cleaning_services_outlined,
                            label: 'Clear history',
                            onTap: () {
                              Navigator.pop(ctx);
                              _confirmClearHistory();
                            },
                          ),
                          _menuItem(
                            icon: Icons.delete_outline_rounded,
                            label: 'Delete Chat',
                            color: Colors.redAccent,
                            onTap: () {
                              Navigator.pop(ctx);
                              _confirmDeleteChat();
                            },
                          ),
                        ],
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

  void _showAttachmentSheet() {
    _focusNode.unfocus();
    if (_showEmojiBar) setState(() => _showEmojiBar = false);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.25),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: FluxAttachmentSheet(
            onGallery: () {
              Navigator.pop(ctx);
              _pickAndSendImage(source: ImageSource.gallery);
            },
            onCamera: () {
              Navigator.pop(ctx);
              _pickAndSendImage(source: ImageSource.camera);
            },
            onDocument: () {
              Navigator.pop(ctx);
              _showSnack('Document sharing coming soon');
            },
            onAudio: () {
              Navigator.pop(ctx);
              _showSnack('Audio sharing coming soon');
            },
            onContact: () {
              Navigator.pop(ctx);
              _showSnack('Contact sharing coming soon');
            },
            onPoll: () {
              Navigator.pop(ctx);
              _showSnack('Polls coming soon');
            },
          ),
        );
      },
      transitionBuilder: (ctx, anim, secAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            alignment: Alignment.bottomRight,
            child: child,
          ),
        );
      },
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _pickAndSendImage({
    ImageSource source = ImageSource.gallery,
  }) async {
    if (_blockedBy.isNotEmpty) return;
    final picked = await _picker.pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1200,
    );
    if (picked == null) return;

    setState(() => _uploadingImage = true);
    try {
      final myId = _supabase.auth.currentUser!.id;
      final bytes = await picked.readAsBytes();
      final path =
          'chat_media/${widget.chatId}/${DateTime.now().millisecondsSinceEpoch}.jpg';

      await _supabase.storage
          .from('flux-media')
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );

      final imageUrl = _supabase.storage.from('flux-media').getPublicUrl(path);
      final replyText = _replyToText;
      if (mounted) setState(() => _replyToText = null);

      final String? expiresAt = _disappearingSeconds > 0
          ? DateTime.now()
                .toUtc()
                .add(Duration(seconds: _disappearingSeconds))
                .toIso8601String()
          : null;

      await _supabase.from('messages').insert({
        'chat_id': widget.chatId,
        'sender_id': myId,
        'content': '📷 Photo',
        'image_url': imageUrl,
        'is_delivered': _otherIsOnline,
        if (replyText != null) 'reply_to_text': replyText,
        if (expiresAt != null) 'expires_at': expiresAt,
      });

      await _supabase
          .from('chats')
          .update({
            'last_message': '📷 Photo',
            'last_message_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', widget.chatId);
    } catch (_) {
      _showSnack('Photo upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _setReaction(String msgId, String? emoji) async {
    await _supabase
        .from('messages')
        .update({'reaction': emoji})
        .eq('id', msgId);
  }

  Future<void> _togglePin(String msgId, bool currentlyPinned) async {
    await _supabase
        .from('messages')
        .update({'is_pinned': !currentlyPinned})
        .eq('id', msgId);
  }

  Future<void> _deleteMessage(String msgId) async {
    await _supabase
        .from('messages')
        .update({
          'is_deleted': true,
          'is_pinned': false,
          'content': 'This message was deleted',
          'image_url': null,
          'reaction': null,
        })
        .eq('id', msgId);
  }

  Future<void> _showForwardSheet(String content, String? imageUrl) async {
    final myId = _supabase.auth.currentUser!.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final chatsData = await _supabase
        .from('chats')
        .select('id, user1_id, user2_id')
        .or('user1_id.eq.$myId,user2_id.eq.$myId')
        .order('last_message_at', ascending: false);

    final chats = List.from(chatsData);
    if (!mounted) return;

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
                'Forward to...',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (chats.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No chats available'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: chats.length,
                  itemBuilder: (_, i) {
                    final chat = chats[i] as Map;
                    final targetChatId = chat['id'].toString();
                    final otherId = chat['user1_id'] == myId
                        ? chat['user2_id'].toString()
                        : chat['user1_id'].toString();

                    return FutureBuilder(
                      future: _supabase
                          .from('profiles')
                          .select('username, avatar_url')
                          .eq('id', otherId)
                          .maybeSingle(),
                      builder: (_, snap) {
                        final user = snap.data as Map?;
                        final name = user?['username']?.toString() ?? '...';
                        final avatar = user?['avatar_url']?.toString();
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: FluxTheme.accent,
                            backgroundImage:
                                (avatar != null && avatar.isNotEmpty)
                                ? NetworkImage(avatar)
                                : null,
                            child: (avatar == null || avatar.isEmpty)
                                ? Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(color: Colors.white),
                                  )
                                : null,
                          ),
                          title: Text(name),
                          trailing: const Icon(Icons.send_rounded, size: 18),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await _supabase.from('messages').insert({
                              'chat_id': targetChatId,
                              'sender_id': myId,
                              'content': content,
                              if (imageUrl != null && imageUrl.isNotEmpty)
                                'image_url': imageUrl,
                              'is_forwarded': true,
                            });
                            await _supabase
                                .from('chats')
                                .update({
                                  'last_message': content,
                                  'last_message_at': DateTime.now()
                                      .toUtc()
                                      .toIso8601String(),
                                })
                                .eq('id', targetChatId);

                            _showSnack('Forwarded to @$name');
                          },
                        );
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

  void _showMoreReactionsDialog(String msgId) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E28) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(14),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: _moreReactions.map((emoji) {
            return GestureDetector(
              onTap: () {
                Navigator.pop(ctx);
                _setReaction(msgId, emoji);
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(emoji, style: const TextStyle(fontSize: 24)),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showFloatingMenu(BuildContext bubbleCtx, Map msg, bool isMe) {
    final isDeleted = msg['is_deleted'] == true;
    if (isDeleted) return;

    final box = bubbleCtx.findRenderObject() as RenderBox?;
    if (box == null) return;

    final pos = box.localToGlobal(Offset.zero);
    final size = box.size;
    final screenH = MediaQuery.of(context).size.height;
    final topPad = MediaQuery.of(context).padding.top + 60;

    final msgId = msg['id'].toString();
    final content = (msg['content'] ?? '').toString();
    final imageUrl = msg['image_url']?.toString();
    final hasImage = imageUrl != null && imageUrl.isNotEmpty;
    final isNonEditable =
        hasImage ||
        content.startsWith('🎤') ||
        content.startsWith('📞') ||
        content.startsWith('📹');
    final currentReaction = msg['reaction']?.toString();
    final isPinned = msg['is_pinned'] == true;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final double menuHeight = isMe ? 305.0 : 225.0;
    final bool openAbove = (pos.dy + size.height + menuHeight + 20) > screenH;

    final double topPosition = openAbove
        ? (pos.dy - menuHeight - 6).clamp(topPad, screenH - menuHeight - 16)
        : (pos.dy + size.height + 6).clamp(topPad, screenH - menuHeight - 16);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 190),
      pageBuilder: (ctx, anim1, anim2) {
        return Stack(
          children: [
            Positioned(
              top: topPosition,
              right: isMe ? 14 : null,
              left: isMe ? null : 14,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  crossAxisAlignment: isMe
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (isDark
                                        ? const Color(0xFF1E1E28)
                                        : Colors.white)
                                    .withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: (isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.12),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 14,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ..._reactionEmojis.map((emoji) {
                                final selected = currentReaction == emoji;
                                return GestureDetector(
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    _setReaction(
                                      msgId,
                                      selected ? null : emoji,
                                    );
                                  },
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? FluxTheme.accent.withValues(
                                              alpha: 0.30,
                                            )
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      emoji,
                                      style: const TextStyle(fontSize: 19),
                                    ),
                                  ),
                                );
                              }),
                              GestureDetector(
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _showMoreReactionsDialog(msgId);
                                },
                                child: Container(
                                  margin: const EdgeInsets.only(left: 4),
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color:
                                        (isDark ? Colors.white : Colors.black)
                                            .withValues(alpha: 0.10),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.black54,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                        child: Container(
                          width: 185,
                          decoration: BoxDecoration(
                            color:
                                (isDark
                                        ? const Color(0xFF1E1E28)
                                        : Colors.white)
                                    .withValues(alpha: 0.93),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: (isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.12),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 14,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _menuItem(
                                icon: Icons.reply_rounded,
                                label: 'Reply',
                                onTap: () {
                                  Navigator.pop(ctx);
                                  setState(() {
                                    _editingMessageId = null;
                                    _replyToText = content;
                                  });
                                },
                              ),
                              if (!hasImage)
                                _menuItem(
                                  icon: Icons.copy_rounded,
                                  label: 'Copy',
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    Clipboard.setData(
                                      ClipboardData(text: content),
                                    );
                                    _showSnack('Copied to clipboard');
                                  },
                                ),
                              _menuItem(
                                icon: Icons.forward_rounded,
                                label: 'Forward',
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _showForwardSheet(content, imageUrl);
                                },
                              ),
                              _menuItem(
                                icon: Icons.push_pin_outlined,
                                label: isPinned ? 'Unpin' : 'Pin',
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _togglePin(msgId, isPinned);
                                },
                              ),
                              if (isMe) ...[
                                Divider(
                                  height: 1,
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.08),
                                ),
                                if (!isNonEditable)
                                  _menuItem(
                                    icon: Icons.edit_rounded,
                                    label: 'Edit',
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      setState(() {
                                        _replyToText = null;
                                        _editingMessageId = msgId;
                                        _msgCtrl.text = content;
                                        _hasText = content.trim().isNotEmpty;
                                      });
                                    },
                                  ),
                                _menuItem(
                                  icon: Icons.delete_outline_rounded,
                                  label: 'Delete',
                                  color: Colors.redAccent,
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    _deleteMessage(msgId);
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            alignment: Alignment(isMe ? 0.8 : -0.8, openAbove ? 0.8 : -0.8),
            child: child,
          ),
        );
      },
    );
  }

  Widget _menuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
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

  String _formatTime(dynamic rawTime) {
    if (rawTime == null) return '';
    final dt = DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _remoteTypingTimer?.cancel();
    _expiryCheckTimer?.cancel();
    _supabase.removeChannel(_typingChannel);
    _msgCtrl.dispose();
    _searchCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myId = _supabase.auth.currentUser!.id;

    return StreamBuilder(
      stream: _chatStream,
      builder: (context, chatSnap) {
        final cRows = (chatSnap.data as List?) ?? [];
        final chatRow = cRows.isNotEmpty ? cRows.first as Map : null;
        _disappearingSeconds = (chatRow?['disappearing_seconds'] ?? 0) as int;
        _mutedBy = (chatRow?['muted_by'] as List?) ?? [];
        _blockedBy = (chatRow?['blocked_by'] as List?) ?? [];

        final iBlocked = _blockedBy.map((e) => e.toString()).contains(myId);
        final anyBlocked = _blockedBy.isNotEmpty;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: (isDark ? Colors.black : Colors.white).withValues(
              alpha: 0.65,
            ),
            elevation: 0,
            titleSpacing: 0,
            title: _isSearching
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                    decoration: const InputDecoration(
                      hintText: 'Search messages...',
                      border: InputBorder.none,
                    ),
                  )
                : StreamBuilder(
                    stream: _otherProfileStream,
                    builder: (context, snap) {
                      final rows = (snap.data as List?) ?? [];
                      final profile = rows.isNotEmpty
                          ? rows.first as Map
                          : null;
                      final liveName =
                          profile?['username']?.toString() ??
                          widget.otherUsername;
                      final avatarUrl = profile?['avatar_url']?.toString();
                      final isOnline = profile?['is_online'] == true;
                      _otherIsOnline = isOnline;

                      String statusText;
                      Color statusColor;
                      if (anyBlocked) {
                        statusText = iBlocked ? 'Blocked' : 'Unavailable';
                        statusColor = Colors.redAccent;
                      } else if (_otherIsTyping) {
                        statusText = 'typing...';
                        statusColor = Colors.cyanAccent;
                      } else if (isOnline) {
                        statusText = 'Online';
                        statusColor = Colors.greenAccent.shade400;
                      } else {
                        statusText = profile?['last_seen'] != null
                            ? 'Last seen ${_formatTime(profile!['last_seen'])}'
                            : 'Offline';
                        statusColor = isDark ? Colors.white54 : Colors.black54;
                      }

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () async {
                          final res = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => UserInfoScreen(
                                chatId: widget.chatId,
                                otherUserId: widget.otherUserId,
                                otherUsername: liveName,
                              ),
                            ),
                          );
                          if (res == 'open_search' && mounted) {
                            setState(() => _isSearching = true);
                          }
                        },
                        child: Row(
                          children: [
                            Stack(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: FluxTheme.accent,
                                  backgroundImage:
                                      (avatarUrl != null &&
                                          avatarUrl.isNotEmpty)
                                      ? NetworkImage(avatarUrl)
                                      : null,
                                  child:
                                      (avatarUrl == null || avatarUrl.isEmpty)
                                      ? Text(
                                          liveName.isNotEmpty
                                              ? liveName[0].toUpperCase()
                                              : '?',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                ),
                                if (isOnline && !anyBlocked)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 11,
                                      height: 11,
                                      decoration: BoxDecoration(
                                        color: Colors.greenAccent.shade400,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isDark
                                              ? Colors.black
                                              : Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    liveName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            actions: _isSearching
                ? [
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        setState(() {
                          _isSearching = false;
                          _searchQuery = '';
                          _searchCtrl.clear();
                        });
                      },
                    ),
                  ]
                : [
                    if (_disappearingSeconds != 0)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: FluxTheme.accent.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _formatTimerShort(_disappearingSeconds),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: FluxTheme.accentGlow,
                              ),
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Video Call',
                      icon: const Icon(Icons.videocam_outlined),
                      onPressed: () => _startCallSafe(true),
                    ),
                    IconButton(
                      tooltip: 'Audio Call',
                      icon: const Icon(Icons.call_outlined),
                      onPressed: () => _startCallSafe(false),
                    ),
                    IconButton(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_vert_rounded),
                      onPressed: _showChatTopMenu,
                    ),
                  ],
          ),
          body: Column(
            children: [
              Expanded(
                child: StreamBuilder(
                  initialData: FluxCache.messagesByChat[widget.chatId],
                  stream: _messagesStream,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final rawMessages = snapshot.data as List;
                    FluxCache.messagesByChat[widget.chatId] = rawMessages;
                    final nowUtc = DateTime.now().toUtc();

                    var messages = rawMessages.where((m) {
                      final map = m as Map;
                      final exp = map['expires_at']?.toString();
                      if (exp == null || exp.isEmpty) return true;
                      final expDt = DateTime.tryParse(exp);
                      return expDt == null || expDt.isAfter(nowUtc);
                    }).toList();

                    if (_searchQuery.isNotEmpty) {
                      final q = _searchQuery.toLowerCase();
                      messages = messages.where((m) {
                        final map = m as Map;
                        return (map['content'] ?? '')
                            .toString()
                            .toLowerCase()
                            .contains(q);
                      }).toList();
                    }

                    final hasUnreadIncoming = messages.any((m) {
                      final map = m as Map;
                      return map['sender_id'] != myId &&
                          map['is_read'] == false;
                    });
                    if (hasUnreadIncoming) {
                      _markMessagesAsRead();
                    }

                    final pinnedMsgs = messages.where((m) {
                      final map = m as Map;
                      return map['is_pinned'] == true &&
                          map['is_deleted'] != true;
                    }).toList();

                    final Map? pinnedMsg = pinnedMsgs.isNotEmpty
                        ? pinnedMsgs[_pinnedIndex % pinnedMsgs.length] as Map
                        : null;

                    if (messages.isEmpty) {
                      return Center(
                        child: Text(
                          _searchQuery.isNotEmpty
                              ? 'No matching messages'
                              : 'Say hi to @${widget.otherUsername}',
                          style: TextStyle(
                            color: isDark ? Colors.white54 : Colors.black45,
                          ),
                        ),
                      );
                    }

                    return Column(
                      children: [
                        if (pinnedMsg != null && !_isSearching)
                          GestureDetector(
                            onTap: () {
                              if (pinnedMsgs.length > 1) {
                                setState(() {
                                  _pinnedIndex =
                                      (_pinnedIndex + 1) % pinnedMsgs.length;
                                });
                              }
                            },
                            onHorizontalDragEnd: (_) {
                              if (pinnedMsgs.length > 1) {
                                setState(() {
                                  _pinnedIndex =
                                      (_pinnedIndex + 1) % pinnedMsgs.length;
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: (isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: isDark ? 0.08 : 0.05),
                                border: Border(
                                  bottom: BorderSide(
                                    color:
                                        (isDark ? Colors.white : Colors.black)
                                            .withValues(alpha: 0.08),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.push_pin_rounded,
                                    size: 16,
                                    color: FluxTheme.accentGlow,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      (pinnedMsg['content'] ?? '').toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  if (pinnedMsgs.length > 1)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Text(
                                        '${(_pinnedIndex % pinnedMsgs.length) + 1}/${pinnedMsgs.length}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: FluxTheme.accentGlow,
                                        ),
                                      ),
                                    ),
                                  GestureDetector(
                                    onTap: () => _togglePin(
                                      pinnedMsg['id'].toString(),
                                      true,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 17,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            reverse: true,
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final msg = messages[index] as Map;
                              final isMe = msg['sender_id'] == myId;
                              final isRead = msg['is_read'] == true;
                              final isDelivered =
                                  msg['is_delivered'] == true || _otherIsOnline;
                              final isDeleted = msg['is_deleted'] == true;
                              final isEdited = msg['is_edited'] == true;
                              final isForwarded = msg['is_forwarded'] == true;
                              final isPinned = msg['is_pinned'] == true;
                              final hasTimer = msg['expires_at'] != null;
                              final replyText = msg['reply_to_text']
                                  ?.toString();
                              final imageUrl = msg['image_url']?.toString();
                              final hasImage =
                                  imageUrl != null &&
                                  imageUrl.isNotEmpty &&
                                  !isDeleted;
                              final content = (msg['content'] ?? '').toString();
                              final reaction = msg['reaction']?.toString();
                              final timeText = _formatTime(msg['created_at']);

                              IconData tickIcon = Icons.done_rounded;
                              Color tickColor = Colors.white70;
                              if (isRead) {
                                tickIcon = Icons.done_all_rounded;
                                tickColor = Colors.cyanAccent;
                              } else if (isDelivered) {
                                tickIcon = Icons.done_all_rounded;
                                tickColor = Colors.white70;
                              }

                              return Dismissible(
                                key: ValueKey('swipe_${msg['id']}'),
                                direction: isDeleted
                                    ? DismissDirection.none
                                    : DismissDirection.startToEnd,
                                confirmDismiss: (_) async {
                                  setState(() {
                                    _editingMessageId = null;
                                    _replyToText = content;
                                  });
                                  return false;
                                },
                                background: const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 16),
                                    child: Icon(
                                      Icons.reply_rounded,
                                      color: Colors.white54,
                                    ),
                                  ),
                                ),
                                child: Align(
                                  alignment: isMe
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Builder(
                                    builder: (bubbleCtx) => GestureDetector(
                                      onLongPress: () => _showFloatingMenu(
                                        bubbleCtx,
                                        msg,
                                        isMe,
                                      ),
                                      onSecondaryTap: () => _showFloatingMenu(
                                        bubbleCtx,
                                        msg,
                                        isMe,
                                      ),
                                      onDoubleTap: () {
                                        if (isDeleted) return;
                                        final quick =
                                            AppPrefs.doubleTapEmoji.value;
                                        _setReaction(
                                          msg['id'].toString(),
                                          reaction == quick ? null : quick,
                                        );
                                      },
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Container(
                                            margin: EdgeInsets.only(
                                              top: 4,
                                              bottom: reaction != null ? 16 : 4,
                                            ),
                                            padding: hasImage
                                                ? const EdgeInsets.fromLTRB(
                                                    6,
                                                    6,
                                                    6,
                                                    6,
                                                  )
                                                : const EdgeInsets.fromLTRB(
                                                    14,
                                                    9,
                                                    12,
                                                    7,
                                                  ),
                                            constraints: BoxConstraints(
                                              maxWidth:
                                                  MediaQuery.of(context)
                                                      .size
                                                      .width *
                                                  0.76,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isMe
                                                  ? FluxTheme.accent
                                                  : (isDark
                                                        ? Colors.white
                                                              .withValues(
                                                                alpha: 0.10,
                                                              )
                                                        : Colors.black
                                                              .withValues(
                                                                alpha: 0.07,
                                                              )),
                                              borderRadius: BorderRadius.only(
                                                topLeft: const Radius.circular(
                                                  18,
                                                ),
                                                topRight: const Radius.circular(
                                                  18,
                                                ),
                                                bottomLeft: Radius.circular(
                                                  isMe ? 18 : 4,
                                                ),
                                                bottomRight: Radius.circular(
                                                  isMe ? 4 : 18,
                                                ),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (isForwarded && !isDeleted)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          bottom: 4,
                                                          right: 4,
                                                        ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons.forward_rounded,
                                                          size: 13,
                                                          color: isMe
                                                              ? Colors.white70
                                                              : Colors.grey,
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Text(
                                                          'Forwarded',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontStyle: FontStyle
                                                                .italic,
                                                            color: isMe
                                                                ? Colors.white70
                                                                : Colors.grey,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                if (replyText != null &&
                                                    !isDeleted)
                                                  Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                          bottom: 6,
                                                        ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 4,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.20,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                      border: const Border(
                                                        left: BorderSide(
                                                          color:
                                                              Colors.cyanAccent,
                                                          width: 3,
                                                        ),
                                                      ),
                                                    ),
                                                    child: Text(
                                                      replyText,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.white70,
                                                      ),
                                                    ),
                                                  ),
                                                if (hasImage)
                                                  GestureDetector(
                                                    onTap: () => Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (_) =>
                                                            FullScreenImageViewer(
                                                              imageUrl:
                                                                  imageUrl,
                                                              title: isMe
                                                                  ? 'You'
                                                                  : widget
                                                                        .otherUsername,
                                                            ),
                                                      ),
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            13,
                                                          ),
                                                      child: Image.network(
                                                        imageUrl,
                                                        width: 230,
                                                        height: 230,
                                                        fit: BoxFit.cover,
                                                        loadingBuilder:
                                                            (
                                                              ctx,
                                                              child,
                                                              progress,
                                                            ) {
                                                              if (progress ==
                                                                  null) {
                                                                return child;
                                                              }
                                                              return const SizedBox(
                                                                width: 230,
                                                                height: 230,
                                                                child: Center(
                                                                  child: CircularProgressIndicator(
                                                                    color: Colors
                                                                        .white,
                                                                  ),
                                                                ),
                                                              );
                                                            },
                                                      ),
                                                    ),
                                                  ),
                                                if (!hasImage ||
                                                    content != '📷 Photo')
                                                  Padding(
                                                    padding: hasImage
                                                        ? const EdgeInsets.fromLTRB(
                                                            6,
                                                            6,
                                                            6,
                                                            0,
                                                          )
                                                        : EdgeInsets.zero,
                                                    child: Text(
                                                      content,
                                                      style: TextStyle(
                                                        fontStyle: isDeleted
                                                            ? FontStyle.italic
                                                            : FontStyle.normal,
                                                        color: isDeleted
                                                            ? (isMe
                                                                  ? Colors
                                                                        .white60
                                                                  : Colors.grey)
                                                            : (isMe
                                                                  ? Colors.white
                                                                  : (isDark
                                                                        ? Colors
                                                                              .white
                                                                        : Colors
                                                                              .black87)),
                                                        fontSize: AppPrefs
                                                            .chatFontSize,
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(height: 4),
                                                Padding(
                                                  padding: hasImage
                                                      ? const EdgeInsets.only(
                                                          right: 4,
                                                        )
                                                      : EdgeInsets.zero,
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      if (hasTimer &&
                                                          !isDeleted)
                                                        Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                right: 4,
                                                              ),
                                                          child: Icon(
                                                            Icons
                                                                .timer_outlined,
                                                            size: 11,
                                                            color: isMe
                                                                ? Colors.white70
                                                                : Colors.grey,
                                                          ),
                                                        ),
                                                      if (isPinned &&
                                                          !isDeleted)
                                                        Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                right: 4,
                                                              ),
                                                          child: Icon(
                                                            Icons
                                                                .push_pin_rounded,
                                                            size: 11,
                                                            color: isMe
                                                                ? Colors.white70
                                                                : Colors.grey,
                                                          ),
                                                        ),
                                                      if (isEdited &&
                                                          !isDeleted)
                                                        Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                right: 4,
                                                              ),
                                                          child: Text(
                                                            'edited',
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontStyle:
                                                                  FontStyle
                                                                      .italic,
                                                              color: isMe
                                                                  ? Colors
                                                                        .white60
                                                                  : Colors.grey,
                                                            ),
                                                          ),
                                                        ),
                                                      Text(
                                                        timeText,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: isMe
                                                              ? Colors.white70
                                                              : (isDark
                                                                    ? Colors
                                                                          .white54
                                                                    : Colors
                                                                          .black45),
                                                        ),
                                                      ),
                                                      if (isMe &&
                                                          !isDeleted) ...[
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Icon(
                                                          tickIcon,
                                                          size: 14,
                                                          color: tickColor,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (reaction != null && !isDeleted)
                                            Positioned(
                                              bottom: 2,
                                              right: isMe ? 8 : null,
                                              left: isMe ? null : 8,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: isDark
                                                      ? const Color(0xFF23232D)
                                                      : Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.2,
                                                          ),
                                                      blurRadius: 4,
                                                    ),
                                                  ],
                                                ),
                                                child: Text(
                                                  reaction,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // Blocked Banner OR Normal Input Dock
              if (anyBlocked)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                  color: (isDark ? Colors.black : Colors.white).withValues(
                    alpha: 0.7,
                  ),
                  child: SafeArea(
                    top: false,
                    child: iBlocked
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'You blocked @${widget.otherUsername}',
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black54,
                                ),
                              ),
                              const SizedBox(width: 10),
                              TextButton(
                                onPressed: _toggleBlock,
                                child: const Text(
                                  'Unblock',
                                  style: TextStyle(
                                    color: FluxTheme.accentGlow,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(
                            "You can't send messages to this chat.",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: isDark ? Colors.white54 : Colors.black45,
                            ),
                          ),
                  ),
                )
              else ...[
                // Reply / Edit Preview Bar
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: (_replyToText != null || _editingMessageId != null)
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: isDark ? 0.08 : 0.05),
                          child: Row(
                            children: [
                              Icon(
                                _editingMessageId != null
                                    ? Icons.edit_rounded
                                    : Icons.reply_rounded,
                                size: 18,
                                color: FluxTheme.accentGlow,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _editingMessageId != null
                                      ? 'Editing message'
                                      : _replyToText!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () => setState(() {
                                  _replyToText = null;
                                  _editingMessageId = null;
                                  _msgCtrl.clear();
                                  _hasText = false;
                                }),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),

                // WhatsApp-Style Glass Input Dock
                ClipRRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                      color: (isDark ? Colors.black : Colors.white).withValues(
                        alpha: 0.50,
                      ),
                      child: SafeArea(
                        top: false,
                        bottom: !_showEmojiBar,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                decoration: BoxDecoration(
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: isDark ? 0.09 : 0.06),
                                  borderRadius: BorderRadius.circular(26),
                                  border: Border.all(
                                    color:
                                        (isDark ? Colors.white : Colors.black)
                                            .withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    IconButton(
                                      onPressed: () {
                                        if (_showEmojiBar) {
                                          setState(() => _showEmojiBar = false);
                                          _focusNode.requestFocus();
                                        } else {
                                          _focusNode.unfocus();
                                          setState(() => _showEmojiBar = true);
                                        }
                                      },
                                      icon: Icon(
                                        _showEmojiBar
                                            ? Icons.keyboard_rounded
                                            : Icons.emoji_emotions_outlined,
                                        color: isDark
                                            ? Colors.white70
                                            : Colors.black54,
                                      ),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: _msgCtrl,
                                        focusNode: _focusNode,
                                        minLines: 1,
                                        maxLines: 5,
                                        textAlignVertical:
                                            TextAlignVertical.center,
                                        onTap: () {
                                          if (_showEmojiBar) {
                                            setState(
                                              () => _showEmojiBar = false,
                                            );
                                          }
                                        },
                                        onChanged: _onTextChanged,
                                        textInputAction:
                                            AppPrefs.enterIsSend.value
                                            ? TextInputAction.send
                                            : TextInputAction.newline,
                                        onSubmitted: AppPrefs.enterIsSend.value
                                            ? (_) => _sendMessage()
                                            : null,
                                        decoration: InputDecoration(
                                          hintText: _editingMessageId != null
                                              ? 'Edit message...'
                                              : 'Message...',
                                          isDense: true,
                                          border: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                vertical: 12,
                                              ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: _uploadingImage
                                          ? null
                                          : _showAttachmentSheet,
                                      icon: _uploadingImage
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Icon(
                                              Icons.attach_file_rounded,
                                              color: isDark
                                                  ? Colors.white70
                                                  : Colors.black54,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                if (_hasText || _editingMessageId != null) {
                                  _sendMessage();
                                } else {
                                  _showSnack('Voice notes coming soon!');
                                }
                              },
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: const BoxDecoration(
                                  color: FluxTheme.accent,
                                  shape: BoxShape.circle,
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  transitionBuilder: (child, anim) =>
                                      ScaleTransition(
                                        scale: anim,
                                        child: child,
                                      ),
                                  child: Icon(
                                    _editingMessageId != null
                                        ? Icons.check_rounded
                                        : (_hasText
                                              ? Icons.send_rounded
                                              : Icons.mic_rounded),
                                    key: ValueKey(
                                      _editingMessageId != null
                                          ? 'check'
                                          : (_hasText ? 'send' : 'mic'),
                                    ),
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Smooth Emoji Picker
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutQuart,
                  child: _showEmojiBar
                      ? FluxEmojiPicker(
                          onEmojiSelected: (emoji) {
                            _msgCtrl.text += emoji;
                            _onTextChanged(_msgCtrl.text);
                          },
                          onBackspace: () {
                            final text = _msgCtrl.text;
                            if (text.isNotEmpty) {
                              final chars = text.characters;
                              _msgCtrl.text = chars
                                  .take(chars.length - 1)
                                  .toString();
                              _onTextChanged(_msgCtrl.text);
                            }
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
