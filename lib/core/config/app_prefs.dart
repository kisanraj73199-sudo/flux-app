import 'package:flutter/foundation.dart';

class AppPrefs {
  static final ValueNotifier<String> doubleTapEmoji = ValueNotifier<String>(
    '❤️',
  );

  static const List<String> quickReactionOptions = [
    '❤️',
    '👍',
    '😂',
    '🔥',
    '😮',
    '😢',
    '🙏',
    '💯',
  ];
}
