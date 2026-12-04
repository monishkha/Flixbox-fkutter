import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/playback_repository.dart';
import '../providers/app_provider.dart';
import '../providers/detail_provider.dart';
import '../widgets/movie_card.dart';
import '../widgets/ott_shimmer.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 Platform-themed Movie & Series Detail Screen matching MovieDetailModal.tsx:
/// Supports Netflix, Prime Video (X-Ray Cast), Apple TV+ editorial, ZEE5, and default OTT,
/// with Seasons, Episodes, Related grid, Play/Resume, Watchlist, Like, and Share.
class MovieDetailScreen extends StatelessWidget {
  final CatalogItem item;
  final OttPlatform platform;
  final List<CatalogItem> catalogPool;
  final void Function(
    CatalogItem item, {
    int? season,
    int? episode,
    int resumeMs,
    List<SeriesEpisode> episodes,
  }) onPlay;
  final void Function(CatalogItem item) onSelectRelated;

  const MovieDetailScreen({
    super.key,
    required this.item,
    required this.platform,
    required this.catalogPool,
    required this.onPlay,
    required this.onSelectRelated,
  });

  @override
  Widget build(BuildContext context) {
    final resumeEntry = context.read<AppProvider>().findResumeEntry(item);
    return ChangeNotifierProvider(
      create: (ctx) => DetailProvider(
        catalog: ctx.read<ICatalogRepository>(),
        playback: ctx.read<IPlaybackRepository>(),
        item: item,
        catalogPool: catalogPool,
        initialSeason: resumeEntry?.season,
      ),
      child: _MovieDetailBody(
        platform: platform,
        onPlay: onPlay,
        onSelectRelated: onSelectRelated,
      ),
    );
  }
}

class _MovieDetailBody extends StatelessWidget {
  final OttPlatform platform;
  final void Function(
    CatalogItem item, {
    int? season,
    int? episode,
    int resumeMs,
    List<SeriesEpisode> episodes,
  }) onPlay;
  final void Function(CatalogItem item) onSelectRelated;

  const _MovieDetailBody({
    required this.platform,
    required this.onPlay,
    required this.onSelectRelated,
  });

