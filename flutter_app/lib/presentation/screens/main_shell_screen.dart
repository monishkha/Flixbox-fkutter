import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../providers/app_provider.dart';
import '../providers/home_provider.dart';
import '../providers/ott_platform_provider.dart';
import '../widgets/ott_rail.dart';
import '../widgets/ott_splash_overlay.dart';
import 'explore_all_screen.dart';
import 'flixbox_home_screen.dart';
import 'live_tv_screen.dart';
import 'movie_detail_screen.dart';
import 'ott_platform_screen.dart';
import 'search_screen.dart';
import 'video_player_screen.dart';

/// Top-level responsive application shell matching App.tsx:
/// - Vertical 74px OttRail on Desktop / Web / Android TV (>= 1024px)
/// - Horizontal top OttRail on Mobile / Tablet (< 1024px)
/// - Switches smoothly between FlixBoxHomeScreen, OttPlatformScreen, and LiveTvScreen
/// - Displays authentic OTT launch & switch splash overlay.
class MainShellScreen extends StatelessWidget {
  const MainShellScreen({super.key});

  List<CatalogItem> _currentPool(BuildContext context, OttPlatform platform) {
    if (platform.id == 'desiflix') {
      return context.read<HomeProvider>().allItems;
    }
    final ottItems = context.read<OttPlatformProvider>().allCombined;
    if (ottItems.isNotEmpty) return ottItems;
    return context.read<HomeProvider>().allItems;
  }

  void _openDetail(
    BuildContext context,
    CatalogItem item,
    OttPlatform platform,
  ) {
    if (item.type == 'live') {
      _openPlayer(context, item, platform);
      return;
    }
    final pool = _currentPool(context, platform);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MovieDetailScreen(
          item: item,
          platform: platform,
          catalogPool: pool,
          onPlay: (
            target, {
            int? season,
            int? episode,
            int resumeMs = 0,
            List<SeriesEpisode> episodes = const [],
          }) {
            _openPlayer(
              context,
              target,
              platform,
              season: season,
              episode: episode,
              resumeMs: resumeMs,
              episodes: episodes,
            );
          },
          onSelectRelated: (related) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => MovieDetailScreen(
                  item: related,
                  platform: platform,
                  catalogPool: pool,
                  onPlay: (
                    target, {
                    int? season,
                    int? episode,
                    int resumeMs = 0,
                    List<SeriesEpisode> episodes = const [],
                  }) {
                    _openPlayer(
                      context,
                      target,
                      platform,
                      season: season,
                      episode: episode,
                      resumeMs: resumeMs,
                      episodes: episodes,
                    );
                  },
                  onSelectRelated: (nextRel) =>
                      _openDetail(context, nextRel, platform),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openPlayer(
    BuildContext context,
    CatalogItem item,
    OttPlatform platform, {
    int? season,
    int? episode,
    int? resumeMs,
    List<SeriesEpisode> episodes = const [],
  }) {
    final app = context.read<AppProvider>();
    final resume = app.findResumeEntry(item);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => VideoPlayerScreen(
          item: item,
          platform: platform,
          initialSeason: season ?? resume?.season,
          initialEpisode: episode ?? resume?.episode,
          initialResumeMs: resumeMs ?? resume?.positionMs ?? 0,
          initialEpisodes: episodes,
        ),
      ),
    );
  }

  void _openSearch(BuildContext context, OttPlatform platform) {
    final pool = _currentPool(context, platform);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchScreen(
          platform: platform,
          localPool: pool,
          onSelectItem: (item) => _openDetail(context, item, platform),
        ),
      ),
    );
  }

  void _openExploreAll(
    BuildContext context,
    String title,
    List<CatalogItem> items,
    OttPlatform platform,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExploreAllScreen(
          title: title,
          items: items,
          platform: platform,
          onSelectItem: (item) => _openDetail(context, item, platform),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final platform = app.activePlatform;
    final wideRail = Responsive.isWideRail(context);

    Widget activeView;
    if (platform.id == 'desiflix') {
      activeView = FlixBoxHomeScreen(
        platform: platform,
        onSelectItem: (item) => _openDetail(context, item, platform),
        onPlayItem: (item) => _openPlayer(context, item, platform),
        onOpenSearch: () => _openSearch(context, platform),
        onExploreAll: (title, items) =>
            _openExploreAll(context, title, items, platform),
      );
    } else if (platform.isLive) {
      activeView = LiveTvScreen(
        platform: platform,
        onPlayChannel: (ch) =>
            _openPlayer(context, ch.toCatalogItem(), platform),
      );
    } else {
      activeView = OttPlatformScreen(
        key: ValueKey(platform.id),
        platform: platform,
        onSelectItem: (item) => _openDetail(context, item, platform),
        onPlayItem: (item) => _openPlayer(context, item, platform),
        onOpenSearch: () => _openSearch(context, platform),
        onExploreAll: (title, items) =>
            _openExploreAll(context, title, items, platform),
      );
    }

    return Scaffold(
      backgroundColor: platform.background,
      body: Stack(
        children: [
          if (wideRail)
            Row(
              children: [
                const OttRail(vertical: true),
                Expanded(child: activeView),
              ],
            )
          else
            Column(
              children: [
                const OttRail(vertical: false),
                Expanded(child: activeView),
              ],
            ),
          if (app.splashPlatform != null)
            Positioned.fill(
              child: OttSplashOverlay(
                key: ValueKey(
                  '${app.splashPlatform!.id}:${app.isAppLaunchSplash}',
                ),
                platform: app.splashPlatform!,
                isAppLaunch: app.isAppLaunchSplash,
                onComplete: app.dismissSplash,
              ),
            ),
        ],
      ),
    );
  }
}
