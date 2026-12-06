import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_prefs.dart';
import '../../core/services/call_security.dart';
import '../../core/theme/flux_theme.dart';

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
  static const MethodChannel _feedbackChannel = MethodChannel('flux/feedback');
  final _supabase = Supabase.instance.client;

  late final Stream _callStream;
  StreamSubscription? _otherProfileSub;
  RealtimeChannel? _signalChannel;

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  bool _renderersReady = false;
  bool _hasRemoteVideo = false;
  bool _swapLocalMain = false;
  bool _webrtcStarted = false;

  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;

  String _status = 'ringing';
  bool _otherIsOnline = false;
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
    _isSpeaker = widget.isVideo;
    _seconds = widget.initialSeconds;

    _initRenderers();
    _watchOtherOnlineStatus();

    if (_seconds > 0) {
      _status = 'accepted';
      _startTimer();
      _startWebRTC();
    } else if (widget.isIncoming) {
      _playRingtone();
    } else {
      _ringTimeoutTimer = Timer(const Duration(seconds: 30), () async {
        if (_status == 'ringing' && mounted) {
          await _stopRinging();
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

  void _watchOtherOnlineStatus() {
    _otherProfileSub = _supabase
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', widget.otherUserId)
        .listen((rows) {
          if (rows.isEmpty || !mounted) return;
          final online = rows.first['is_online'] == true;
          final wasOnline = _otherIsOnline;
          setState(() => _otherIsOnline = online);
          if (!widget.isIncoming && _status == 'ringing') {
            if (online && !wasOnline) {
              _playRingback();
            } else if (!online) {
              _stopRinging();
            }
          }
        }, onError: (_) {});
  }

  Future<void> _playRingtone() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _feedbackChannel.invokeMethod('startRingtone');
      } catch (_) {}
    }
  }

  Future<void> _playRingback() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _feedbackChannel.invokeMethod('startRingback');
      } catch (_) {}
    }
  }

  Future<void> _stopRinging() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _feedbackChannel.invokeMethod('stopRingtone');
      } catch (_) {}
    }
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    if (mounted) {
      setState(() => _renderersReady = true);
    }
    if (_isVideo) {
      await _initLocalMedia(video: true);
    }
  }

  Future<void> _initLocalMedia({required bool video}) async {
    if (_localStream != null) return;
    try {
      final constraints = <String, dynamic>{
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': video
            ? {
                'facingMode': _isFrontCamera ? 'user' : 'environment',
                'width': {'ideal': 1280},
                'height': {'ideal': 720},
                'frameRate': {'ideal': 30},
              }
            : false,
      };
      final stream = await navigator.mediaDevices.getUserMedia(constraints);
      _localStream = stream;
      _localRenderer.srcObject = stream;
      if (!kIsWeb && Platform.isAndroid) {
        await Helper.setSpeakerphoneOn(_isSpeaker);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _startWebRTC() async {
    if (_webrtcStarted) return;
    _webrtcStarted = true;
    await _stopRinging();

    await _initLocalMedia(video: _isVideo);

    final config = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ],
    };

    _peerConnection = await createPeerConnection(config);

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteRenderer.srcObject = event.streams.first;
        if (mounted) {
          setState(() {
            _hasRemoteVideo = event.streams.first.getVideoTracks().isNotEmpty;
          });
        }
      }
    };

    final myId = _supabase.auth.currentUser?.id ?? '';
    _signalChannel = _supabase.channel('webrtc_${widget.callId}');

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate != null) {
        _signalChannel?.sendBroadcastMessage(
          event: 'ice',
          payload: {
            'sender': myId,
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        );
      }
    };

    _signalChannel!
        .onBroadcast(
          event: 'offer',
          callback: (payload) async {
            if (payload['sender'] == myId || _peerConnection == null) return;
            await _peerConnection!.setRemoteDescription(
              RTCSessionDescription(payload['sdp'], payload['type']),
            );
            final answer = await _peerConnection!.createAnswer();
            await _peerConnection!.setLocalDescription(answer);
            _signalChannel?.sendBroadcastMessage(
              event: 'answer',
              payload: {'sender': myId, 'sdp': answer.sdp, 'type': answer.type},
            );
          },
        )
        .onBroadcast(
          event: 'answer',
          callback: (payload) async {
            if (payload['sender'] == myId || _peerConnection == null) return;
            await _peerConnection!.setRemoteDescription(
              RTCSessionDescription(payload['sdp'], payload['type']),
            );
          },
        )
        .onBroadcast(
          event: 'ice',
          callback: (payload) async {
            if (payload['sender'] == myId || _peerConnection == null) return;
            try {
              await _peerConnection!.addCandidate(
                RTCIceCandidate(
                  payload['candidate'],
                  payload['sdpMid'],
                  payload['sdpMLineIndex'],
                ),
              );
            } catch (_) {}
          },
        )
        .subscribe((status, _) async {
          if (status == RealtimeSubscribeStatus.subscribed &&
              !widget.isIncoming &&
              _peerConnection != null) {
            final offer = await _peerConnection!.createOffer();
            await _peerConnection!.setLocalDescription(offer);
            _signalChannel?.sendBroadcastMessage(
              event: 'offer',
              payload: {'sender': myId, 'sdp': offer.sdp, 'type': offer.type},
            );
          }
        });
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
    await _stopRinging();
    await _supabase
        .from('calls')
        .update({'status': 'accepted'})
        .eq('id', widget.callId);
    _startWebRTC();
  }

  Future<void> _toggleAudioVideo() async {
    final nextVideo = !_isVideo;
    setState(() {
      _isVideo = nextVideo;
      _isCameraOn = nextVideo;
    });
    if (nextVideo && _localStream == null) {
      await _initLocalMedia(video: true);
    } else if (_localStream != null) {
      for (final t in _localStream!.getVideoTracks()) {
        t.enabled = nextVideo;
      }
    }
    await _supabase
        .from('calls')
        .update({'call_type': nextVideo ? 'video' : 'audio'})
        .eq('id', widget.callId);
  }

  Future<void> _flipCamera() async {
    setState(() => _isFrontCamera = !_isFrontCamera);
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    if (videoTracks.isNotEmpty) {
      try {
        await Helper.switchCamera(videoTracks.first);
      } catch (_) {}
    }
  }

  void _toggleMute() {
    final next = !_isMuted;
    setState(() => _isMuted = next);
    final audioTracks = _localStream?.getAudioTracks() ?? [];
    for (final t in audioTracks) {
      t.enabled = !next;
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_isSpeaker;
    setState(() => _isSpeaker = next);
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await Helper.setSpeakerphoneOn(next);
      } catch (_) {}
    }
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
    await _stopRinging();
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
    _stopRinging();
    CallSecurity.setSecure(false);
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _ringTimeoutTimer?.cancel();
    _otherProfileSub?.cancel();
    _stopRinging();
    if (_signalChannel != null) {
      _supabase.removeChannel(_signalChannel!);
    }
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _peerConnection?.close();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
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
              _startWebRTC();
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
            subtitle = _otherIsOnline ? 'Ringing...' : 'Calling...';
          }

          final bool showMainLocal =
              _isVideo &&
              _renderersReady &&
              _localStream != null &&
              (_swapLocalMain || !_hasRemoteVideo);
          final bool showMainRemote =
              _isVideo && _renderersReady && _hasRemoteVideo && !_swapLocalMain;

          return Stack(
            fit: StackFit.expand,
            children: [
              // Main Video or Ambient Gradient
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: showMainRemote
                    ? RTCVideoView(
                        _remoteRenderer,
                        key: const ValueKey('main_remote'),
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : showMainLocal
                    ? RTCVideoView(
                        _localRenderer,
                        key: const ValueKey('main_local'),
                        mirror: _isFrontCamera,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : Container(
                        key: const ValueKey('main_bg'),
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.35),
                            radius: 1.15,
                            colors: [
                              (_isVideo
                                      ? Colors.deepPurpleAccent
                                      : FluxTheme.accent)
                                  .withValues(alpha: 0.42),
                              const Color(0xFF0C0C12),
                            ],
                          ),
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
                              onPressed: _flipCamera,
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
                    if (!showMainRemote && !showMainLocal) ...[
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
                    ] else
                      const SizedBox(height: 12),
                    Text(
                      widget.otherUsername,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: _status == 'accepted'
                            ? Colors.greenAccent.shade400
                            : Colors.white70,
                        fontSize: 15,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 6),
                        ],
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
                    if (_isVideo && _renderersReady)
                      Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          onTap: () {
                            if (_hasRemoteVideo) {
                              setState(() => _swapLocalMain = !_swapLocalMain);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(
                              right: 18,
                              bottom: 16,
                            ),
                            width: 102,
                            height: 142,
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16.5),
                              child: (_swapLocalMain && _hasRemoteVideo)
                                  ? RTCVideoView(
                                      _remoteRenderer,
                                      objectFit: RTCVideoViewObjectFit
                                          .RTCVideoViewObjectFitCover,
                                    )
                                  : (_localStream != null && _isCameraOn)
                                  ? RTCVideoView(
                                      _localRenderer,
                                      mirror: _isFrontCamera,
                                      objectFit: RTCVideoViewObjectFit
                                          .RTCVideoViewObjectFitCover,
                                    )
                                  : const Center(
                                      child: Icon(
                                        Icons.videocam_off_rounded,
                                        color: Colors.white70,
                                        size: 28,
                                      ),
                                    ),
                            ),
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
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(32),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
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
                                        onTap: _toggleMute,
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
                                        onTap: _toggleSpeaker,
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