  @override
  Widget build(BuildContext context) {
    final detail = context.watch<DetailProvider>();
    final app = context.watch<AppProvider>();
    final item = detail.item;
    final tokens = OttPlatforms.tokensFor(platform);
    final saved = app.isSaved(item);
    final resumeEntry = app.findResumeEntry(item);
    final padX = Responsive.horizontalPadding(context);
    final compact = Responsive.isCompact(context);

    final bgUrl = CatalogHelpers.imageUrl(
      item.backdropPath.isNotEmpty ? item.backdropPath : item.posterPath,
      width: 1280,
    );
    final onAccentFg =
        platform.usesDarkForegroundOnAccent ? Colors.black : Colors.white;
    final hasResume = resumeEntry != null && resumeEntry.positionMs > 4000;
    final resumeLabel = hasResume
        ? (item.isSeries && resumeEntry.season != null && resumeEntry.episode != null
            ? 'Resume S${resumeEntry.season} E${resumeEntry.episode}'
            : 'Resume')
        : tokens.primaryAction;

    return Scaffold(
      backgroundColor: tokens.detailSurface,
      body: CustomScrollView(
        slivers: [
          // Cinematic Backdrop Hero
          SliverToBoxAdapter(
            child: SizedBox(
              height: compact ? 370 : 480,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: platform.surface),
                  if (bgUrl.isNotEmpty)
                    CachedNetworkImage(imageUrl: bgUrl, fit: BoxFit.cover),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.35, 1.0],
                        colors: [
                          const Color(0x99000000),
                          Colors.transparent,
                          tokens.detailSurface,
                        ],
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.65, 1.0],
                        colors: [
                          tokens.detailSurface.withValues(alpha: 0.90),
                          tokens.detailSurface.withValues(alpha: 0.35),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // Top back button
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(padX, 12, padX, 0),
                        child: TvFocusable(
                          borderRadius: 24,
                          focusBorderColor: platform.color,
                          onTap: () => Navigator.of(context).pop(),
                          builder: (_, focused, hovered) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: hovered || focused
                                  ? const Color(0xCC000000)
                                  : const Color(0x99000000),
                              borderRadius: BorderRadius.circular(24),
                              border:
                                  Border.all(color: const Color(0x2EFFFFFF)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.arrow_back_rounded,
                                    color: Colors.white, size: 18),
                                SizedBox(width: 6),
                                Text(
                                  'Back',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Title + metadata + primary actions
                  Positioned(
                    left: padX,
                    right: padX,
                    bottom: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              tokens.eyebrow,
                              style: TextStyle(
                                color: platform.color,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.3,
                              ),
                            ),
                            if (platform.id == 'prime') ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0x28FFFFFF),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'X-RAY · UHD',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 26 : 42,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.6,
                            height: 1.06,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.voteAverage != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star_rounded,
                                      size: 16, color: Color(0xFFFBBF24)),
                                  const SizedBox(width: 3),
                                  Text(
                                    item.voteAverage!.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            if (item.year.isNotEmpty)
                              Text(
                                item.year,
                                style: TextStyle(
                                  color: platform.mutedText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (item.runtimeMinutes != null &&
                                item.runtimeMinutes! > 0)
                              Text(
                                '${item.runtimeMinutes}m',
                                style: TextStyle(
                                  color: platform.mutedText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                border:
                                    Border.all(color: const Color(0x44FFFFFF)),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'HD · 5.1',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            ...item.genres.take(3).map(
                                  (g) => Text(
                                    '· $g',
                                    style: const TextStyle(
                                      color: Color(0xFFD1D5DB),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            TvFocusable(
                              autofocus: true,
                              borderRadius: tokens.buttonRadius,
                              focusBorderColor: Colors.white,
                              onTap: () => onPlay(
                                item,
                                season: item.isSeries
                                    ? (resumeEntry?.season ??
                                        detail.selectedSeason)
                                    : null,
                                episode: item.isSeries
                                    ? (resumeEntry?.episode ?? 1)
                                    : null,
                                resumeMs: resumeEntry?.positionMs ?? 0,
                                episodes: detail.episodes,
                              ),
                              builder: (_, __, ___) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 26, vertical: 13),
                                decoration: BoxDecoration(
                                  color: platform.id == 'netflix'
                                      ? Colors.white
                                      : platform.color,
                                  borderRadius: BorderRadius.circular(
                                      tokens.buttonRadius),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      color: platform.id == 'netflix'
                                          ? Colors.black
                                          : onAccentFg,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      resumeLabel,
                                      style: TextStyle(
                                        color: platform.id == 'netflix'
                                            ? Colors.black
                                            : onAccentFg,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _ActionIconPill(
                              icon: saved
                                  ? Icons.check_rounded
                                  : Icons.add_rounded,
                              label: saved ? 'In List' : 'My List',
                              active: saved,
                              accent: platform.color,
                              radius: tokens.buttonRadius,
                              onTap: () => app.toggleSaved(item),
                            ),
                            _ActionIconPill(
                              icon: detail.liked
                                  ? Icons.thumb_up_rounded
                                  : Icons.thumb_up_outlined,
                              label: 'Like',
                              active: detail.liked,
                              accent: platform.color,
                              radius: tokens.buttonRadius,
                              onTap: detail.toggleLiked,
                            ),
                            _ActionIconPill(
                              icon: Icons.share_rounded,
                              label: 'Share',
                              active: false,
                              accent: platform.color,
                              radius: tokens.buttonRadius,
                              onTap: () => Share.share(
                                'Watch ${item.title} (${item.year}) on FlixBox!',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Overview + Cast + Tabs
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(padX, 6, padX, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.overview.isNotEmpty) ...[
                    Text(
                      item.overview,
                      style: const TextStyle(
                        color: Color(0xFFD1D5DB),
                        fontSize: 14,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],

                  // Cast Strip (Prime X-Ray / Apple / Netflix)
                  if (item.cast.isNotEmpty) ...[
                    Text(
                      platform.id == 'prime' ? 'X-RAY · CAST' : 'STARRING',
                      style: TextStyle(
                        color: platform.color,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 82,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: item.cast.take(12).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (_, idx) {
                          final member = item.cast[idx];
                          final avatar =
                              CatalogHelpers.imageUrl(member.profilePath, width: 185);
                          return SizedBox(
                            width: 170,
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0x10FFFFFF),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: const Color(0x16FFFFFF)),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor: platform.surface,
                                    backgroundImage: avatar.isNotEmpty
                                        ? CachedNetworkImageProvider(avatar)
                                        : null,
                                    child: avatar.isEmpty
                                        ? const Icon(Icons.person_rounded,
                                            color: Colors.white54, size: 20)
                                        : null,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          member.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if (member.character != null &&
                                            member.character!.isNotEmpty)
                                          Text(
                                            member.character!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: platform.mutedText,
                                              fontSize: 10.5,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],

                  // Section Tabs
                  Row(
                    children: [
                      if (item.isSeries)
                        _DetailTabButton(
                          label: 'Episodes',
                          active: detail.selectedTab == DetailTab.episodes,
                          accent: platform.color,
                          onTap: () => detail.setTab(DetailTab.episodes),
                        ),
                      _DetailTabButton(
                        label: 'More Like This',
                        active: detail.selectedTab == DetailTab.related,
                        accent: platform.color,
                        onTap: () => detail.setTab(DetailTab.related),
                      ),
                      _DetailTabButton(
                        label: 'Details',
                        active: detail.selectedTab == DetailTab.details,
                        accent: platform.color,
                        onTap: () => detail.setTab(DetailTab.details),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0x18FFFFFF), height: 1),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),

          // Active Tab Body
          if (detail.selectedTab == DetailTab.episodes && item.isSeries)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(padX, 0, padX, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Season selector pills
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: detail.seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final s = detail.seasons[idx];
                          final active = s == detail.selectedSeason;
                          return TvFocusable(
                            borderRadius: 18,
                            focusBorderColor: platform.color,
                            onTap: () => detail.setSeason(s),
                            builder: (_, __, ___) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: active
                                    ? platform.color
                                    : const Color(0x16FFFFFF),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                'Season $s',
                                style: TextStyle(
                                  color: active
                                      ? onAccentFg
                                      : Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (detail.loadingEpisodes)
                      Column(
                        children: List.generate(
                          4,
                          (_) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: OttShimmerBox(
                              width: double.infinity,
                              height: 92,
                              borderRadius: 12,
                              platformId: platform.id,
                            ),
                          ),
                        ),
                      )
                    else if (detail.seasonEpisodes.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'Tap Play above to start Season ${detail.selectedSeason} Episode 1 directly.',
                          style: TextStyle(
                            color: platform.mutedText,
                            fontSize: 13.5,
                          ),
                        ),
                      )
                    else
                      Column(
                        children: detail.seasonEpisodes.map((ep) {
                          final thumb = CatalogHelpers.imageUrl(
                            ep.thumbnail.isNotEmpty
                                ? ep.thumbnail
                                : item.backdropPath,
                            width: 400,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: TvFocusable(
                              borderRadius: 12,
                              focusBorderColor: platform.color,
                              onFocusGained: () => detail.prefetchEpisode(
                                  ep.season, ep.episode),
                              onTap: () => onPlay(
                                item,
                                season: ep.season,
                                episode: ep.episode,
                                resumeMs: 0,
                                episodes: detail.episodes,
                              ),
                              builder: (_, focused, hovered) => Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: hovered || focused
                                      ? const Color(0x1EFFFFFF)
                                      : const Color(0x0DFFFFFF),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: hovered || focused
                                        ? platform.color.withValues(alpha: 0.7)
                                        : const Color(0x14FFFFFF),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: SizedBox(
                                        width: compact ? 120 : 162,
                                        height: compact ? 70 : 92,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Container(color: platform.surface),
                                            if (thumb.isNotEmpty)
                                              CachedNetworkImage(
                                                imageUrl: thumb,
                                                fit: BoxFit.cover,
                                              ),
                                            Center(
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xB8000000),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                      color: Colors.white54),
                                                ),
                                                child: const Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: platform.color
                                                      .withValues(alpha: 0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'S${ep.season} E${ep.episode}',
                                                  style: TextStyle(
                                                    color: platform.color,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              if (ep.durationMin != null &&
                                                  ep.durationMin! > 0) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  '${ep.durationMin}m',
                                                  style: TextStyle(
                                                    color: platform.mutedText,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            ep.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (ep.overview.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              ep.overview,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: platform.mutedText,
                                                fontSize: 12,
                                                height: 1.35,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            )
          else if (detail.selectedTab == DetailTab.related)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(padX, 0, padX, 40),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: Responsive.gridCrossAxisCount(context),
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.56,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final rel = detail.relatedItems[index];
                    return MovieCard(
                      item: rel,
                      platform: platform,
                      widthOverride: double.infinity,
                      onTap: () => onSelectRelated(rel),
                    );
                  },
                  childCount: detail.relatedItems.length,
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(padX, 0, padX, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DetailInfoRow('Title', item.title),
                    if (item.year.isNotEmpty) _DetailInfoRow('Release Year', item.year),
                    _DetailInfoRow('Format', item.isSeries ? 'TV Series' : 'Feature Film'),
                    if (item.genres.isNotEmpty)
                      _DetailInfoRow('Genres', item.genres.join(', ')),
                    if (item.originalLanguage.isNotEmpty)
                      _DetailInfoRow(
                        'Original Language',
                        item.originalLanguage.toUpperCase(),
                      ),
                    if (item.directors.isNotEmpty)
                      _DetailInfoRow('Director', item.directors.join(', ')),
                    if (item.effectiveImdbId.isNotEmpty)
                      _DetailInfoRow('IMDb ID', item.effectiveImdbId),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionIconPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  const _ActionIconPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: radius,
      focusBorderColor: accent,
      onTap: onTap,
      builder: (_, focused, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.25)
              : (hovered || focused
                  ? const Color(0x32FFFFFF)
                  : const Color(0x1EFFFFFF)),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: active ? accent : const Color(0x28FFFFFF),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 19),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailTabButton extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _DetailTabButton({
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 18),
      child: TvFocusable(
        borderRadius: 6,
        focusBorderColor: accent,
        onTap: onTap,
        builder: (_, __, ___) => Container(
          padding: const EdgeInsets.only(bottom: 10, top: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? accent : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF9CA3AF),
              fontSize: 14.5,
              fontWeight: active ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailInfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF9CA3AF),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
