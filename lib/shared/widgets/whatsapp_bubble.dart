import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WhatsAppBubble extends StatelessWidget {
  final Widget child;
  final Color color;
  final bool isMe;
  final bool showTail;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final BoxConstraints? constraints;

  const WhatsAppBubble({
    super.key,
    required this.child,
    required this.color,
    required this.isMe,
    this.showTail = true,
    this.padding = const EdgeInsets.fromLTRB(10, 6, 10, 5),
    this.margin = EdgeInsets.zero,
    this.constraints,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      constraints: constraints,
      child: CustomPaint(
        painter: _WhatsAppBubblePainter(
          color: color,
          isMe: isMe,
          showTail: showTail,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: isMe ? 0 : (showTail ? 6 : 0),
            right: isMe ? (showTail ? 6 : 0) : 0,
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _WhatsAppBubblePainter extends CustomPainter {
  final Color color;
  final bool isMe;
  final bool showTail;

  _WhatsAppBubblePainter({
    required this.color,
    required this.isMe,
    required this.showTail,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    const double r = 11.0;
    const double tailW = 6.0;
    const double tailH = 9.0;

    final path = Path();

    if (isMe) {
      final double rightEdge = showTail ? size.width - tailW : size.width;

      path.moveTo(r, 0);
      if (showTail) {
        path.lineTo(size.width - 1.0, 0);
        path.quadraticBezierTo(size.width + 0.8, 0, size.width - 1.2, 2.5);
        path.lineTo(rightEdge, tailH);
      } else {
        path.lineTo(rightEdge - r, 0);
        path.quadraticBezierTo(rightEdge, 0, rightEdge, r);
      }
      path.lineTo(rightEdge, size.height - r);
      path.quadraticBezierTo(
        rightEdge,
        size.height,
        rightEdge - r,
        size.height,
      );
      path.lineTo(r, size.height);
      path.quadraticBezierTo(0, size.height, 0, size.height - r);
      path.lineTo(0, r);
      path.quadraticBezierTo(0, 0, r, 0);
    } else {
      final double leftEdge = showTail ? tailW : 0;

      if (showTail) {
        path.moveTo(1.0, 0);
        path.lineTo(size.width - r, 0);
      } else {
        path.moveTo(leftEdge + r, 0);
        path.lineTo(size.width - r, 0);
      }
      path.quadraticBezierTo(size.width, 0, size.width, r);
      path.lineTo(size.width, size.height - r);
      path.quadraticBezierTo(
        size.width,
        size.height,
        size.width - r,
        size.height,
      );
      path.lineTo(leftEdge + r, size.height);
      path.quadraticBezierTo(leftEdge, size.height, leftEdge, size.height - r);
      if (showTail) {
        path.lineTo(leftEdge, tailH);
        path.lineTo(1.2, 2.5);
        path.quadraticBezierTo(-0.8, 0, 1.0, 0);
      } else {
        path.lineTo(leftEdge, r);
        path.quadraticBezierTo(leftEdge, 0, leftEdge + r, 0);
      }
    }

    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WhatsAppBubblePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.isMe != isMe ||
        oldDelegate.showTail != showTail;
  }
}

class SwipeToReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  double _dragExtent = 0.0;
  bool _triggered = false;
  late final AnimationController _resetCtrl;
  Animation<double>? _resetAnim;

  static const double _triggerThreshold = 54.0;
  static const double _maxDrag = 72.0;

  @override
  void initState() {
    super.initState();
    _resetCtrl =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          if (_resetAnim != null) {
            setState(() => _dragExtent = _resetAnim!.value);
          }
        });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    if (_resetCtrl.isAnimating) _resetCtrl.stop();

    final delta = details.delta.dx;
    if (delta > 0 || _dragExtent > 0) {
      final resistance = _dragExtent > _triggerThreshold ? 0.35 : 0.78;
      final next = (_dragExtent + delta * resistance).clamp(0.0, _maxDrag);
      if (next >= _triggerThreshold && !_triggered) {
        _triggered = true;
        HapticFeedback.lightImpact();
      }
      setState(() => _dragExtent = next);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    if (_triggered) {
      widget.onReply();
    }
    _triggered = false;
    _resetAnim = Tween<double>(
      begin: _dragExtent,
      end: 0.0,
    ).animate(CurvedAnimation(parent: _resetCtrl, curve: Curves.easeOutCubic));
    _resetCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _resetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dragExtent / _triggerThreshold).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: () => _onDragEnd(DragEndDetails()),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dragExtent > 4)
            Positioned(
              left: 10,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.65 + (0.35 * progress),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.reply_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dragExtent, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
