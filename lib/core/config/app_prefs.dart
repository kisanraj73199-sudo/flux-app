import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppPrefs {
  static final ValueNotifier<String> doubleTapEmoji = ValueNotifier<String>(
    '❤️',
  );
  static const List<String> quickReactionOptions = [
    '❤️',
    '😂',
    '😮',
    '😢',
    '🙏',
    '👍',
    '🔥',
  ];

  // Live Working Settings
  static final ValueNotifier<bool> readReceipts = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> showOnlineStatus = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> callScreenProtection = ValueNotifier<bool>(
    true,
  );
  static final ValueNotifier<bool> enterIsSend = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> messageTones = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> vibrate = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> hdCalls = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> autoDownloadWifi = ValueNotifier<bool>(true);
  static final ValueNotifier<String> fontSize = ValueNotifier<String>('Medium');

  static double get chatFontSize {
    switch (fontSize.value) {
      case 'Small':
        return 13.5;
      case 'Large':
        return 17.5;
      default:
        return 15.0;
    }
  }

  static void triggerMessageFeedback() {
    if (messageTones.value) {
      SystemSound.play(SystemSoundType.click);
    }
    if (vibrate.value) {
      HapticFeedback.lightImpact();
    }
  }
}
