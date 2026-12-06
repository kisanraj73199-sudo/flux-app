import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/flux_theme.dart';

class UpdateService {
  static const String currentVersion = '1.0.12';
  static const String _versionUrl =
      'https://github.com/kisanraj73199-sudo/flux-app/releases/latest/download/version.json';
  static const MethodChannel _channel = MethodChannel('flux/updater');

  static Future<void> checkForUpdate(
    BuildContext context, {
    bool showUpToDateSnack = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) {
      if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('You are on the latest version (v$currentVersion)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(_versionUrl));
      final res = await req.close();
      if (res.statusCode != 200) return;

      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final latestVersion = (data['version'] ?? '').toString().trim();
      final apkUrl = (data['apk_url'] ?? '').toString().trim();
      final rawNotes = data['changelog'] ?? data['notes'];
      final List<String> changelog = rawNotes is List
          ? rawNotes.map((e) => e.toString()).toList()
          : [
              'Faster & flicker-free tab switching',
              'Instant DP loading & Search DP fix',
              'Live working settings (Vibrate, Tones, Font Size)',
              'Improved in-app auto-updater',
            ];

      if (latestVersion.isEmpty || apkUrl.isEmpty) return;

      if (_isNewer(latestVersion, currentVersion)) {
        if (!context.mounted) return;
        _showUpdateDialog(
          context,
          latestVersion: latestVersion,
          apkUrl: apkUrl,
          changelog: changelog,
        );
      } else if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Flux is up to date (v$currentVersion)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (showUpToDateSnack && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Update check nahi ho paya. Internet check karein.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  static bool _isNewer(String latest, String current) {
    final l = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final c = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final lv = i < l.length ? l[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (lv > cv) return true;
      if (lv < cv) return false;
    }
    return false;
  }

  static void _showUpdateDialog(
    BuildContext context, {
    required String latestVersion,
    required String apkUrl,
    required List<String> changelog,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          'Update Available (v$latestVersion)',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Is update mein naye improvements:',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              const SizedBox(height: 10),
              ...changelog.map(
                (point) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          color: FluxTheme.accentGlow,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          point,
                          style: const TextStyle(fontSize: 13.5, height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Later'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: FluxTheme.accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _handleDownloadAndInstall(context, apkUrl);
            },
            child: const Text('Update Now'),
          ),
        ],
      ),
    );
  }

  static Future<void> _handleDownloadAndInstall(
    BuildContext context,
    String apkUrl,
  ) async {
    final canInstall =
        await _channel.invokeMethod<bool>('canInstallPackages') ?? false;

    if (!canInstall) {
      if (!context.mounted) return;
      final allow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: const Text('Permission Required'),
          content: const Text(
            'Direct app update karne ke liye "Allow from this source" on karein, phir wapas aakar Update Now par tap karein.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: FluxTheme.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Allow Permission'),
            ),
          ],
        ),
      );

      if (allow == true) {
        await _channel.invokeMethod('openInstallSettings');
      }
      return;
    }

    if (!context.mounted) return;
    final progressNotifier = ValueNotifier<double>(0.0);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: const Text('Downloading Update...'),
          content: ValueListenableBuilder<double>(
            valueListenable: progressNotifier,
            builder: (_, progress, _) {
              final pct = (progress * 100).clamp(0, 100).toInt();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    color: FluxTheme.accentGlow,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 12),
                  Text('$pct%'),
                ],
              );
            },
          ),
        ),
      ),
    );

    try {
      final cacheDir = await _channel.invokeMethod<String>('getCacheDir');
      final filePath = '$cacheDir/flux_update.apk';
      final file = File(filePath);
      if (await file.exists()) await file.delete();

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(apkUrl));
      final res = await req.close();

      final total = res.contentLength;
      int received = 0;
      final sink = file.openWrite();

      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          progressNotifier.value = received / total;
        }
      }
      await sink.close();

      if (context.mounted) Navigator.pop(context);
      await _channel.invokeMethod('installApk', {'path': filePath});
    } catch (_) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Download fail ho gaya. Dobara try karein.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      progressNotifier.dispose();
    }
  }
}
