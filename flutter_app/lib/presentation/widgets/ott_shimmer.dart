import 'package:flutter/material.dart';
import '../../core/constants/platforms.dart';

/// Platform-tinted shimmer skeleton matching OttShimmer.tsx.
class OttShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final String platformId;

  const OttShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 10,
    this.platformId = 'desiflix',
  });

  @override
  State<OttShimmerBox> createState() => _OttShimmerBoxState();
}

class _OttShimmerBoxState extends State<OttShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OttPlatforms.shimmerFor(widget.platformId);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value * 2 - 1;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            color: palette.base,
            gradient: LinearGradient(
              begin: Alignment(t - 0.8, -0.2),
              end: Alignment(t + 0.8, 0.2),
              colors: [
                palette.base,
                palette.highlight,
                palette.accentSheen,
                palette.base,
              ],
              stops: const [0.0, 0.42, 0.56, 1.0],
            ),
          ),
        );
      },
    );
  }
}

class OttHomeShimmer extends StatelessWidget {
  final String platformId;
  final double heroHeight;

  const OttHomeShimmer({
    super.key,
    this.platformId = 'desiflix',
    this.heroHeight = 360,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OttPlatforms.tokensFor(OttPlatforms.byId(platformId));
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OttShimmerBox(
            width: double.infinity,
            height: heroHeight,
            borderRadius: tokens.heroRadius,
            platformId: platformId,
          ),
          const SizedBox(height: 20),
          Row(
            children: List.generate(
              5,
              (i) => Padding(
                padding: const EdgeInsets.only(right: 10),
                child: OttShimmerBox(
                  width: 78,
                  height: 32,
                  borderRadius: 18,
                  platformId: platformId,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          for (var row = 0; row < 3; row++) ...[
            OttShimmerBox(
              width: 170,
              height: 18,
              borderRadius: 6,
              platformId: platformId,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 7,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, __) => OttShimmerBox(
                  width: 140,
                  height: 210,
                  borderRadius: tokens.cardRadius,
                  platformId: platformId,
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }
}
