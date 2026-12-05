import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/flux_theme.dart';

class UpdateService {
  // GitHub Actions main push par automatically exact version inject karega
  static const String currentVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.0',
  );

  static const String _versionJsonUrl =
      'https://github.com/kisanraj73199-sudo/flux-app/releases/download/latest/version.json';

  static const _channel = MethodChannel('flux/security');

  static bool _isNewer(String latest, String current) {
    final lParts = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final l = i < lParts.length ? lParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static Future<void> checkForUpdate(
    BuildContext context, {
    bool showUpToDateSnack = false,
  }) async {
    if (kIsWeb) {
      if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Web version is always up to date'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(_versionJsonUrl));
      final res = await req.close();
      if (res.statusCode != 200) return;

      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map;
      final latestVersion = (data['version'] ?? '').toString();
      final apkUrl = (data['url'] ?? '').toString();

      if (latestVersion.isEmpty || apkUrl.isEmpty) return;

      if (_isNewer(latestVersion, currentVersion)) {
        if (!context.mounted) return;
        _showUpdateDialog(context, latestVersion, apkUrl);
      } else if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Flux v$currentVersion is up to date'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not check for updates right now'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  static void _showUpdateDialog(
    BuildContext context,
    String latestVersion,
    String apkUrl,
  ) {
    double progress = 0;
    bool downloading = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text('Update Available (v$latestVersion)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  downloading
                      ? 'Downloading update... ${(progress * 100).toStringAsFixed(0)}%'
                      : 'Flux ka naya version available hai. Direct yahin se update kar lein.',
                ),
                if (downloading) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    color: FluxTheme.accentGlow,
                  ),
                ],
              ],
            ),
            actions: [
              if (!downloading)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Later'),
                ),
              if (!downloading)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: FluxTheme.accent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    setDialogState(() => downloading = true);
                    try {
                      final client = HttpClient();
                      final req = await client.getUrl(Uri.parse(apkUrl));
                      final res = await req.close();
                      final total = res.contentLength;
                      int received = 0;

                      final file = File(
                        '${Directory.systemTemp.path}/flux_update.apk',
                      );
                      final sink = file.openWrite();

                      await for (final chunk in res) {
                        sink.add(chunk);
                        received += chunk.length;
                        if (total > 0) {
                          setDialogState(() => progress = received / total);
                        }
                      }
                      await sink.close();

                      // Native Android APK installer trigger karega
                      await _channel.invokeMethod('installApk', {
                        'path': file.path,
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (_) {
                      setDialogState(() => downloading = false);
                    }
                  },
                  child: const Text('Update Now'),
                ),
            ],
          );
        },
      ),
    );
  }
}
