import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../providers/app_provider.dart';
import '../providers/home_provider.dart';
import '../widgets/ott_brand_mark.dart';
import '../widgets/ott_shimmer.dart';
import '../widgets/shelf_row.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 FlixBox unified home screen matching NexaMovixHome.tsx.
/// Zero setState — all filter, hero carousel, and shelf state lives in HomeProvider & AppProvider.
class FlixBoxHomeScreen extends StatefulWidget {
  final OttPlatform platform;
  final void Function(CatalogItem item) onSelectItem;
  final void Function(CatalogItem item) onPlayItem;
  final VoidCallback onOpenSearch;
  final void Function(String title, List<CatalogItem> items) onExploreAll;

  const FlixBoxHomeScreen({
    super.key,
    required this.platform,
    required this.onSelectItem,
    required this.onPlayItem,
    required this.onOpenSearch,
    required this.onExploreAll,
  });

  @override
  State<FlixBoxHomeScreen> createState() => _FlixBoxHomeScreenState();
}

class _FlixBoxHomeScreenState extends State<FlixBoxHomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final world = context.read<AppProvider>().worldRegion;
      context.read<HomeProvider>().ensureLoaded(world);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final home = context.watch<HomeProvider>();

    // Reload cleanly if region toggled
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) home.ensureLoaded(app.worldRegion);
    });

    final padX = Responsive.horizontalPadding(context);
    final heroH = Responsive.heroHeight(context, platformId: 'desiflix');
    final slides = home.heroSlides;
    final currentHero =
        slides.isNotEmpty ? slides[home.heroIndex % slides.length] : null;
    final shelves = home.shelves;
    final cwEntries = app.continueWatching;
    final cwProgress = <String, double>{
      for (final e in cwEntries)
        e.id: e.durationMs > 0 ? (e.positionMs / e.durationMs) : 0,
    };

    return Container(
      color: AppTheme.bgDark,
      child: RefreshIndicator(
        color: widget.platform.color,
        backgroundColor: AppTheme.surface,
        onRefresh: () =>
            home.loadCatalog(worldRegion: app.worldRegion, force: true),
        child: CustomScrollView(
          slivers: [
            // Sticky Header matching NexaMovixHome
            SliverAppBar(
              pinned: true,
              elevation: 0,
              toolbarHeight: 62,
              backgroundColor: AppTheme.headerBg,
              surfaceTintColor: Colors.transparent,
              automaticallyImplyLeading: false,
              titleSpacing: padX,
              title: Row(
                children: [
                  const OttBrandMark(
                    platformId: 'desiflix',
                    wordmark: true,
                    size: 22,
                  ),
                  if (!Responsive.isCompact(context)) ...[
                    const SizedBox(width: 24),
                    _TopTabButton(
                      label: 'New Releases',
                      active: home.topTab == HomeTopTab.newReleases,
                      onTap: () => home.setTopTab(HomeTopTab.newReleases),
                    ),
                    _TopTabButton(
                      label: 'Bollywood',
                      active: home.topTab == HomeTopTab.bollywood,
                      onTap: () => home.setTopTab(HomeTopTab.bollywood),
                    ),
                    _TopTabButton(
                      label: 'Hollywood',
                      active: home.topTab == HomeTopTab.hollywood,
                      onTap: () => home.setTopTab(HomeTopTab.hollywood),
                    ),
                    _TopTabButton(
                      label: 'TV Shows',
                      active: home.topTab == HomeTopTab.tvShows,
                      onTap: () => home.setTopTab(HomeTopTab.tvShows),
                    ),
                  ],
                  const Spacer(),
                  // India / World pill toggle
                  TvFocusable(
                    borderRadius: 20,
                    focusBorderColor: widget.platform.color,
                    onTap: () async {
                      await app.toggleWorldRegion();
                      if (context.mounted) {
                        home.loadCatalog(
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
                              ? widget.platform.color
                              : const Color(0x24FFFFFF),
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
                            color: widget.platform.color,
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
                  // Search button
                  TvFocusable(
                    borderRadius: 12,
                    focusBorderColor: widget.platform.color,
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
                  const SizedBox(width: 8),
                  // Profile / Watchlist sheet trigger
                  TvFocusable(
                    borderRadius: 12,
                    focusBorderColor: widget.platform.color,
                    onTap: () => _showProfileSheet(context, app, home),
                    builder: (_, focused, hovered) => Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFFC46BFF)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.person_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),

            if (home.loading && home.allItems.isEmpty)
              SliverToBoxAdapter(
                child: OttHomeShimmer(
                  platformId: 'desiflix',
                  heroHeight: heroH,
                ),
              )
            else ...[
              // Mobile top tabs strip
              if (Responsive.isCompact(context))
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: padX, vertical: 4),
                      children: [
                        _TopTabButton(
                          label: 'New Releases',
                          active: home.topTab == HomeTopTab.newReleases,
                          onTap: () => home.setTopTab(HomeTopTab.newReleases),
                        ),
                        _TopTabButton(
                          label: 'Bollywood',
                          active: home.topTab == HomeTopTab.bollywood,
                          onTap: () => home.setTopTab(HomeTopTab.bollywood),
                        ),
                        _TopTabButton(
                          label: 'Hollywood',
                          active: home.topTab == HomeTopTab.hollywood,
                          onTap: () => home.setTopTab(HomeTopTab.hollywood),
                        ),
                        _TopTabButton(
                          label: 'TV Shows',
                          active: home.topTab == HomeTopTab.tvShows,
                          onTap: () => home.setTopTab(HomeTopTab.tvShows),
                        ),
                      ],
                    ),
                  ),
                ),

              // Hero Banner Carousel
              if (currentHero != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(padX, 12, padX, 18),
                    child: _FlixBoxHeroBanner(
                      item: currentHero,
                      platform: widget.platform,
                      height: heroH,
                      slideIndex: home.heroIndex % slides.length,
                      slideCount: slides.length,
                      saved: app.isSaved(currentHero),
                      onSelectSlide: home.setHeroIndex,
                      onPlay: () => widget.onPlayItem(currentHero),
                      onMoreInfo: () => widget.onSelectItem(currentHero),
                      onToggleSave: () => app.toggleSaved(currentHero),
                    ),
                  ),
                ),

              // Industry & Format + Genre Filter Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(padX, 0, padX, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Industry & Format Row
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _FilterChipPill(
                            label: 'All Cinema',
                            active: home.industry == HomeIndustry.all,
                            color: widget.platform.color,
                            onTap: () => home.setIndustry(HomeIndustry.all),
                          ),
                          _FilterChipPill(
                            label: 'Bollywood',
                            active: home.industry == HomeIndustry.bollywood,
                            color: widget.platform.color,
                            onTap: () => home.setIndustry(HomeIndustry.bollywood),
                          ),
                          _FilterChipPill(
                            label: 'Hollywood',
                            active: home.industry == HomeIndustry.hollywood,
                            color: widget.platform.color,
                            onTap: () => home.setIndustry(HomeIndustry.hollywood),
                          ),
                          _FilterChipPill(
                            label: 'South / Tollywood',
                            active: home.industry == HomeIndustry.tollywood,
                            color: widget.platform.color,
                            onTap: () => home.setIndustry(HomeIndustry.tollywood),
                          ),
                          const SizedBox(width: 6),
                          _FilterChipPill(
                            label: 'Movies',
                            active: home.typeFilter == HomeTypeFilter.movie,
                            color: const Color(0xFFC46BFF),
                            onTap: () => home.setTypeFilter(
                              home.typeFilter == HomeTypeFilter.movie
                                  ? HomeTypeFilter.all
                                  : HomeTypeFilter.movie,
                            ),
                          ),
                          _FilterChipPill(
                            label: 'Series',
                            active: home.typeFilter == HomeTypeFilter.series,
                            color: const Color(0xFFC46BFF),
                            onTap: () => home.setTypeFilter(
                              home.typeFilter == HomeTypeFilter.series
                                  ? HomeTypeFilter.all
                                  : HomeTypeFilter.series,
                            ),
                          ),
                          Text(
                            '${home.filteredItems.length} titles',
                            style: const TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Genre horizontal pills
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: HomeProvider.genres.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final g = HomeProvider.genres[idx];
                            return _FilterChipPill(
                              label: g,
                              active: home.genreFilter == g,
                              color: widget.platform.color,
                              compact: true,
                              onTap: () => home.setGenreFilter(g),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Continue Watching Shelf
              if (cwEntries.isNotEmpty)
                SliverToBoxAdapter(
                  child: ShelfRow(
                    title: 'Continue Watching',
                    eyebrow: 'PICK UP WHERE YOU LEFT OFF',
                    items: cwEntries.map((e) => e.item).toList(),
                    platform: widget.platform,
                    variant: 'landscape',
                    progressById: cwProgress,
                    onSelectItem: widget.onPlayItem,
                  ),
                ),

              // Deduplicated Catalog Shelves
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    ShelfRow(
                      title: 'New Releases',
                      eyebrow: 'FRESH ON FLIXBOX',
                      items: shelves.newReleases,
                      platform: widget.platform,
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'New Releases',
                        shelves.newReleases,
                      ),
                    ),
                    ShelfRow(
                      title: 'Top 10 Trending Now',
                      eyebrow: 'MOST WATCHED',
                      items: shelves.trending.take(10).toList(),
                      platform: widget.platform,
                      ranked: true,
                      variant: 'tall',
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'Trending Now',
                        shelves.trending,
                      ),
                    ),
                    ShelfRow(
                      title: 'Indian Blockbusters & Originals',
                      eyebrow: 'HINDI · TAMIL · TELUGU · MALAYALAM',
                      items: shelves.indianPicks,
                      platform: widget.platform,
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'Indian Blockbusters',
                        shelves.indianPicks,
                      ),
                    ),
                    ShelfRow(
                      title: 'Popular Movies',
                      items: shelves.movies,
                      platform: widget.platform,
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'Popular Movies',
                        shelves.movies,
                      ),
                    ),
                    ShelfRow(
                      title: 'Binge-Worthy Web Series',
                      items: shelves.series,
                      platform: widget.platform,
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'Web Series',
                        shelves.series,
                      ),
                    ),
                    ShelfRow(
                      title: 'Recently Added',
                      items: shelves.recentlyAdded,
                      platform: widget.platform,
                      variant: 'landscape',
                      onSelectItem: widget.onSelectItem,
                      onSeeAll: () => widget.onExploreAll(
                        'Recently Added',
                        shelves.recentlyAdded,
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

  void _showProfileSheet(
    BuildContext context,
    AppProvider app,
    HomeProvider home,
  ) {
    final savedItems = home.allItems
        .where((i) => app.isSaved(i))
        .toList();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/icon/flixbox_icon.png',
                      width: 46,
                      height: 46,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'FlixBox Profile',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Unified OTT Streaming Hub',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      label: 'Saved Watchlist',
                      value: '${app.savedIds.length}',
                      color: const Color(0xFF8B5CF6),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatCard(
                      label: 'Continue Watching',
                      value: '${app.continueWatching.length}',
                      color: const Color(0xFF37E0C0),
                    ),
                  ),
                ],
              ),
              if (savedItems.isNotEmpty) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8B5CF6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onExploreAll('My Watchlist', savedItems);
                    },
                    icon: const Icon(Icons.bookmark_rounded, size: 18),
                    label: const Text(
                      'Open My Watchlist',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TopTabButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TopTabButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: TvFocusable(
        borderRadius: 10,
        focusBorderColor: AppTheme.accentPurple,
        onTap: onTap,
        builder: (_, focused, hovered) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.accentPurple.withValues(alpha: 0.22)
                : (hovered || focused
                    ? const Color(0x16FFFFFF)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
            border: active
                ? Border.all(color: AppTheme.accentPurple.withValues(alpha: 0.6))
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : AppTheme.textMuted,
              fontSize: 13,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  final String label;
  final bool active;
  final Color color;
  final bool compact;
  final VoidCallback onTap;

  const _FilterChipPill({
    required this.label,
    required this.active,
    required this.color,
    this.compact = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: 20,
      focusBorderColor: color,
      onTap: onTap,
      builder: (_, focused, hovered) => Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 13 : 14,
          vertical: compact ? 6 : 7.5,
        ),
        decoration: BoxDecoration(
          color: active
              ? color
              : (hovered || focused
                  ? const Color(0x22FFFFFF)
                  : const Color(0x12FFFFFF)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? color : const Color(0x1CFFFFFF),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 12 : 12.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _FlixBoxHeroBanner extends StatelessWidget {
  final CatalogItem item;
  final OttPlatform platform;
  final double height;
  final int slideIndex;
  final int slideCount;
  final bool saved;
  final void Function(int) onSelectSlide;
  final VoidCallback onPlay;
  final VoidCallback onMoreInfo;
  final VoidCallback onToggleSave;

  const _FlixBoxHeroBanner({
    required this.item,
    required this.platform,
    required this.height,
    required this.slideIndex,
    required this.slideCount,
    required this.saved,
    required this.onSelectSlide,
    required this.onPlay,
    required this.onMoreInfo,
    required this.onToggleSave,
  });

  @override
  Widget build(BuildContext context) {
    final bgUrl = CatalogHelpers.imageUrl(
      item.backdropPath.isNotEmpty ? item.backdropPath : item.posterPath,
      width: 1280,
    );
    final compact = Responsive.isCompact(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: AppTheme.surface),
            if (bgUrl.isNotEmpty)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                child: CachedNetworkImage(
                  key: ValueKey(bgUrl),
                  imageUrl: bgUrl,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: [0.0, 0.55, 1.0],
                  colors: [
                    Color(0xE807060F),
                    Color(0x8807060F),
                    Color(0x2207060F),
                  ],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.35, 1.0],
                  colors: [Colors.transparent, Color(0xF507060F)],
                ),
              ),
            ),
            Positioned(
              left: compact ? 16 : 32,
              right: compact ? 16 : 220,
              bottom: compact ? 22 : 34,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: platform.color.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: platform.color.withValues(alpha: 0.65),
                      ),
                    ),
                    child: Text(
                      'FEATURED ON FLIXBOX · ${item.isSeries ? 'SERIES' : 'MOVIE'}',
                      style: const TextStyle(
                        color: Color(0xFFE9D5FF),
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 24 : 38,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                      height: 1.08,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.voteAverage != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded,
                                size: 15, color: Color(0xFFFBBF24)),
                            const SizedBox(width: 3),
                            Text(
                              item.voteAverage!.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      if (item.year.isNotEmpty)
                        Text(
                          item.year,
                          style: const TextStyle(
                            color: Color(0xFFD1D5DB),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ...item.genres.take(3).map(
                            (g) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0x22FFFFFF),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                g,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                    ],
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
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      TvFocusable(
                        borderRadius: 12,
                        focusBorderColor: Colors.white,
                        onTap: onPlay,
                        builder: (_, focused, hovered) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF8B5CF6), Color(0xFFC46BFF)],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF8B5CF6)
                                    .withValues(alpha: 0.4),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.play_arrow_rounded,
                                  color: Colors.white, size: 22),
                              SizedBox(width: 6),
                              Text(
                                'Watch Now',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TvFocusable(
                        borderRadius: 12,
                        focusBorderColor: Colors.white,
                        onTap: onMoreInfo,
                        builder: (_, focused, hovered) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                          decoration: BoxDecoration(
                            color: hovered || focused
                                ? const Color(0x33FFFFFF)
                                : const Color(0x1EFFFFFF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0x2EFFFFFF)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  color: Colors.white, size: 19),
                              SizedBox(width: 6),
                              Text(
                                'Details',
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
                        borderRadius: 12,
                        focusBorderColor: platform.color,
                        onTap: onToggleSave,
                        builder: (_, focused, hovered) => Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: saved
                                ? platform.color.withValues(alpha: 0.28)
                                : const Color(0x1EFFFFFF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: saved
                                  ? platform.color
                                  : const Color(0x2EFFFFFF),
                            ),
                          ),
                          child: Icon(
                            saved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            color: Colors.white,
                            size: 20,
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

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFD1D5DB),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
