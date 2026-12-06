import 'package:flutter/material.dart';

import '../../core/theme/flux_theme.dart';

class FluxAvatar extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final double radius;

  const FluxAvatar({
    super.key,
    required this.avatarUrl,
    required this.name,
    this.radius = 25,
  });

  @override
  Widget build(BuildContext context) {
    final hasUrl = avatarUrl != null && avatarUrl!.isNotEmpty;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: const BoxDecoration(
        color: FluxTheme.accent,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? Image.network(
              avatarUrl!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: radius * 0.72,
                  ),
                ),
              ),
            )
          : Center(
              child: Text(
                initial,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: radius * 0.72,
                ),
              ),
            ),
    );
  }
}
