import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/playback_repository.dart';
import 'tv_focusable.dart';

/// 1:1 Movie/Series card matching MovieCard.tsx across poster, tall, landscape,
/// and appleRanked variants with Netflix Top-10 outlined rank numerals and
/// platform corner badges.
class MovieCard extends StatelessWidget {
  final CatalogItem item;
  final OttPlatform platform;
  final VoidCallback onTap;
  final int? rank;
  final String variant; // poster | tall | landscape | appleRanked
  final bool showBrandBadge;
  final double? progress; // 0..1 for Continue Watching
  final double? widthOverride;

  const MovieCard({
    super.key,
    required this.item,
    required this.platform,
    required this.onTap,
    this.rank,
    this.variant = 'poster',
    this.showBrandBadge = true,
    this.progress,
    this.widthOverride,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OttPlatforms.tokensFor(platform);
    final isLandscape = variant == 'landscape';
    final isTall = variant == 'tall';
    final isAppleRanked = variant == 'appleRanked';

    final cardWidth = widthOverride ??
        (isLandscape
            ? 236.0
            : isAppleRanked
                ? 212.0
                : isTall
                    ? 148.0
                    : 144.0);
    final aspectRatio = isLandscape
        ? 16 / 9
        : isAppleRanked
            ? 16 / 10
            : 2 / 3;
    final imgUrl = isLandscape || isAppleRanked
        ? CatalogHelpers.imageUrl(
            item.backdropPath.isNotEmpty ? item.backdropPath : item.posterPath,
            width: 500,
          )
        : CatalogHelpers.imageUrl(
            item.posterPath.isNotEmpty ? item.posterPath : item.backdropPath,
            width: 342,
          );

    final isRecent = item.releaseDateMs >
        DateTime.now().subtract(const Duration(days: 180)).millisecondsSinceEpoch;

    final cardContent = SizedBox(
      width: cardWidth,
      child: TvFocusable(
        borderRadius: tokens.cardRadius,
        focusScale: 1.05,
        focusBorderColor: platform.color,
        onFocusGained: () {
          context.read<IPlaybackRepository>().prefetch(item);
        },
        onTap: onTap,
        builder: (context, focused, hovered) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                child: AspectRatio(
                  aspectRatio: aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: platform.surface),
                      if (imgUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: imgUrl,
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 180),
                          errorWidget: (_, __, ___) => _FallbackArt(
                            title: item.title,
                            surface: platform.surface,
                          ),
                        )
                      else
                        _FallbackArt(
                          title: item.title,
                          surface: platform.surface,
                        ),

                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.55, 1.0],
                            colors: [Colors.transparent, Color(0xCC000000)],
                          ),
                        ),
                      ),

                      if (showBrandBadge) _CornerBadge(platform: platform, isRecent: isRecent),

                      if (item.voteAverage != null && item.voteAverage! >= 6.0)
                        Positioned(
                          top: 7,
                          right: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: const Color(0xB8000000),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded,
                                    size: 11, color: Color(0xFFFBBF24)),
                                const SizedBox(width: 2.5),
                                Text(
                                  item.voteAverage!.toStringAsFixed(1),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      if (hovered || focused)
                        Center(
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: platform.color.withValues(alpha: 0.92),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: platform.color.withValues(alpha: 0.45),
                                  blurRadius: 16,
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: platform.usesDarkForegroundOnAccent
                                  ? Colors.black
                                  : Colors.white,
                              size: 26,
                            ),
                          ),
                        ),

                      if (isLandscape || isAppleRanked)
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: progress != null ? 10 : 8,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (isAppleRanked && rank != null) ...[
                                Text(
                                  '$rank',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                    height: 0.9,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (item.year.isNotEmpty)
                                      Text(
                                        '${item.year} · ${item.isSeries ? 'Series' : 'Movie'}',
                                        style: const TextStyle(
                                          color: Color(0xCCFFFFFF),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                      if (progress != null && progress! > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 3.5,
                            color: const Color(0x55FFFFFF),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress!.clamp(0.03, 1.0),
                              child: Container(color: platform.color),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!isLandscape && !isAppleRanked) ...[
                const SizedBox(height: 6),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  [
                    if (item.year.isNotEmpty) item.year,
                    item.isSeries ? 'Series' : 'Movie',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: platform.mutedText,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );

    if (rank != null && !isAppleRanked) {
      return SizedBox(
        width: cardWidth + 34,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomRight,
          children: [
            Positioned(
              left: 0,
              bottom: 34,
              child: _OutlinedRankNumber(rank: rank!, color: platform.color),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 34),
              child: cardContent,
            ),
          ],
        ),
      );
    }

    return cardContent;
  }
}

class _CornerBadge extends StatelessWidget {
  final OttPlatform platform;
  final bool isRecent;

  const _CornerBadge({required this.platform, required this.isRecent});

  @override
  Widget build(BuildContext context) {
    Widget? badge;
    switch (platform.id) {
      case 'netflix':
        badge = const Text(
          'N',
          style: TextStyle(
            color: Color(0xFFE50914),
            fontSize: 16,
            fontWeight: FontWeight.w900,
            shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
          ),
        );
        break;
      case 'prime':
        badge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xCC0F171E),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            '✓ prime',
            style: TextStyle(
              color: Color(0xFF00A8E1),
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
        break;
      case 'apple':
        badge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xB8000000),
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Text(
            'tv+',
            style: TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
        break;
      case 'discovery':
        badge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xCC2175D9),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'd+',
            style: TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
        break;
      default:
        if (isRecent) {
          badge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
            decoration: BoxDecoration(
              color: platform.color,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'NEW',
              style: TextStyle(
                color: platform.usesDarkForegroundOnAccent
                    ? Colors.black
                    : Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
              ),
            ),
          );
        }
    }
    if (badge == null) return const SizedBox.shrink();
    return Positioned(top: 7, left: 7, child: badge);
  }
}

class _OutlinedRankNumber extends StatelessWidget {
  final int rank;
  final Color color;

  const _OutlinedRankNumber({required this.rank, required this.color});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Text(
          '$rank',
          style: TextStyle(
            fontSize: 78,
            fontWeight: FontWeight.w900,
            height: 0.85,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.5
              ..color = Colors.white.withValues(alpha: 0.55),
          ),
        ),
        Text(
          '$rank',
          style: TextStyle(
            fontSize: 78,
            fontWeight: FontWeight.w900,
            height: 0.85,
            color: color.withValues(alpha: 0.16),
          ),
        ),
      ],
    );
  }
}

class _FallbackArt extends StatelessWidget {
  final String title;
  final Color surface;

  const _FallbackArt({required this.title, required this.surface});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: surface,
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
