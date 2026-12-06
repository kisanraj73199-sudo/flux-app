import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/call_security.dart';
import '../../core/theme/flux_theme.dart';
import '../../core/config/app_prefs.dart';

class CallScreen extends StatefulWidget {
  final String callId;
  final String otherUserId;
  final String otherUsername;
  final String? otherAvatarUrl;
  final bool isVideo;
  final bool isIncoming;
  final int initialSeconds;

  const CallScreen({
    super.key,
    required this.callId,
    required this.otherUserId,
    required this.otherUsername,
    this.otherAvatarUrl,
    required this.isVideo,
    required this.isIncoming,
    this.initialSeconds = 0,
  });

  static OverlayEntry? _pipEntry;

  static void dismissPip() {
    _pipEntry?.remove();
    _pipEntry = null;
  }

  // Call end/miss hone par 1-on-1 chat mein automatic call log message bhejta hai
  static Future<void> logCallToChat({
    required String otherUserId,
    required bool isVideo,
    required String finalStatus,
    required int durationSeconds,
  }) async {
    try {
      final supabase = Supabase.instance.client;
      final myId = supabase.auth.currentUser?.id;
      if (myId == null) return;

      final chat = await supabase
          .from('chats')
          .select('id')
          .or(
            'and(user1_id.eq.$myId,user2_id.eq.$otherUserId),and(user1_id.eq.$otherUserId,user2_id.eq.$myId)',
          )
          .maybeSingle();

      if (chat == null) return;
      final chatId = chat['id'].toString();

      final icon = isVideo ? '📹' : '📞';
      final label = isVideo ? 'Video call' : 'Voice call';
      String text;
      if (finalStatus == 'missed' ||
          finalStatus == 'declined' ||
          durationSeconds <= 0) {
        text = '$icon Missed $label';
      } else {
        final m = (durationSeconds ~/ 60).toString().padLeft(2, '0');
        final s = (durationSeconds % 60).toString().padLeft(2, '0');
        text = '$icon $label · $m:$s';
      }

      await supabase.from('messages').insert({
        'chat_id': chatId,
        'sender_id': myId,
        'content': text,
        'is_delivered': true,
      });

      await supabase
          .from('chats')
          .update({
            'last_message': text,
            'last_message_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', chatId);
    } catch (_) {}
  }

  static Future<void> startCall({
    required BuildContext context,
    required String otherUserId,
    required String otherUsername,
    String? otherAvatarUrl,
    required bool isVideo,
  }) async {
    dismissPip();
    final supabase = Supabase.instance.client;
    final myId = supabase.auth.currentUser?.id;
    if (myId == null) return;

    final inserted = await supabase
        .from('calls')
        .insert({
          'caller_id': myId,
          'receiver_id': otherUserId,
          'call_type': isVideo ? 'video' : 'audio',
          'status': 'ringing',
        })
        .select('id')
        .single();

    if (!context.mounted) return;
    Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => CallScreen(
          callId: inserted['id'].toString(),
          otherUserId: otherUserId,
          otherUsername: otherUsername,
          otherAvatarUrl: otherAvatarUrl,
          isVideo: isVideo,
          isIncoming: false,
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _supabase = Supabase.instance.client;
  late final Stream _callStream;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;

  String _status = 'ringing';
  int _seconds = 0;
  bool _isVideo = false;
  bool _isMuted = false;
  bool _isSpeaker = false;
  bool _isCameraOn = true;
  bool _isFrontCamera = true;
  bool _hasPopped = false;
  bool _minimizing = false;
  bool _loggedToChat = false;
  final List<String> _addedMembers = [];

  @override
  void initState() {
    super.initState();
    CallScreen.dismissPip();
    if (AppPrefs.callScreenProtection.value) {
      CallSecurity.setSecure(true);
    }
    _isVideo = widget.isVideo;
    _isCameraOn = widget.isVideo;
    _seconds = widget.initialSeconds;
    if (_seconds > 0) {
      _status = 'accepted';
      _startTimer();
    } else if (!widget.isIncoming) {
      // 30 second baad auto-cut (Missed Call)
      _ringTimeoutTimer = Timer(const Duration(seconds: 30), () async {
        if (_status == 'ringing' && mounted) {
          await _supabase
              .from('calls')
              .update({
                'status': 'missed',
                'ended_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', widget.callId);
          await _logOnce('missed');
          _closeScreen();
        }
      });
    }

    _callStream = _supabase
        .from('calls')
        .stream(primaryKey: ['id'])
        .eq('id', widget.callId);
  }

  Future<void> _logOnce(String finalStatus) async {
    if (_loggedToChat) return;
    _loggedToChat = true;
    await CallScreen.logCallToChat(
      otherUserId: widget.otherUserId,
      isVideo: _isVideo,
      finalStatus: finalStatus,
      durationSeconds: _seconds,
    );
  }

  void _startTimer() {
    _ringTimeoutTimer?.cancel();
    if (_durationTimer != null) return;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  String _formatDuration(int totalSec) {
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _acceptCall() async {
    _ringTimeoutTimer?.cancel();
    await _supabase
        .from('calls')
        .update({'status': 'accepted'})
        .eq('id', widget.callId);
  }

  Future<void> _toggleAudioVideo() async {
    final nextVideo = !_isVideo;
    setState(() {
      _isVideo = nextVideo;
      _isCameraOn = nextVideo;
    });
    await _supabase
        .from('calls')
        .update({'call_type': nextVideo ? 'video' : 'audio'})
        .eq('id', widget.callId);
  }

  Future<void> _showAddMemberSheet() async {
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null) return;

    final profiles = await _supabase
        .from('profiles')
        .select('id, username, avatar_url')
        .neq('id', myId)
        .neq('id', widget.otherUserId)
        .order('username');

    final users = List.from(profiles);
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A24),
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
                'Add Member to Call',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (users.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No other users available',
                  style: TextStyle(color: Colors.white60),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: users.length,
                  itemBuilder: (_, i) {
                    final u = users[i] as Map;
                    final uid = u['id'].toString();
                    final uname = (u['username'] ?? 'User').toString();
                    final alreadyAdded = _addedMembers.contains(uname);

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: FluxTheme.accent,
                        child: Text(
                          uname.isNotEmpty ? uname[0].toUpperCase() : '?',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(
                        uname,
                        style: const TextStyle(color: Colors.white),
                      ),
                      trailing: alreadyAdded
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.greenAccent,
                            )
                          : const Icon(
                              Icons.person_add_alt_1_rounded,
                              color: FluxTheme.accentGlow,
                            ),
                      onTap: alreadyAdded
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              await _supabase.from('calls').insert({
                                'caller_id': myId,
                                'receiver_id': uid,
                                'call_type': _isVideo ? 'video' : 'audio',
                                'status': 'ringing',
                              });
                              if (mounted) {
                                setState(() => _addedMembers.add(uname));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Invited @$uname to call'),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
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

  void _minimizeToPip() {
    if (_minimizing) return;
    _minimizing = true;

    final overlay = Overlay.of(context, rootOverlay: true);
    final nav = Navigator.of(context);
    final callId = widget.callId;
    final otherId = widget.otherUserId;
    final otherName = widget.otherUsername;
    final otherAvatar = widget.otherAvatarUrl;
    final isVideoNow = _isVideo;
    final secNow = _seconds;

    CallScreen._pipEntry = OverlayEntry(
      builder: (_) => _FloatingCallPip(
        callId: callId,
        otherUserId: otherId,
        otherUsername: otherName,
        otherAvatarUrl: otherAvatar,
        isVideo: isVideoNow,
        initialSeconds: secNow,
        onExpand: (currentSec, currentVideo) {
          CallScreen.dismissPip();
          nav.push(
            PageRouteBuilder(
              transitionDuration: const Duration(milliseconds: 240),
              pageBuilder: (_, _, _) => CallScreen(
                callId: callId,
                otherUserId: otherId,
                otherUsername: otherName,
                otherAvatarUrl: otherAvatar,
                isVideo: currentVideo,
                isIncoming: false,
                initialSeconds: currentSec,
              ),
              transitionsBuilder: (_, anim, _, child) =>
                  FadeTransition(opacity: anim, child: child),
            ),
          );
        },
      ),
    );

    overlay.insert(CallScreen._pipEntry!);
    _hasPopped = true;
    nav.pop();
  }

  Future<void> _endOrDeclineCall() async {
    _ringTimeoutTimer?.cancel();
    final nextStatus = (widget.isIncoming && _status == 'ringing')
        ? 'declined'
        : (_status == 'ringing' ? 'missed' : 'ended');
    await _supabase
        .from('calls')
        .update({
          'status': nextStatus,
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', widget.callId);
    await _logOnce(nextStatus);
    _closeScreen();
  }

  void _closeScreen() {
    if (_hasPopped || !mounted) return;
    _hasPopped = true;
    CallSecurity.setSecure(false);
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _ringTimeoutTimer?.cancel();
    if (!_minimizing) {
      CallSecurity.setSecure(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasAvatar =
        widget.otherAvatarUrl != null && widget.otherAvatarUrl!.isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFF0C0C12),
      body: StreamBuilder(
        stream: _callStream,
        builder: (context, snapshot) {
          final rows = (snapshot.data as List?) ?? [];
          if (rows.isNotEmpty) {
            final row = rows.first as Map;
            final liveStatus = (row['status'] ?? 'ringing').toString();
            final liveType = (row['call_type'] ?? 'audio').toString();
            _status = liveStatus;
            _isVideo = liveType == 'video';

            if (liveStatus == 'accepted') {
              _startTimer();
            } else if (liveStatus == 'ended' ||
                liveStatus == 'declined' ||
                liveStatus == 'missed') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _closeScreen();
              });
            }
          }

          String subtitle;
          if (_status == 'accepted') {
            subtitle = _formatDuration(_seconds);
          } else if (widget.isIncoming) {
            subtitle = _isVideo
                ? 'Incoming Video Call...'
                : 'Incoming Audio Call...';
          } else {
            subtitle = 'Ringing...';
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.35),
                    radius: 1.15,
                    colors: [
                      (_isVideo ? Colors.deepPurpleAccent : FluxTheme.accent)
                          .withValues(alpha: 0.42),
                      const Color(0xFF0C0C12),
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Minimize',
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                            onPressed: _minimizeToPip,
                          ),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.verified_user_outlined,
                                  size: 13,
                                  color: Colors.greenAccent,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _isVideo
                                      ? 'HD Video · Protected'
                                      : 'Encrypted · Protected',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_isVideo)
                            IconButton(
                              tooltip: 'Flip Camera',
                              icon: const Icon(
                                Icons.flip_camera_ios_rounded,
                                color: Colors.white,
                              ),
                              onPressed: () {
                                setState(
                                  () => _isFrontCamera = !_isFrontCamera,
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      _isFrontCamera
                                          ? 'Switched to Front Camera (HD)'
                                          : 'Switched to Back Camera (HD)',
                                    ),
                                    duration: const Duration(milliseconds: 900),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                            ),
                          IconButton(
                            tooltip: 'Add Member',
                            icon: const Icon(
                              Icons.person_add_alt_1_rounded,
                              color: Colors.white,
                            ),
                            onPressed: _showAddMemberSheet,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    CircleAvatar(
                      radius: 56,
                      backgroundColor: FluxTheme.accent,
                      backgroundImage: hasAvatar
                          ? NetworkImage(widget.otherAvatarUrl!)
                          : null,
                      child: !hasAvatar
                          ? Text(
                              widget.otherUsername.isNotEmpty
                                  ? widget.otherUsername[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                fontSize: 42,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      widget.otherUsername,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: _status == 'accepted'
                            ? Colors.greenAccent.shade400
                            : Colors.white70,
                        fontSize: 15,
                      ),
                    ),
                    if (_addedMembers.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '+ ${_addedMembers.join(', ')} invited',
                          style: const TextStyle(
                            color: Colors.cyanAccent,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    const Spacer(flex: 2),
                    if (_isVideo)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          margin: const EdgeInsets.only(right: 20, bottom: 16),
                          width: 96,
                          height: 132,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _isCameraOn
                                    ? (_isFrontCamera
                                          ? Icons.face_rounded
                                          : Icons.camera_rear_rounded)
                                    : Icons.videocam_off_rounded,
                                color: Colors.white70,
                                size: 30,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _isCameraOn
                                    ? (_isFrontCamera ? 'Front HD' : 'Back HD')
                                    : 'Cam Off',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(32),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(32),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: (widget.isIncoming && _status == 'ringing')
                                ? Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      _circleBtn(
                                        icon: Icons.call_end_rounded,
                                        color: Colors.redAccent,
                                        label: 'Decline',
                                        onTap: _endOrDeclineCall,
                                      ),
                                      _circleBtn(
                                        icon: _isVideo
                                            ? Icons.videocam_rounded
                                            : Icons.call_rounded,
                                        color: Colors.greenAccent.shade700,
                                        label: 'Accept',
                                        onTap: _acceptCall,
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      _circleBtn(
                                        icon: _isVideo
                                            ? Icons.videocam_rounded
                                            : Icons.videocam_off_rounded,
                                        color: _isVideo
                                            ? Colors.white
                                            : Colors.white24,
                                        iconColor: _isVideo
                                            ? Colors.black
                                            : Colors.white,
                                        label: _isVideo ? 'Video' : 'Switch',
                                        onTap: _toggleAudioVideo,
                                      ),
                                      _circleBtn(
                                        icon: _isMuted
                                            ? Icons.mic_off_rounded
                                            : Icons.mic_rounded,
                                        color: _isMuted
                                            ? Colors.white
                                            : Colors.white24,
                                        iconColor: _isMuted
                                            ? Colors.black
                                            : Colors.white,
                                        label: _isMuted ? 'Unmute' : 'Mute',
                                        onTap: () => setState(
                                          () => _isMuted = !_isMuted,
                                        ),
                                      ),
                                      _circleBtn(
                                        icon: _isSpeaker
                                            ? Icons.volume_up_rounded
                                            : Icons.volume_down_rounded,
                                        color: _isSpeaker
                                            ? Colors.white
                                            : Colors.white24,
                                        iconColor: _isSpeaker
                                            ? Colors.black
                                            : Colors.white,
                                        label: 'Speaker',
                                        onTap: () => setState(
                                          () => _isSpeaker = !_isSpeaker,
                                        ),
                                      ),
                                      _circleBtn(
                                        icon: Icons.call_end_rounded,
                                        color: Colors.redAccent,
                                        label: 'End',
                                        onTap: _endOrDeclineCall,
                                      ),
                                    ],
                                  ),
                          ),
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
    );
  }

  Widget _circleBtn({
    required IconData icon,
    required Color color,
    Color iconColor = Colors.white,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _FloatingCallPip extends StatefulWidget {
  final String callId;
  final String otherUserId;
  final String otherUsername;
  final String? otherAvatarUrl;
  final bool isVideo;
  final int initialSeconds;
  final void Function(int seconds, bool isVideo) onExpand;

  const _FloatingCallPip({
    required this.callId,
    required this.otherUserId,
    required this.otherUsername,
    required this.otherAvatarUrl,
    required this.isVideo,
    required this.initialSeconds,
    required this.onExpand,
  });

  @override
  State<_FloatingCallPip> createState() => _FloatingCallPipState();
}

class _FloatingCallPipState extends State<_FloatingCallPip> {
  final _supabase = Supabase.instance.client;
  Offset _offset = const Offset(16, 90);
  late int _seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _seconds = widget.initialSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _fmt(int s) {
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  Future<void> _endFromPip() async {
    await _supabase
        .from('calls')
        .update({
          'status': 'ended',
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', widget.callId);
    await CallScreen.logCallToChat(
      otherUserId: widget.otherUserId,
      isVideo: widget.isVideo,
      finalStatus: 'ended',
      durationSeconds: _seconds,
    );
    CallSecurity.setSecure(false);
    CallScreen.dismissPip();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: _offset.dx,
      top: _offset.dy,
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => _offset += d.delta),
        onTap: () => widget.onExpand(_seconds, widget.isVideo),
        child: Material(
          color: Colors.transparent,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                width: 158,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF181822).withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: FluxTheme.accentGlow.withValues(alpha: 0.55),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: FluxTheme.accent,
                      child: Icon(
                        widget.isVideo
                            ? Icons.videocam_rounded
                            : Icons.call_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.otherUsername,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            _fmt(_seconds),
                            style: const TextStyle(
                              color: Colors.greenAccent,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: _endFromPip,
                      child: const CircleAvatar(
                        radius: 14,
                        backgroundColor: Colors.redAccent,
                        child: Icon(
                          Icons.call_end_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
