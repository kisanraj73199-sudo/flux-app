import 'package:flutter/material.dart';

class AnimatedEmojiMessage extends StatefulWidget {
  final String text;
  final String timeText;
  final bool isMe;

  const AnimatedEmojiMessage({
    super.key,
    required this.text,
    required this.timeText,
    required this.isMe,
  });

  static bool isEmojiOnly(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > 14) return false;
    if (RegExp(r'[a-zA-Z0-9.,!?;:@#\$%^&*()_+=\-\[\]{}|\\/<>~`]')
        .hasMatch(trimmed)) {
      return false;
    }
    final runes = trimmed.runes
        .where((r) => r != 0xFE0F && r != 0x200D)
        .toList();
    return runes.isNotEmpty && runes.length <= 3;
  }

  @override
  State<AnimatedEmojiMessage> createState() => _AnimatedEmojiMessageState();
}

class _AnimatedEmojiMessageState extends State<AnimatedEmojiMessage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.4, end: 1.18), weight: 55),
      TweenSequenceItem(tween: Tween(begin: 1.18, end: 0.94), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 0.94, end: 1.0), weight: 20),
    ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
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
    final emojiCount = widget.text
        .trim()
        .runes
        .where((r) => r != 0xFE0F && r != 0x200D)
        .length;
    final size = emojiCount == 1 ? 52.0 : (emojiCount == 2 ? 42.0 : 34.0);

    return GestureDetector(
      onTap: () => _ctrl.forward(from: 0.0),
      child: Column(
        crossAxisAlignment: widget.isMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          ScaleTransition(
            scale: _scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                widget.text.trim(),
                style: TextStyle(fontSize: size, height: 1.15),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              widget.timeText,
              style: TextStyle(
                fontSize: 10.5,
                color: isDark ? Colors.white54 : Colors.black45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
