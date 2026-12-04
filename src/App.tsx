import { useCallback, useEffect, useRef, useState } from 'react';
import { ExploreAllModal } from './components/ExploreAllModal';
import { LiveTvView } from './components/LiveTvView';
import { MovieDetailModal } from './components/MovieDetailModal';
import { NexaMovixHome } from './components/NexaMovixHome';
import { OttPlatformHome } from './components/OttPlatformHome';
import { OttRail } from './components/OttRail';
import { OttSplashOverlay } from './components/OttSplashOverlay';
import { SearchModal } from './components/SearchModal';
import { VideoPlayerModal } from './components/VideoPlayerModal';
import { OTT_PLATFORMS, OttPlatform } from './constants/platforms';
import { setWorldRegionMode } from './services/api';
import {
  loadContinueWatching,
  loadSavedIds,
  loadWorldRegionPref,
  persistSavedIds,
  saveWorldRegionPref,
} from './services/storage';
import {
  CatalogItem,
  ContinueWatchingEntry,
  SeriesEpisode,
  getTmdbId,
  isSeriesItem,
  parseCatalogItem,
} from './types/catalog';

interface PlayerSession {
  title: string;
  item: CatalogItem;
  platformId: string;
  season?: number;
  episode?: number;
  seriesEpisodes: SeriesEpisode[];
  initialPositionMs: number;
  directUrl?: string;
  isLive?: boolean;
}

