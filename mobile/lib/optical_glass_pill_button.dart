import 'package:flutter/material.dart';

enum GlassPillTone {
  violet, // Add Member, Create Account
  slate, // Edit Room, neutral actions
  green, // Record Payment, WhatsApp share
  red, // Log Out, destructive actions
  primarySolid, // Sign In (deep optical violet glass)
}

class OpticalGlassPillButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final Widget? customIcon;
  final VoidCallback? onTap;
  final GlassPillTone tone;
  final double height;
  final bool expand;

  /// When false, the right-side caustic lens glow is left off and the pill
  /// reads as flat frosted glass.
  final bool glow;

  const OpticalGlassPillButton({
    super.key,
    required this.label,
    this.icon,
    this.customIcon,
    required this.onTap,
    this.tone = GlassPillTone.violet,
    this.height = 34,
    this.expand = false,
    this.glow = true,
  });

  @override
  State<OpticalGlassPillButton> createState() => _OpticalGlassPillButtonState();
}

class _OpticalGlassPillButtonState extends State<OpticalGlassPillButton> {
  bool _pressed = false;

  _OpticalPalette _palette() {
    switch (widget.tone) {
      case GlassPillTone.primarySolid:
        return const _OpticalPalette(
          bodyStart: Color(0xFF5148C8),
          bodyMid: Color(0xFF635BDB),
          bodyEnd: Color(0xFF7B73F0),
          foreground: Color(0xFFFFFFFF),
          rimHighlight: Color(0xFFFFFFFF),
          rimDim: Color(0x66FFFFFF),
          causticOpacity: 0.36,
          innerDepthOpacity: 0.22,
        );
      case GlassPillTone.green:
        return const _OpticalPalette(
          bodyStart: Color(0xFFD9F7E4),
          bodyMid: Color(0xFFE9FBF0),
          bodyEnd: Color(0xFFF4FDF7),
          foreground: Color(0xFF15803D),
          rimHighlight: Color(0xFFFFFFFF),
          rimDim: Color(0x99FFFFFF),
          causticOpacity: 0.90,
          innerDepthOpacity: 0.07,
        );
      case GlassPillTone.red:
        return const _OpticalPalette(
          bodyStart: Color(0xFFFCD9D9),
          bodyMid: Color(0xFFFEE8E8),
          bodyEnd: Color(0xFFFFF5F5),
          foreground: Color(0xFFDC2626),
          rimHighlight: Color(0xFFFFFFFF),
          rimDim: Color(0x99FFFFFF),
          causticOpacity: 0.90,
          innerDepthOpacity: 0.07,
        );
      case GlassPillTone.slate:
        return const _OpticalPalette(
          bodyStart: Color(0xFFE2E8F0),
          bodyMid: Color(0xFFEEF2F7),
          bodyEnd: Color(0xFFF8FAFC),
          foreground: Color(0xFF172033),
          rimHighlight: Color(0xFFFFFFFF),
          rimDim: Color(0x99FFFFFF),
          causticOpacity: 0.92,
          innerDepthOpacity: 0.08,
        );
      case GlassPillTone.violet:
        return const _OpticalPalette(
          bodyStart: Color(0xFFDFE2FF),
          bodyMid: Color(0xFFECEEFF),
          bodyEnd: Color(0xFFF6F7FF),
          foreground: Color(0xFF635BDB),
          rimHighlight: Color(0xFFFFFFFF),
          rimDim: Color(0x99FFFFFF),
          causticOpacity: 0.92,
          innerDepthOpacity: 0.07,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _palette();
    final isDisabled = widget.onTap == null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: isDisabled ? null : (_) => setState(() => _pressed = true),
      onTapUp: isDisabled
          ? null
          : (_) {
              setState(() => _pressed = false);
              widget.onTap?.call();
            },
      onTapCancel: isDisabled ? null : () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: const Cubic(0.22, 1, 0.36, 1),
        child: Opacity(
          opacity: isDisabled ? 0.5 : 1.0,
          child: Container(
            height: widget.height,
            decoration: const ShapeDecoration(
              shape: StadiumBorder(),
              shadows: [
                // Subtle slate ambient shadow (#172033 @ 6%)
                BoxShadow(
                  color: Color(0x0F172033),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
                // Tight contact shadow directly under the glass pill
                BoxShadow(
                  color: Color(0x08172033),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: ClipPath(
              clipper: const ShapeBorderClipper(shape: StadiumBorder()),
              child: CustomPaint(
                painter: _RealisticGlassPainter(
                  palette: palette,
                  glow: widget.glow,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: widget.expand
                        ? MainAxisSize.max
                        : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.customIcon != null) ...[
                        widget.customIcon!,
                        const SizedBox(width: 6),
                      ] else if (widget.icon != null) ...[
                        Icon(
                          widget.icon,
                          size: 15,
                          color: palette.foreground,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpticalPalette {
  final Color bodyStart;
  final Color bodyMid;
  final Color bodyEnd;
  final Color foreground;
  final Color rimHighlight;
  final Color rimDim;
  final double causticOpacity;
  final double innerDepthOpacity;

  const _OpticalPalette({
    required this.bodyStart,
    required this.bodyMid,
    required this.bodyEnd,
    required this.foreground,
    required this.rimHighlight,
    required this.rimDim,
    required this.causticOpacity,
    required this.innerDepthOpacity,
  });
}

class _RealisticGlassPainter extends CustomPainter {
  final _OpticalPalette palette;
  final bool glow;

  const _RealisticGlassPainter({required this.palette, this.glow = true});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = size.height / 2;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    // 1. Base translucent glass body (richer on left, brighter toward right light source)
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [palette.bodyStart, palette.bodyMid, palette.bodyEnd],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, bodyPaint);

    // 2. Curved right-side caustic refraction crescent (the signature "real glass" lens glow)
    if (glow) {
      final causticRect = Rect.fromLTWH(
        size.width - size.height * 1.15,
        size.height * 0.08,
        size.height * 1.05,
        size.height * 0.84,
      );
      final causticPaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.55, 0.0),
          radius: 0.72,
          colors: [
            Colors.white.withValues(alpha: palette.causticOpacity),
            Colors.white.withValues(alpha: palette.causticOpacity * 0.35),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(causticRect);
      canvas.drawOval(causticRect, causticPaint);
    }

    // 3. Subtle top-to-bottom glass thickness shading (gives 3D lens volume)
    final depthPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: palette.causticOpacity * 0.45),
          Colors.transparent,
          const Color(0xFF172033).withValues(alpha: palette.innerDepthOpacity),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, depthPaint);

    // 4. Crisp outer white border (#FFFFFF)
    final outerBorderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white;
    canvas.drawRRect(rrect.deflate(0.6), outerBorderPaint);

    // 5. Inner directional specular bevel (brightest on the right curve, soft on the left)
    final innerBevelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          palette.rimDim,
          Colors.white.withValues(alpha: 0.4),
          palette.rimHighlight,
        ],
        stops: const [0.0, 0.65, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(1.6), innerBevelPaint);
  }

  @override
  bool shouldRepaint(covariant _RealisticGlassPainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.glow != glow;
}
