import 'dart:ui';

import 'package:flutter/material.dart';

class FluxAttachmentSheet extends StatelessWidget {
  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onDocument;
  final VoidCallback onAudio;
  final VoidCallback onContact;
  final VoidCallback onPoll;

  const FluxAttachmentSheet({
    super.key,
    required this.onGallery,
    required this.onCamera,
    required this.onDocument,
    required this.onAudio,
    required this.onContact,
    required this.onPoll,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 74),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              color: (isDark ? const Color(0xFF1A1A24) : Colors.white)
                  .withValues(alpha: isDark ? 0.92 : 0.95),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: (isDark ? Colors.white : Colors.black).withValues(
                  alpha: 0.10,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _item(
                        icon: Icons.photo_library_rounded,
                        label: 'Gallery',
                        color: const Color(0xFF8B5CF6),
                        onTap: onGallery,
                      ),
                      _item(
                        icon: Icons.camera_alt_rounded,
                        label: 'Camera',
                        color: const Color(0xFFEC4899),
                        onTap: onCamera,
                      ),
                      _item(
                        icon: Icons.insert_drive_file_rounded,
                        label: 'Document',
                        color: const Color(0xFF3B82F6),
                        onTap: onDocument,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _item(
                        icon: Icons.headphones_rounded,
                        label: 'Audio',
                        color: const Color(0xFFF97316),
                        onTap: onAudio,
                      ),
                      _item(
                        icon: Icons.person_rounded,
                        label: 'Contact',
                        color: const Color(0xFF06B6D4),
                        onTap: onContact,
                      ),
                      _item(
                        icon: Icons.poll_rounded,
                        label: 'Poll',
                        color: const Color(0xFF10B981),
                        onTap: onPoll,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _item({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 76,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.18),
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.withValues(alpha: 0.45),
                  width: 1.2,
                ),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
