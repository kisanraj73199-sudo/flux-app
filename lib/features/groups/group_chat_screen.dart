import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_prefs.dart';
import '../../core/theme/flux_theme.dart';
import '../../shared/widgets/animated_emoji_message.dart';
import '../../shared/widgets/chat_date_chip.dart';
import '../../shared/widgets/flux_avatar.dart';
import '../../shared/widgets/full_screen_image_viewer.dart';
import '../../shared/widgets/whatsapp_bubble.dart';
import '../chats/user_info_screen.dart';
import 'group_info_screen.dart';

class GroupChatScreen extends StatefulWidget {
  final String groupId;
  final String groupName;

  const GroupChatScreen({
    super.key,
    required this.groupId,
    required this.groupName,
  });

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _focusNode = FocusNode();
  final _picker = ImagePicker();
  final _supabase = Supabase.instance.client;
  final Map _userCache = {};
  final Set _hiddenMsgIds = {};

  StreamSubscription? _groupSub;
  StreamSubscription? _membersSub;
  StreamSubscription? _msgsSub;

  Map? _group;
  List _members = [];
  List _messages = [];
  bool _loadingMessages = true;

  bool _uploading = false;
  String? _replyToText;

  static const List<Color> _senderColors = [
    Color(0xFF4FC3F7),
    Color(0xFFFF8A65),
    Color(0xFF81C784),
    Color(0xFFBA68C8),
    Color(0xFFFFD54F),
    Color(0xFFF06292),
    Color(0xFF4DB6AC),
    Color(0xFFA1887F),
    Color(0xFF7986CB),
    Color(0xFFAED581),
  ];

  Color _colorForUser(String uid) {
    int hash = 0;
    for (int i = 0; i < uid.length; i++) {
      hash = (hash * 31 + uid.codeUnitAt(i)) & 0x7fffffff;
    }
    return _senderColors[hash % _senderColors.length];
  }

