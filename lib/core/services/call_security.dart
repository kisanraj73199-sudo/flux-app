import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class CallSecurity {
  static const _channel = MethodChannel('flux/security');

  static Future<void> setSecure(bool enable) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod(enable ? 'enableSecure' : 'disableSecure');
    } catch (_) {}
  }
}