export default function App() {
  const [platform, setPlatform] = useState<OttPlatform>(OTT_PLATFORMS[0]);

  const [splashState, setSplashState] = useState<{
    platform: OttPlatform;
    isAppLaunch: boolean;
  } | null>({ platform: OTT_PLATFORMS[0], isAppLaunch: true });

  const [worldRegion, setWorldRegion] = useState<boolean>(() => {
    const initial = loadWorldRegionPref();
    setWorldRegionMode(initial);
    return initial;
  });

  const [savedIds, setSavedIds] = useState<Set<string>>(() => loadSavedIds());
  const [continueWatching, setContinueWatching] = useState<ContinueWatchingEntry[]>(
    () => loadContinueWatching(),
  );

  const [searchState, setSearchState] = useState<{
    open: boolean;
    catalog: CatalogItem[];
  }>({ open: false, catalog: [] });

  const [exploreState, setExploreState] = useState<{
    open: boolean;
    title: string;
    items: CatalogItem[];
  }>({ open: false, title: '', items: [] });

  const [detailState, setDetailState] = useState<{
    item: CatalogItem;
    resume?: ContinueWatchingEntry;
  } | null>(null);

  const [playerSession, setPlayerSession] = useState<PlayerSession | null>(null);
  const detailOpenRef = useRef(false);
  const playerOpenRef = useRef(false);
  const closingViaButtonRef = useRef(false);
  detailOpenRef.current = Boolean(detailState);
  playerOpenRef.current = Boolean(playerSession);

  const refreshContinueWatching = useCallback(() => {
    setContinueWatching(loadContinueWatching());
  }, []);

  useEffect(() => {
    setWorldRegionMode(worldRegion);
    saveWorldRegionPref(worldRegion);
  }, [worldRegion]);

  // Phone hardware Back / Browser Back stack synchronization
  useEffect(() => {
    const onPopState = (ev: PopStateEvent) => {
      if (closingViaButtonRef.current) {
        closingViaButtonRef.current = false;
        return;
      }
      const st = (ev.state as { modal?: string } | null)?.modal;
      if (playerOpenRef.current && st !== 'player') {
        refreshContinueWatching();
        setPlayerSession(null);
        return;
      }
      if (detailOpenRef.current && st !== 'detail' && st !== 'player') {
        setDetailState(null);
      }
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [refreshContinueWatching]);

  const handleSelectPlatform = useCallback(
    (next: OttPlatform) => {
      if (next.id === platform.id) return;
      setPlatform(next);
      setDetailState(null);
      setExploreState({ open: false, title: '', items: [] });
      setSearchState({ open: false, catalog: [] });
      if (next.id !== 'live_tv') {
        setSplashState({ platform: next, isAppLaunch: false });
      } else {
        setSplashState(null);
      }
    },
    [platform.id],
  );

  const handleToggleSaved = useCallback((item: CatalogItem) => {
    const tmdbId = getTmdbId(item);
    setSavedIds((prev) => {
      const next = new Set(prev);
      if (next.has(tmdbId) || next.has(item.id)) {
        next.delete(tmdbId);
        next.delete(item.id);
      } else {
        if (tmdbId) next.add(tmdbId);
        if (item.id) next.add(item.id);
      }
      persistSavedIds(next);
      return next;
    });
  }, []);

  const findResumeEntry = useCallback(
    (item: CatalogItem, platformId: string): ContinueWatchingEntry | undefined => {
      const tmdbId = getTmdbId(item);
      const series = isSeriesItem(item);
      return continueWatching.find(
        (c) =>
          c.platformId === platformId &&
          c.id === tmdbId &&
          isSeriesItem(parseCatalogItem(c.item)) === series,
      );
    },
    [continueWatching],
  );

  const openDetail = useCallback(
    (item: CatalogItem, explicitResume?: ContinueWatchingEntry) => {
      const resume = explicitResume ?? findResumeEntry(item, platform.id);
      if (!detailOpenRef.current) {
        try {
          window.history.pushState({ modal: 'detail' }, '');
        } catch {
          // ignore sandbox history restriction
        }
      }
      setDetailState({ item, resume });
    },
    [findResumeEntry, platform.id],
  );

  const openPlayer = useCallback((session: PlayerSession) => {
    if (!playerOpenRef.current) {
      try {
        window.history.pushState({ modal: 'player' }, '');
      } catch {
        // ignore sandbox history restriction
      }
    }
    setPlayerSession(session);
  }, []);

  const closeDetailUi = useCallback(() => {
    const currentModal = (window.history.state as { modal?: string } | null)?.modal;
    setDetailState(null);
    if (currentModal === 'detail') {
      closingViaButtonRef.current = true;
      window.history.back();
    }
  }, []);

  const closePlayerUi = useCallback(() => {
    const currentModal = (window.history.state as { modal?: string } | null)?.modal;
    refreshContinueWatching();
    setPlayerSession(null);
    if (currentModal === 'player') {
      closingViaButtonRef.current = true;
      window.history.back();
    }
  }, [refreshContinueWatching]);

  const isItemSaved = (item: CatalogItem) =>
    savedIds.has(getTmdbId(item)) || savedIds.has(item.id);

  const renderPlatformView = () => {
    if (platform.id === 'desiflix') {
      return (
        <NexaMovixHome
          platform={platform}
          worldRegion={worldRegion}
          continueWatching={continueWatching}
          savedIds={savedIds}
          onSelectPlatform={handleSelectPlatform}
          onOpenSearch={(catalog) => setSearchState({ open: true, catalog })}
          onOpenDetail={(item, resume) => openDetail(item, resume)}
          onResumeEntry={(entry, item) =>
            openPlayer({
              title: item.title,
              item,
              platformId: 'desiflix',
              season: isSeriesItem(item) ? (entry.season ?? 1) : entry.season,
              episode: isSeriesItem(item) ? (entry.episode ?? 1) : entry.episode,
              seriesEpisodes: [],
              initialPositionMs: entry.positionMs || 0,
            })
          }
          onExploreAll={(title, items) =>
            setExploreState({ open: true, title, items })
          }
          forceShimmer={false}
          suppressShimmer={Boolean(splashState)}
          reloadTrigger={0}
        />
      );
    }

    if (platform.id === 'live_tv') {
      return (
        <LiveTvView
          onPlayChannel={(ch, asItem) =>
            openPlayer({
              title: ch.name,
              item: asItem,
              platformId: 'live_tv',
              seriesEpisodes: [],
              initialPositionMs: 0,
              directUrl: ch.url,
              isLive: true,
            })
          }
          forceShimmer={false}
          reloadTrigger={0}
        />
      );
    }

    return (
      <OttPlatformHome
        platform={platform}
        worldRegion={worldRegion}
        onToggleWorldRegion={() => setWorldRegion((w) => !w)}
        continueWatching={continueWatching}
        savedIds={savedIds}
        onToggleSaved={handleToggleSaved}
        onOpenSearch={(catalog) => setSearchState({ open: true, catalog })}
        onOpenDetail={(item, resume) => openDetail(item, resume)}
        onResumeEntry={(entry, item) =>
          openPlayer({
            title: item.title,
            item,
            platformId: platform.id,
            season: isSeriesItem(item) ? (entry.season ?? 1) : entry.season,
            episode: isSeriesItem(item) ? (entry.episode ?? 1) : entry.episode,
            seriesEpisodes: [],
            initialPositionMs: entry.positionMs || 0,
          })
        }
        onExploreAll={(title, items) =>
          setExploreState({ open: true, title, items })
        }
        forceShimmer={false}
        suppressShimmer={Boolean(splashState)}
        reloadTrigger={0}
      />
    );
  };

  return (
    <div className="h-screen w-screen overflow-hidden bg-[#07060F] text-[#F5F6FA] flex flex-col lg:flex-row">
      {/* Desktop / TV Vertical OTT Rail */}
      <div className="hidden lg:flex h-full">
        <OttRail selected={platform} onSelected={handleSelectPlatform} vertical />
      </div>

      {/* Main Column */}
      <div className="flex-1 flex flex-col min-w-0 min-h-0 relative">
        {/* Mobile / Tablet Horizontal OTT Rail */}
        <div className="lg:hidden">
          <OttRail selected={platform} onSelected={handleSelectPlatform} />
        </div>

        {renderPlatformView()}
      </div>

      {/* Modals */}
      <SearchModal
        open={searchState.open}
        platform={platform}
        localCatalog={searchState.catalog}
        forceShimmer={false}
        onClose={() => setSearchState({ open: false, catalog: [] })}
        onSelectItem={(item) => openDetail(item)}
      />

      <ExploreAllModal
        open={exploreState.open}
        title={exploreState.title}
        items={exploreState.items}
        platformId={platform.id}
        accentColor={platform.color}
        forceShimmer={false}
        onClose={() => setExploreState({ open: false, title: '', items: [] })}
        onSelectItem={(item) => openDetail(item)}
      />

      {detailState && (
        <MovieDetailModal
          key={`${detailState.item.type}:${detailState.item.id}:${getTmdbId(detailState.item)}`}
          item={detailState.item}
          platform={platform}
          isSaved={isItemSaved(detailState.item)}
          resumeEntry={detailState.resume}
          forceShimmer={false}
          onToggleSaved={handleToggleSaved}
          onClose={closeDetailUi}
          onSelectRelated={(rel) => openDetail(rel)}
          onPlay={({
            item,
            season,
            episode,
            seriesEpisodes,
            initialPositionMs,
          }) =>
            openPlayer({
              title: item.title,
              item,
              platformId: platform.id,
              season,
              episode,
              seriesEpisodes,
              initialPositionMs,
            })
          }
        />
      )}

      {playerSession && (
        <VideoPlayerModal
          key={`${playerSession.item.type}:${playerSession.item.id}:${getTmdbId(playerSession.item)}:${playerSession.season ?? ''}:${playerSession.episode ?? ''}:${playerSession.directUrl ?? ''}`}
          title={playerSession.title}
          item={playerSession.item}
          platformId={playerSession.platformId}
          season={playerSession.season}
          episode={playerSession.episode}
          seriesEpisodes={playerSession.seriesEpisodes}
          initialPositionMs={playerSession.initialPositionMs}
          directUrl={playerSession.directUrl}
          isLive={playerSession.isLive}
          onProgressSaved={refreshContinueWatching}
          onClose={closePlayerUi}
          onPlayNextEpisode={(next) =>
            setPlayerSession((prev) =>
              prev
                ? {
                    ...prev,
                    title: prev.item.title,
                    season: next.season,
                    episode: next.episode,
                    initialPositionMs: 0,
                  }
                : null,
            )
          }
        />
      )}

      {splashState && (
        <OttSplashOverlay
          platform={splashState.platform}
          isAppLaunch={splashState.isAppLaunch}
          onDone={() => setSplashState(null)}
        />
      )}
    </div>
  );
}