  @override
  void initState() {
    super.initState();

    _groupSub = _supabase
        .from('groups')
        .stream(primaryKey: ['id'])
        .eq('id', widget.groupId)
        .listen((rows) {
          if (rows.isEmpty || !mounted) return;
          setState(() => _group = rows.first);
        }, onError: (_) {});

    _membersSub = _supabase
        .from('group_members')
        .stream(primaryKey: ['id'])
        .eq('group_id', widget.groupId)
        .listen((rows) {
          if (!mounted) return;
          setState(() => _members = List.from(rows));
        }, onError: (_) {});

    _msgsSub = _supabase
        .from('group_messages')
        .stream(primaryKey: ['id'])
        .eq('group_id', widget.groupId)
        .order('created_at', ascending: false)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() {
              _messages = List.from(rows);
              _loadingMessages = false;
            });
            _markGroupMsgsRead(rows);
          },
          onError: (_) {
            if (mounted && _loadingMessages) {
              setState(() => _loadingMessages = false);
            }
          },
        );
  }

  void _scrollToBottom() {
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        0.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _startReply(String content) {
    setState(() => _replyToText = content);
    _focusNode.requestFocus();
  }

  Future<void> _openUserInfo(String uid, String username) async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null || uid == myId) return;

    String chatId = '';
    try {
      final existing = await _supabase
          .from('chats')
          .select('id')
          .or(
            'and(user1_id.eq.$myId,user2_id.eq.$uid),and(user1_id.eq.$uid,user2_id.eq.$myId)',
          )
          .maybeSingle();
      if (existing != null) {
        chatId = existing['id'].toString();
      }
    } catch (_) {}

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserInfoScreen(
          chatId: chatId,
          otherUserId: uid,
          otherUsername: username,
        ),
      ),
    );
  }

  Future _getUserProfile(String uid) async {
    if (_userCache.containsKey(uid)) return _userCache[uid] as Map;
    final res = await _supabase
        .from('profiles')
        .select('username, avatar_url')
        .eq('id', uid)
        .maybeSingle();
    final profile = {
      'username': res?['username']?.toString() ?? 'User',
      'avatar_url': res?['avatar_url']?.toString(),
    };
    _userCache[uid] = profile;
    return profile;
  }

  Future<void> _markGroupMsgsRead(List msgs) async {
    if (!AppPrefs.readReceipts.value) return;
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;
    for (final m in msgs) {
      final map = m as Map;
      if (map['sender_id'] == myId) continue;
      final readBy = List<String>.from(
        ((map['read_by'] as List?) ?? []).map((e) => e.toString()),
      );
      if (!readBy.contains(myId)) {
        readBy.add(myId);
        await _supabase
            .from('group_messages')
            .update({'read_by': readBy})
            .eq('id', map['id']);
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    final myId = _supabase.auth.currentUser!.id;
    _msgCtrl.clear();
    _focusNode.unfocus();
    AppPrefs.triggerMessageFeedback();
    final reply = _replyToText;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final tempId = 'temp_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = {
      'id': tempId,
      'group_id': widget.groupId,
      'sender_id': myId,
      'content': text,
      'created_at': nowIso,
      'read_by': [myId],
      'is_deleted': false,
      if (reply != null) 'reply_to_text': reply,
    };

    setState(() {
      _replyToText = null;
      _messages.insert(0, optimistic);
    });
    _scrollToBottom();

    try {
      final inserted = await _supabase
          .from('group_messages')
          .insert({
            'group_id': widget.groupId,
            'sender_id': myId,
            'content': text,
            'read_by': [myId],
            if (reply != null) 'reply_to_text': reply,
          })
          .select()
          .single();

      if (mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => (m as Map)['id'] == tempId);
          if (idx != -1) {
            _messages[idx] = inserted;
          } else if (!_messages.any(
            (m) => (m as Map)['id'] == inserted['id'],
          )) {
            _messages.insert(0, inserted);
          }
        });
      }

      await _supabase
          .from('groups')
          .update({
            'last_message': text,
            'last_message_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', widget.groupId);
    } catch (_) {
      if (mounted) {
        setState(() {
          _messages.removeWhere((m) => (m as Map)['id'] == tempId);
        });
      }
    }
  }

  Future<void> _sendPhoto() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
      maxWidth: 1200,
    );
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      final myId = _supabase.auth.currentUser!.id;
      final bytes = await picked.readAsBytes();
      final path =
          'group_media/${widget.groupId}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _supabase.storage
          .from('flux-media')
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      final url = _supabase.storage.from('flux-media').getPublicUrl(path);
      await _supabase.from('group_messages').insert({
        'group_id': widget.groupId,
        'sender_id': myId,
        'content': '📷 Photo',
        'image_url': url,
        'read_by': [myId],
      });
      await _supabase
          .from('groups')
          .update({
            'last_message': '📷 Photo',
            'last_message_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', widget.groupId);
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _showMessageInfo(Map msg) {
    final readBy = List<String>.from(
      ((msg['read_by'] as List?) ?? []).map((e) => e.toString()),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1A1A22) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Message Info',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                'Read by (${readBy.length})',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.cyanAccent,
                ),
              ),
              const SizedBox(height: 8),
              ...readBy.map((uid) {
                return FutureBuilder(
                  future: _getUserProfile(uid),
                  builder: (_, snap) {
                    final data = snap.data as Map?;
                    return ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.done_all_rounded,
                        size: 18,
                        color: Colors.cyanAccent,
                      ),
                      title: Text(data?['username']?.toString() ?? '...'),
                    );
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showMsgMenu(Map msg, bool isMe) {
    final msgId = msg['id'].toString();
    final content = (msg['content'] ?? '').toString();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1A1A22) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Message Info'),
              onTap: () {
                Navigator.pop(ctx);
                _showMessageInfo(msg);
              },
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(ctx);
                _startReply(content);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy'),
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: content));
              },
            ),
            if (isMe)
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_rounded,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Delete for Everyone',
                  style: TextStyle(color: Colors.redAccent),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _supabase
                      .from('group_messages')
                      .update({
                        'is_deleted': true,
                        'content': 'This message was deleted',
                        'image_url': null,
                        'reaction': null,
                      })
                      .eq('id', msgId);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete for Me'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _hiddenMsgIds.add(msgId));
              },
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
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final p = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $p';
  }

  @override
  void dispose() {
    _groupSub?.cancel();
    _membersSub?.cancel();
    _msgsSub?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final myId = _supabase.auth.currentUser!.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final name = _group?['name']?.toString() ?? widget.groupName;
    final avatarUrl = _group?['avatar_url']?.toString();
    final onlyAdminsSend = _group?['only_admins_can_send'] == true;

    String myRole = 'member';
    for (final m in _members) {
      final map = m as Map;
      if (map['user_id'] == myId) {
        myRole = (map['role'] ?? 'member').toString();
        break;
      }
    }
    final canSend =
        !onlyAdminsSend || myRole == 'admin' || myRole == 'co_admin';

    final visibleMsgs = _messages
        .where((m) => !_hiddenMsgIds.contains((m as Map)['id'].toString()))
        .toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: (isDark ? Colors.black : Colors.white).withValues(
          alpha: 0.65,
        ),
        elevation: 0,
        titleSpacing: 0,
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  GroupInfoScreen(groupId: widget.groupId, groupName: name),
            ),
          ),
          child: Row(
            children: [
              FluxAvatar(avatarUrl: avatarUrl, name: name, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${_members.length} members · tap for info',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loadingMessages
                ? const Center(child: CircularProgressIndicator())
                : visibleMsgs.isEmpty
                ? Center(
                    child: Text(
                      'Start chatting in $name',
                      style: TextStyle(
                        color: isDark ? Colors.white54 : Colors.black45,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    reverse: true,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    itemCount: visibleMsgs.length,
                    itemBuilder: (_, i) {
                      final msg = visibleMsgs[i] as Map;
                      final currentDt =
                          DateTime.tryParse(
                            (msg['created_at'] ?? '').toString(),
                          ) ??
                          DateTime.now();

                      bool showDateChip = i == visibleMsgs.length - 1;
                      bool showTail = true;
                      if (!showDateChip) {
                        final olderMsg = visibleMsgs[i + 1] as Map;
                        final olderDt =
                            DateTime.tryParse(
                              (olderMsg['created_at'] ?? '').toString(),
                            ) ??
                            currentDt;
                        showDateChip = !ChatDateChip.isSameDay(
                          currentDt,
                          olderDt,
                        );
                        if (!showDateChip &&
                            olderMsg['sender_id'] == msg['sender_id']) {
                          showTail = false;
                        }
                      }

                      final senderId = msg['sender_id'].toString();
                      final isMe = senderId == myId;
                      final isDeleted = msg['is_deleted'] == true;
                      final content = (msg['content'] ?? '').toString();
                      final replyText = msg['reply_to_text']?.toString();
                      final img = msg['image_url']?.toString();
                      final hasImg =
                          img != null && img.isNotEmpty && !isDeleted;
                      final reaction = msg['reaction']?.toString();
                      final timeText = _formatTime(msg['created_at']);

                      final isBigEmoji =
                          !isDeleted &&
                          !hasImg &&
                          replyText == null &&
                          AnimatedEmojiMessage.isEmojiOnly(content);

                      return Column(
                        children: [
                          if (showDateChip) ChatDateChip(date: currentDt),
                          SwipeToReply(
                            key: ValueKey('gswipe_${msg['id']}'),
                            enabled: !isDeleted,
                            onReply: () => _startReply(content),
                            child: Row(
                              mainAxisAlignment: isMe
                                  ? MainAxisAlignment.end
                                  : MainAxisAlignment.start,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!isMe)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 6,
                                      right: 4,
                                    ),
                                    child: showTail
                                        ? FutureBuilder(
                                            future: _getUserProfile(senderId),
                                            builder: (_, s) {
                                              final data = s.data as Map?;
                                              final uname =
                                                  data?['username']
                                                      ?.toString() ??
                                                  '?';
                                              final uAvatar =
                                                  data?['avatar_url']
                                                      ?.toString();
                                              return GestureDetector(
                                                onTap: () => _openUserInfo(
                                                  senderId,
                                                  uname,
                                                ),
                                                child: FluxAvatar(
                                                  avatarUrl: uAvatar,
                                                  name: uname,
                                                  radius: 14,
                                                ),
                                              );
                                            },
                                          )
                                        : const SizedBox(width: 28),
                                  ),
                                Flexible(
                                  child: GestureDetector(
                                    onLongPress: () => _showMsgMenu(msg, isMe),
                                    onSecondaryTap: () =>
                                        _showMsgMenu(msg, isMe),
                                    onDoubleTap: () async {
                                      if (isDeleted) return;
                                      final quick =
                                          AppPrefs.doubleTapEmoji.value;
                                      await _supabase
                                          .from('group_messages')
                                          .update({
                                            'reaction': reaction == quick
                                                ? null
                                                : quick,
                                          })
                                          .eq('id', msg['id']);
                                    },
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        if (isBigEmoji)
                                          Padding(
                                            padding: EdgeInsets.only(
                                              top: 4,
                                              bottom: reaction != null ? 18 : 6,
                                              left: 4,
                                              right: 4,
                                            ),
                                            child: Column(
                                              crossAxisAlignment: isMe
                                                  ? CrossAxisAlignment.end
                                                  : CrossAxisAlignment.start,
                                              children: [
                                                if (!isMe && showTail)
                                                  FutureBuilder(
                                                    future: _getUserProfile(
                                                      senderId,
                                                    ),
                                                    builder: (_, s) {
                                                      final data =
                                                          s.data as Map?;
                                                      final uname =
                                                          data?['username']
                                                              ?.toString() ??
                                                          '...';
                                                      return GestureDetector(
                                                        onTap: () =>
                                                            _openUserInfo(
                                                              senderId,
                                                              uname,
                                                            ),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                bottom: 2,
                                                                left: 4,
                                                              ),
                                                          child: Text(
                                                            uname,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color:
                                                                  _colorForUser(
                                                                    senderId,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                AnimatedEmojiMessage(
                                                  text: content,
                                                  timeText: timeText,
                                                  isMe: isMe,
                                                ),
                                              ],
                                            ),
                                          )
                                        else
                                          WhatsAppBubble(
                                            isMe: isMe,
                                            showTail: showTail,
                                            color: isMe
                                                ? FluxTheme.accent
                                                : (isDark
                                                      ? const Color(0xFF22242E)
                                                      : const Color(
                                                          0xFFE9EBF0,
                                                        )),
                                            margin: EdgeInsets.only(
                                              top: showTail ? 5 : 2,
                                              bottom: reaction != null ? 16 : 2,
                                              left: isMe
                                                  ? 0
                                                  : (showTail ? 0 : 6),
                                              right: isMe
                                                  ? (showTail ? 0 : 6)
                                                  : 0,
                                            ),
                                            padding: hasImg
                                                ? const EdgeInsets.all(5)
                                                : const EdgeInsets.fromLTRB(
                                                    10,
                                                    5,
                                                    10,
                                                    5,
                                                  ),
                                            constraints: BoxConstraints(
                                              maxWidth:
                                                  MediaQuery.of(context)
                                                      .size
                                                      .width *
                                                  0.74,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (!isMe && showTail)
                                                  FutureBuilder(
                                                    future: _getUserProfile(
                                                      senderId,
                                                    ),
                                                    builder: (_, s) {
                                                      final data =
                                                          s.data as Map?;
                                                      final uname =
                                                          data?['username']
                                                              ?.toString() ??
                                                          '...';
                                                      return GestureDetector(
                                                        onTap: () =>
                                                            _openUserInfo(
                                                              senderId,
                                                              uname,
                                                            ),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                bottom: 2,
                                                              ),
                                                          child: Text(
                                                            uname,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color:
                                                                  _colorForUser(
                                                                    senderId,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                if (replyText != null &&
                                                    !isDeleted)
                                                  Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                          bottom: 5,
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
                                                if (hasImg)
                                                  GestureDetector(
                                                    onTap: () => Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (_) =>
                                                            FullScreenImageViewer(
                                                              imageUrl: img,
                                                              title: name,
                                                            ),
                                                      ),
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            10,
                                                          ),
                                                      child: Image.network(
                                                        img,
                                                        width: 220,
                                                        height: 220,
                                                        fit: BoxFit.cover,
                                                        gaplessPlayback: true,
                                                      ),
                                                    ),
                                                  ),
                                                if (!hasImg ||
                                                    content != '📷 Photo')
                                                  Padding(
                                                    padding: hasImg
                                                        ? const EdgeInsets.fromLTRB(
                                                            4,
                                                            5,
                                                            4,
                                                            0,
                                                          )
                                                        : EdgeInsets.zero,
                                                    child: Text(
                                                      content,
                                                      style: TextStyle(
                                                        fontStyle: isDeleted
                                                            ? FontStyle.italic
                                                            : FontStyle.normal,
                                                        color: isMe
                                                            ? Colors.white
                                                            : (isDark
                                                                  ? Colors.white
                                                                  : Colors
                                                                        .black87),
                                                        fontSize: AppPrefs
                                                            .chatFontSize,
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(height: 2),
                                                Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  widthFactor: 1.0,
                                                  child: Text(
                                                    timeText,
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: isMe
                                                          ? Colors.white70
                                                          : Colors.grey,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        if (reaction != null && !isDeleted)
                                          Positioned(
                                            bottom: 2,
                                            right: isMe ? 12 : null,
                                            left: isMe ? null : 12,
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
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (!canSend)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: (isDark ? Colors.black : Colors.white).withValues(
                alpha: 0.7,
              ),
              child: SafeArea(
                top: false,
                child: Text(
                  'Only Admins can send messages to this group.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ),
            )
          else ...[
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: _replyToText != null
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      color: (isDark ? Colors.white : Colors.black).withValues(
                        alpha: isDark ? 0.08 : 0.05,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.reply_rounded,
                            size: 18,
                            color: FluxTheme.accentGlow,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _replyToText!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () =>
                                setState(() => _replyToText = null),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  color: (isDark ? Colors.black : Colors.white).withValues(
                    alpha: 0.5,
                  ),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _uploading ? null : _sendPhoto,
                          icon: _uploading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.photo_outlined),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _msgCtrl,
                            focusNode: _focusNode,
                            textInputAction: AppPrefs.enterIsSend.value
                                ? TextInputAction.send
                                : TextInputAction.newline,
                            onSubmitted: AppPrefs.enterIsSend.value
                                ? (_) => _sendMessage()
                                : null,
                            decoration: InputDecoration(
                              hintText: 'Message $name...',
                              filled: true,
                              fillColor: (isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.08),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: FluxTheme.accent,
                          child: IconButton(
                            icon: const Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            onPressed: _sendMessage,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
