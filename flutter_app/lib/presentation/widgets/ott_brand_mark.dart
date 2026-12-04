import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 1:1 OTT brand icons and wordmarks matching OttRail.tsx.
class OttBrandMark extends StatelessWidget {
  final String platformId;
  final bool wordmark;
  final double size;

  const OttBrandMark({
    super.key,
    required this.platformId,
    this.wordmark = false,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    switch (platformId) {
      case 'desiflix':
        if (wordmark) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/icon/flixbox_icon.png',
                  width: size + 8,
                  height: size + 8,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 9),
              const Text(
                'FlixBox',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: Colors.white,
                ),
              ),
            ],
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset(
            'assets/icon/flixbox_icon.png',
            width: size + 10,
            height: size + 10,
            fit: BoxFit.cover,
          ),
        );

      case 'netflix':
        if (wordmark) {
          return SvgPicture.asset(
            'assets/ott/logos/netflix.svg',
            height: size,
            fit: BoxFit.contain,
          );
        }
        return _NetflixMonogram(size: size);

      case 'prime':
        if (wordmark) {
          return SvgPicture.asset(
            'assets/ott/logos/prime.svg',
            height: size,
            fit: BoxFit.contain,
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'prime',
              style: TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 1),
            CustomPaint(
              size: const Size(26, 7),
              painter: _PrimeSmilePainter(),
            ),
          ],
        );

      case 'hotstar':
        if (wordmark) {
          return Image.asset(
            'assets/ott/logos/hotstar.png',
            height: size + 2,
            fit: BoxFit.contain,
          );
        }
        return SvgPicture.asset(
          'assets/ott/logos/hotstar_icon.svg',
          width: size + 2,
          height: size + 2,
          fit: BoxFit.contain,
        );

      case 'zee5':
        return SvgPicture.asset(
          'assets/ott/logos/zee5.svg',
          height: wordmark ? size + 2 : size + 4,
          fit: BoxFit.contain,
        );

      case 'apple':
        return SvgPicture.asset(
          'assets/ott/logos/apple.svg',
          height: wordmark ? size - 2 : size - 5,
          fit: BoxFit.contain,
        );

      case 'sonyliv':
        return Image.asset(
          'assets/ott/logos/sonyliv.png',
          height: wordmark ? size + 2 : size + 4,
          fit: BoxFit.contain,
        );

      case 'discovery':
        if (wordmark) {
          return SvgPicture.asset(
            'assets/ott/logos/discovery.svg',
            height: size - 2,
            fit: BoxFit.contain,
          );
        }
        return SvgPicture.asset(
          'assets/ott/logos/discovery_icon.svg',
          width: size + 2,
          height: size + 2,
          fit: BoxFit.contain,
        );

      case 'aha':
        return SvgPicture.asset(
          'assets/ott/logos/aha.svg',
          height: wordmark ? size : size - 2,
          fit: BoxFit.contain,
        );

      case 'live_tv':
        return _LiveTvGlyph(size: size, showLabel: wordmark);

      default:
        return Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: size);
    }
  }
}

class _NetflixMonogram extends StatelessWidget {
  final double size;
  const _NetflixMonogram({required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 0.72,
      height: size,
      child: CustomPaint(painter: _NetflixNPainter()),
    );
  }
}

class _NetflixNPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final barW = w * 0.30;

    final darkRed = Paint()..color = const Color(0xFFB1060F);
    final brightRed = Paint()..color = const Color(0xFFE50914);

    canvas.drawRect(Rect.fromLTWH(0, 0, barW, h), darkRed);
    canvas.drawRect(Rect.fromLTWH(w - barW, 0, barW, h), darkRed);

    final ribbon = Path()
      ..moveTo(0, 0)
      ..lineTo(barW, 0)
      ..lineTo(w, h)
      ..lineTo(w - barW, h)
      ..close();
    canvas.drawPath(ribbon, brightRed);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PrimeSmilePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF00A8E1)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(2, 1)
      ..quadraticBezierTo(size.width * 0.5, size.height + 1, size.width - 3, 1.5);
    canvas.drawPath(path, paint);

    final arrow = Path()
      ..moveTo(size.width - 6, 0.5)
      ..lineTo(size.width - 2.5, 1.5)
      ..lineTo(size.width - 4.5, 5);
    canvas.drawPath(arrow, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LiveTvGlyph extends StatelessWidget {
  final double size;
  final bool showLabel;
  const _LiveTvGlyph({required this.size, required this.showLabel});

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: size + 6,
      height: size + 6,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: const LinearGradient(
          colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(Icons.live_tv_rounded, color: Colors.white, size: size * 0.68),
    );
    if (!showLabel) return badge;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        const SizedBox(width: 8),
        const Text(
          'Live TV',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}
