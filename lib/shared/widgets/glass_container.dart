import 'dart:ui';

import 'package:flutter/material.dart';

class GlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final double? width;
  final bool isCrystal;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 24,
    this.padding,
    this.blur = 28,
    this.width,
    this.isCrystal = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          width: width,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0.0, 0.35, 1.0],
              colors: isDark
                  ? [
                      Colors.white.withValues(alpha: isCrystal ? 0.22 : 0.14),
                      Colors.white.withValues(alpha: isCrystal ? 0.08 : 0.05),
                      Colors.white.withValues(alpha: isCrystal ? 0.03 : 0.02),
                    ]
                  : [
                      Colors.white.withValues(alpha: isCrystal ? 0.85 : 0.72),
                      Colors.white.withValues(alpha: isCrystal ? 0.55 : 0.45),
                      Colors.white.withValues(alpha: isCrystal ? 0.35 : 0.28),
                    ],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: isCrystal ? 0.32 : 0.18)
                  : Colors.white.withValues(alpha: 0.92),
              width: isCrystal ? 1.25 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.08),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Top liquid specular highlight
              Positioned(
                top: 0,
                left: 16,
                right: 16,
                child: Container(
                  height: 1.2,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        Colors.white.withValues(alpha: isDark ? 0.55 : 0.95),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Padding(padding: padding ?? EdgeInsets.zero, child: child),
            ],
          ),
        ),
      ),
    );
  }
}
