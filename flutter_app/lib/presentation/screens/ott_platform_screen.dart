import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../providers/app_provider.dart';
import '../providers/ott_platform_provider.dart';
import '../widgets/ott_brand_mark.dart';
import '../widgets/ott_shimmer.dart';
import '../widgets/shelf_row.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 Per-OTT Platform Home matching OttPlatformHome.tsx:
/// Authentic visual layouts for Netflix, Prime Video, JioHotstar, ZEE5, Apple TV+,
/// SonyLIV, Discovery+, and aha — zero setState, powered by OttPlatformProvider.
class OttPlatformScreen extends StatefulWidget {
  final OttPlatform platform;
  final void Function(CatalogItem item) onSelectItem;
  final void Function(CatalogItem item) onPlayItem;
  final VoidCallback onOpenSearch;
  final void Function(String title, List<CatalogItem> items) onExploreAll;

  const OttPlatformScreen({
    super.key,
    required this.platform,
    required this.onSelectItem,
    required this.onPlayItem,
    required this.onOpenSearch,
    required this.onExploreAll,
  });

  @override
  State<OttPlatformScreen> createState() => _OttPlatformScreenState();
}

class _OttPlatformScreenState extends State<OttPlatformScreen> {
  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant OttPlatformScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.platform.id != widget.platform.id) {
      _scheduleLoad();
    }
  }

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final world = context.read<AppProvider>().worldRegion;
      context.read<OttPlatformProvider>().ensureLoaded(
            widget.platform,
            worldRegion: world,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final ott = context.watch<OttPlatformProvider>();
    final platform = widget.platform;
    final tokens = OttPlatforms.tokensFor(platform);
    final padX = Responsive.horizontalPadding(context);
    final heroH = Responsive.heroHeight(context, platformId: platform.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ott.ensureLoaded(platform, worldRegion: app.worldRegion);
      }
    });

    final slides = ott.heroSlidesFor(platform, app.savedIds);
    final activeHero =
        slides.isNotEmpty ? slides[ott.heroIndex % slides.length] : null;
    final shelves = ott.shelvesFor(platform, app.savedIds);
    final cwEntries = app.continueWatchingForPlatform(platform.id);
    final cwProgress = <String, double>{
      for (final e in cwEntries)
        e.id: e.durationMs > 0 ? (e.positionMs / e.durationMs) : 0,
    };

    return Container(
      color: platform.background,
      child: RefreshIndicator(
        color: platform.color,
        backgroundColor: platform.surface,
        onRefresh: () => ott.loadPlatform(
          platform,
          worldRegion: app.worldRegion,
          force: true,
        ),
        child: CustomScrollView(
          slivers: [
            // Platform-Authentic Sticky Header
            SliverAppBar(
              pinned: true,
              elevation: 0,
              toolbarHeight: 62,
              backgroundColor: platform.background.withValues(alpha: 0.94),
              surfaceTintColor: Colors.transparent,
              automaticallyImplyLeading: false,
              titleSpacing: padX,
              title: Row(
                children: [
                  OttBrandMark(
                    platformId: platform.id,
                    wordmark: true,
                    size: 24,
                  ),
                  const Spacer(),
                  if (platform.supportsWorldRegion) ...[
                    TvFocusable(
                      borderRadius: 20,
                      focusBorderColor: platform.color,
                      onTap: () async {
                        await app.toggleWorldRegion();
                        if (context.mounted) {
                          ott.loadPlatform(
                            platform,
                            worldRegion: app.worldRegion,
                            force: true,
                          );
                        }
                      },
                      builder: (_, focused, hovered) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: hovered || focused
                              ? const Color(0x28FFFFFF)
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: app.worldRegion
                                ? platform.color
                                : const Color(0x22FFFFFF),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              app.worldRegion
                                  ? Icons.public_rounded
                                  : Icons.flag_rounded,
                              size: 14,
                              color: platform.color,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              app.worldRegion ? 'World' : 'India',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  TvFocusable(
                    borderRadius: 12,
                    focusBorderColor: platform.color,
                    onTap: widget.onOpenSearch,
                    builder: (_, focused, hovered) => Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: hovered || focused
                            ? const Color(0x28FFFFFF)
                            : const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.search_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),

            // Platform-Specific Tab Bar (ZEE5 double row, Apple genres, or OTT browse tabs)
            SliverToBoxAdapter(
              child: _PlatformNavigationStrip(
                platform: platform,
                tokens: tokens,
                ott: ott,
                padX: padX,
              ),
            ),

            if (ott.loading && ott.allCombined.isEmpty)
              SliverToBoxAdapter(
                child: OttHomeShimmer(
                  platformId: platform.id,
                  heroHeight: heroH,
                ),
              )
            else ...[
              // Platform-Authentic Hero Banner
              if (activeHero != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(padX, 10, padX, 20),
                    child: platform.id == 'zee5'
                        ? _Zee5SplitHero(
                            hero: activeHero,
                            queue: slides.skip(1).take(4).toList(),
                            platform: platform,
                            height: heroH,
                            onPlay: widget.onPlayItem,
                            onDetails: widget.onSelectItem,
                          )
                        : _OttHeroCard(
                            item: activeHero,
                            platform: platform,
                            tokens: tokens,
                            height: heroH,
                            saved: app.isSaved(activeHero),
                            slideIndex: ott.heroIndex % slides.length,
                            slideCount: slides.length,
                            onSelectSlide: ott.setHeroIndex,
                            onPlay: () => widget.onPlayItem(activeHero),
                            onMoreInfo: () => widget.onSelectItem(activeHero),
                            onToggleSave: () => app.toggleSaved(activeHero),
                          ),
                  ),
                ),

              // Platform-specific Brand Hubs & Language Strips
              if (platform.id == 'hotstar')
                SliverToBoxAdapter(
                  child: _BrandHubStrip(
                    padX: padX,
                    accent: platform.color,
                    hubs: const [
                      ('Disney', Color(0xFF0E4FA8)),
                      ('Pixar', Color(0xFF1D6EC9)),
                      ('Marvel', Color(0xFFC81E1E)),
                      ('Star Wars', Color(0xFF334155)),
                      ('Nat Geo', Color(0xFFD97706)),
                    ],
                    onPick: (hub) => ott.setSelectedTab(
                      hub == 'Disney' || hub == 'Pixar' ? 'Disney' : 'For You',
                    ),
                  ),
                ),

              if (platform.id == 'sonyliv')
                SliverToBoxAdapter(
                  child: _BrandHubStrip(
                    padX: padX,
                    accent: platform.color,
                    hubs: const [
                      ('LIV Originals', Color(0xFFFF7A00)),
                      ('Live Sports', Color(0xFFE11D48)),
                      ('Sony Entertainment', Color(0xFF7C3AED)),
                      ('SAB Comedy', Color(0xFF0EA5E9)),
                    ],
                    onPick: (hub) => ott.setSelectedTab(
                      hub.contains('Sports') ? 'Sports' : 'Originals',
                    ),
                  ),
                ),

              if (platform.id == 'discovery')
                SliverToBoxAdapter(
                  child: _BrandHubStrip(
                    padX: padX,
                    accent: platform.color,
                    hubs: const [
                      ('Discovery', Color(0xFF2175D9)),
                      ('Animal Planet', Color(0xFF16A34A)),
                      ('TLC', Color(0xFFDB2777)),
                      ('ID Crime', Color(0xFFDC2626)),
                      ('Science', Color(0xFF0284C7)),
                    ],
                    onPick: (hub) {
                      if (hub.contains('Crime')) {
                        ott.setSelectedTab('True Crime');
                      } else if (hub.contains('Science')) {
                        ott.setSelectedTab('Science');
                      } else {
                        ott.setSelectedTab('Nature');
                      }
                    },
                  ),
                ),

              if (platform.id == 'zee5')
                SliverToBoxAdapter(
                  child: _Zee5LanguageCards(
                    padX: padX,
                    activeCode: ott.zee5Language,
                    loading: ott.loadingZee5Lang,
                    onPick: ott.setZee5Language,
                  ),
                ),

              if (platform.id == 'aha')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(padX, 0, padX, 20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF451608), Color(0xFF240C05)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFFF5A1F).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF5A1F),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'aha GOLD',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              '100% Telugu & Tamil Blockbusters in 4K Dolby Audio',
                              style: TextStyle(
                                color: Color(0xFFFFE4D6),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Continue Watching Shelf
              if (cwEntries.isNotEmpty)
                SliverToBoxAdapter(
                  child: ShelfRow(
                    title: 'Continue Watching',
                    eyebrow: 'RESUME ON ${platform.shortName.toUpperCase()}',
                    items: cwEntries.map((e) => e.item).toList(),
                    platform: platform,
                    variant: 'landscape',
                    progressById: cwProgress,
                    onSelectItem: widget.onPlayItem,
                  ),
                ),

              // Deduplicated Platform Shelves
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    for (final shelf in shelves)
                      ShelfRow(
                        title: shelf.title,
                        eyebrow: shelf.eyebrow,
                        items: shelf.items,
                        platform: platform,
                        ranked: shelf.ranked,
                        variant: shelf.variant,
                        showBrandBadge: shelf.showBrandBadge,
                        onSelectItem: widget.onSelectItem,
                        onSeeAll: () =>
                            widget.onExploreAll(shelf.title, shelf.items),
                      ),
                    if (shelves.isEmpty && !ott.loading)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 48),
                        child: Text(
                          ott.error ?? 'No titles match this category yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: platform.mutedText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(height: 36),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlatformNavigationStrip extends StatelessWidget {
  final OttPlatform platform;
  final OttTokens tokens;
  final OttPlatformProvider ott;
  final double padX;

  const _PlatformNavigationStrip({
    required this.platform,
    required this.tokens,
    required this.ott,
    required this.padX,
  });

  @override
  Widget build(BuildContext context) {
    if (platform.id == 'zee5') {
      return Padding(
        padding: EdgeInsets.fromLTRB(padX, 6, padX, 8),
        child: SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: OttPlatforms.zee5Universes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final u = OttPlatforms.zee5Universes[idx];
              final active = ott.zee5Universe == u;
              return _TabChip(
                label: u,
                active: active,
                platform: platform,
                underlineStyle: false,
                onTap: () => ott.setZee5Universe(u),
              );
            },
          ),
        ),
      );
    }

    if (platform.id == 'apple') {
      const appleGenres = ['All', 'Drama', 'Sci-Fi', 'Comedy', 'Thriller', 'Documentary'];
      return Padding(
        padding: EdgeInsets.fromLTRB(padX, 6, padX, 8),
        child: SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: appleGenres.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final g = appleGenres[idx];
              return _TabChip(
                label: g,
                active: ott.appleGenre == g,
                platform: platform,
                underlineStyle: false,
                onTap: () => ott.setAppleGenre(g),
              );
            },
          ),
        ),
      );
    }

    final tabs = OttPlatforms.browseTabs[platform.id] ?? const ['All'];
    return Padding(
      padding: EdgeInsets.fromLTRB(padX, 6, padX, 8),
      child: SizedBox(
        height: 38,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, idx) {
            final t = tabs[idx];
            return _TabChip(
              label: t,
              active: ott.selectedTab == t,
              platform: platform,
              underlineStyle: tokens.tabStyle == OttTabStyle.underline,
              onTap: () => ott.setSelectedTab(t),
            );
          },
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool active;
  final OttPlatform platform;
  final bool underlineStyle;
  final VoidCallback onTap;

  const _TabChip({
    required this.label,
    required this.active,
    required this.platform,
    required this.underlineStyle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: underlineStyle ? 6 : 20,
      focusBorderColor: platform.color,
      onTap: onTap,
      builder: (_, focused, hovered) {
        if (underlineStyle) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? platform.color : Colors.transparent,
                  width: 2.5,
                ),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active || hovered ? Colors.white : platform.mutedText,
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? platform.color
                : (hovered || focused
                    ? const Color(0x22FFFFFF)
                    : const Color(0x14FFFFFF)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active ? platform.color : const Color(0x1EFFFFFF),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? (platform.usesDarkForegroundOnAccent
                      ? Colors.black
                      : Colors.white)
                  : Colors.white,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        );
      },
    );
  }
}

class _OttHeroCard extends StatelessWidget {
  final CatalogItem item;
  final OttPlatform platform;
  final OttTokens tokens;
  final double height;
  final bool saved;
  final int slideIndex;
  final int slideCount;
  final void Function(int) onSelectSlide;
  final VoidCallback onPlay;
  final VoidCallback onMoreInfo;
  final VoidCallback onToggleSave;

  const _OttHeroCard({
    required this.item,
    required this.platform,
    required this.tokens,
    required this.height,
    required this.saved,
    required this.slideIndex,
    required this.slideCount,
    required this.onSelectSlide,
    required this.onPlay,
    required this.onMoreInfo,
    required this.onToggleSave,
  });

  @override
  Widget build(BuildContext context) {
    final compact = Responsive.isCompact(context);
    final isNetflixCentered = platform.id == 'netflix' && compact;
    final imgUrl = CatalogHelpers.imageUrl(
      isNetflixCentered
          ? (item.posterPath.isNotEmpty ? item.posterPath : item.backdropPath)
          : (item.backdropPath.isNotEmpty ? item.backdropPath : item.posterPath),
      width: 1280,
    );
    final onAccentFg =
        platform.usesDarkForegroundOnAccent ? Colors.black : Colors.white;

    return ClipRRect(
      borderRadius: BorderRadius.circular(tokens.heroRadius),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: platform.surface),
            if (imgUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: imgUrl,
                fit: BoxFit.cover,
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: const [0.0, 0.58, 1.0],
                  colors: [
                    platform.background.withValues(alpha: 0.92),
                    platform.background.withValues(alpha: 0.50),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.32, 1.0],
                  colors: [
                    Colors.transparent,
                    platform.background.withValues(alpha: 0.97),
                  ],
                ),
              ),
            ),
            Positioned(
              left: compact ? 16 : 32,
              right: compact ? 16 : 220,
              bottom: compact ? 22 : 34,
              child: Column(
                crossAxisAlignment: isNetflixCentered
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tokens.eyebrow,
                    style: TextStyle(
                      color: platform.color,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    textAlign:
                        isNetflixCentered ? TextAlign.center : TextAlign.start,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 26 : 40,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                      height: 1.06,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (item.voteAverage != null)
                        '★ ${item.voteAverage!.toStringAsFixed(1)}',
                      if (item.year.isNotEmpty) item.year,
                      ...item.genres.take(3),
                    ].join('  ·  '),
                    textAlign:
                        isNetflixCentered ? TextAlign.center : TextAlign.start,
                    style: TextStyle(
                      color: platform.mutedText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (!compact && item.overview.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      item.overview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFD1D5DB),
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: isNetflixCentered
                        ? WrapAlignment.center
                        : WrapAlignment.start,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      TvFocusable(
                        borderRadius: tokens.buttonRadius,
                        focusBorderColor: Colors.white,
                        onTap: onPlay,
                        builder: (_, __, ___) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 12),
                          decoration: BoxDecoration(
                            color: platform.id == 'netflix'
                                ? Colors.white
                                : platform.color,
                            borderRadius:
                                BorderRadius.circular(tokens.buttonRadius),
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
                              const SizedBox(width: 5),
                              Text(
                                tokens.primaryAction,
                                style: TextStyle(
                                  color: platform.id == 'netflix'
                                      ? Colors.black
                                      : onAccentFg,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TvFocusable(
                        borderRadius: tokens.buttonRadius,
                        focusBorderColor: platform.color,
                        onTap: onMoreInfo,
                        builder: (_, focused, hovered) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                          decoration: BoxDecoration(
                            color: hovered || focused
                                ? const Color(0x36FFFFFF)
                                : const Color(0x22FFFFFF),
                            borderRadius:
                                BorderRadius.circular(tokens.buttonRadius),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  color: Colors.white, size: 19),
                              SizedBox(width: 6),
                              Text(
                                'More Info',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TvFocusable(
                        borderRadius: tokens.buttonRadius,
                        focusBorderColor: platform.color,
                        onTap: onToggleSave,
                        builder: (_, __, ___) => Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: saved
                                ? platform.color.withValues(alpha: 0.28)
                                : const Color(0x22FFFFFF),
                            borderRadius:
                                BorderRadius.circular(tokens.buttonRadius),
                            border: Border.all(
                              color: saved
                                  ? platform.color
                                  : const Color(0x2EFFFFFF),
                            ),
                          ),
                          child: Icon(
                            saved ? Icons.check_rounded : Icons.add_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (slideCount > 1)
              Positioned(
                right: 18,
                bottom: 16,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(slideCount, (i) {
                    final active = i == slideIndex;
                    return GestureDetector(
                      onTap: () => onSelectSlide(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.only(left: 5),
                        width: active ? 22 : 7,
                        height: 6,
                        decoration: BoxDecoration(
                          color: active
                              ? platform.color
                              : const Color(0x66FFFFFF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Zee5SplitHero extends StatelessWidget {
  final CatalogItem hero;
  final List<CatalogItem> queue;
  final OttPlatform platform;
  final double height;
  final void Function(CatalogItem) onPlay;
  final void Function(CatalogItem) onDetails;

  const _Zee5SplitHero({
    required this.hero,
    required this.queue,
    required this.platform,
    required this.height,
    required this.onPlay,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    final wide = Responsive.isWideRail(context);
    final tokens = OttPlatforms.tokensFor(platform);
    final mainCard = _OttHeroCard(
      item: hero,
      platform: platform,
      tokens: tokens,
      height: height,
      saved: context.select<AppProvider, bool>((a) => a.isSaved(hero)),
      slideIndex: 0,
      slideCount: 1,
      onSelectSlide: (_) {},
      onPlay: () => onPlay(hero),
      onMoreInfo: () => onDetails(hero),
      onToggleSave: () => context.read<AppProvider>().toggleSaved(hero),
    );

    if (!wide || queue.isEmpty) return mainCard;

    return SizedBox(
      height: height,
      child: Row(
        children: [
          Expanded(flex: 7, child: mainCard),
          const SizedBox(width: 14),
          Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: platform.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: platform.color.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TRENDING QUICK QUEUE',
                    style: TextStyle(
                      color: platform.color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      itemCount: queue.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final item = queue[idx];
                        final thumb = CatalogHelpers.imageUrl(
                          item.backdropPath.isNotEmpty
                              ? item.backdropPath
                              : item.posterPath,
                          width: 300,
                        );
                        return TvFocusable(
                          borderRadius: 10,
                          focusBorderColor: platform.color,
                          onTap: () => onDetails(item),
                          builder: (_, focused, hovered) => Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: hovered || focused
                                  ? const Color(0x1EFFFFFF)
                                  : const Color(0x0AFFFFFF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 78,
                                    height: 52,
                                    child: thumb.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: thumb,
                                            fit: BoxFit.cover,
                                          )
                                        : Container(color: platform.background),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.year,
                                        style: TextStyle(
                                          color: platform.mutedText,
                                          fontSize: 11,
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Zee5LanguageCards extends StatelessWidget {
  final double padX;
  final String activeCode;
  final bool loading;
  final void Function(String code) onPick;

  const _Zee5LanguageCards({
    required this.padX,
    required this.activeCode,
    required this.loading,
    required this.onPick,
  });

  static const _cards = [
    ('all', 'All', 'ALL', Color(0xFF7C3AED)),
    ('hi', 'हिन्दी', 'Hindi', Color(0xFF9333EA)),
    ('ta', 'தமிழ்', 'Tamil', Color(0xFFEC4899)),
    ('te', 'తెలుగు', 'Telugu', Color(0xFF2563EB)),
    ('mr', 'मराठी', 'Marathi', Color(0xFFD97706)),
    ('bn', 'বাংলা', 'Bengali', Color(0xFF059669)),
    ('kn', 'ಕನ್ನಡ', 'Kannada', Color(0xFFDC2626)),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padX),
            child: Row(
              children: [
                const Text(
                  'Watch in Your Language',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (loading) ...[
                  const SizedBox(width: 10),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFA26BFF),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: padX),
              itemCount: _cards.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, idx) {
                final (code, native, label, col) = _cards[idx];
                final active = activeCode == code;
                return TvFocusable(
                  borderRadius: 12,
                  focusBorderColor: const Color(0xFFA26BFF),
                  onTap: () => onPick(code),
                  builder: (_, focused, hovered) => Container(
                    width: 112,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          col.withValues(alpha: active ? 0.85 : 0.34),
                          col.withValues(alpha: active ? 0.55 : 0.14),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active ? Colors.white : col.withValues(alpha: 0.5),
                        width: active ? 1.6 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          native,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          label,
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandHubStrip extends StatelessWidget {
  final double padX;
  final Color accent;
  final List<(String, Color)> hubs;
  final void Function(String name) onPick;

  const _BrandHubStrip({
    required this.padX,
    required this.accent,
    required this.hubs,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: SizedBox(
        height: 60,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: padX),
          itemCount: hubs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, idx) {
            final (name, col) = hubs[idx];
            return TvFocusable(
              borderRadius: 12,
              focusBorderColor: accent,
              onTap: () => onPick(name),
              builder: (_, focused, hovered) => Container(
                width: 138,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      col.withValues(alpha: hovered || focused ? 0.65 : 0.42),
                      const Color(0xFF0E1220),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hovered || focused
                        ? Colors.white
                        : col.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
