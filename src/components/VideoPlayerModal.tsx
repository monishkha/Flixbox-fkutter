import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import Hls from 'hls.js';
import {
  ArrowLeft,
  Captions,
  Check,
  Layers,
  Maximize2,
  MessageSquareText,
  Minimize2,
  Pause,
  PictureInPicture2,
  Play,
  RefreshCw,
  RotateCcw,
  RotateCw,
  Settings,
  Volume2,
  VolumeX,
  X,
} from 'lucide-react';
import { getOttShimmerVars, OTT_PLATFORMS } from '../constants/platforms';
import {
  buildStreamProxyUrl,
  fetchStreamInfo,
  isPlaybackFullyResolved,
  loadBackgroundPlaybackSources,
  loadSeriesDetail,
  normalizeLanguageDisplay,
  PlaybackCandidate,
  prefetchPlaybackCandidates,
  resolvePlaybackCandidates,
} from '../services/api';
import { loadContinueWatching, saveContinueWatching } from '../services/storage';
import {
  CatalogItem,
  getTmdbId,
  isSeriesItem,
  parseCatalogItem,
  SeriesEpisode,
} from '../types/catalog';

interface VideoPlayerModalProps {
  title: string;
  item: CatalogItem;
  platformId: string;
  season?: number;
  episode?: number;
  seriesEpisodes?: SeriesEpisode[];
  initialPositionMs?: number;
  directUrl?: string;
  isLive?: boolean;
  onProgressSaved?: () => void;
  onClose: () => void;
  onPlayNextEpisode?: (next: SeriesEpisode) => void;
}

type FitMode = 'contain' | 'cover' | 'fill';
type ActiveDrawer = 'none' | 'quality' | 'subtitles' | 'audio' | 'episodes';

interface QualityOption {
  index: number; // -1 = Auto
  label: string;
  height?: number;
}

interface TrackOption {
  index: number;
  label: string;
  lang?: string;
}

function cleanTrackLabel(
  rawName: string | undefined,
  rawLang: string | undefined,
  fallbackPrefix: string,
  index: number,
): string {
  const fromLang = rawLang ? normalizeLanguageDisplay(rawLang) : null;
  if (fromLang) return fromLang;
  const fromName = rawName ? normalizeLanguageDisplay(rawName) : null;
  if (fromName) return fromName;
  return `${fallbackPrefix} ${index + 1}`;
}

function formatTime(totalSec: number): string {
  if (!Number.isFinite(totalSec) || totalSec <= 0) return '00:00';
  const s = Math.floor(totalSec);
  const hrs = Math.floor(s / 3600);
  const mins = Math.floor((s % 3600) / 60);
  const secs = s % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return hrs > 0 ? `${hrs}:${pad(mins)}:${pad(secs)}` : `${pad(mins)}:${pad(secs)}`;
}

export const VideoPlayerModal: React.FC<VideoPlayerModalProps> = ({
  title,
  item,
  platformId,
  season,
  episode,
  seriesEpisodes = [],
  initialPositionMs = 0,
  directUrl,
  isLive = false,
  onProgressSaved,
  onClose,
  onPlayNextEpisode,
}) => {
  const platform =
    OTT_PLATFORMS.find((p) => p.id === platformId) ?? OTT_PLATFORMS[0];
  const shimmerVars = getOttShimmerVars(platformId);

  const containerRef = useRef<HTMLDivElement | null>(null);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const hlsRef = useRef<Hls | null>(null);
  const hideTimerRef = useRef<number | null>(null);
  const toastTimerRef = useRef<number | null>(null);
  const lastTapRef = useRef<{ time: number; side: 'left' | 'right' }>({
    time: 0,
    side: 'left',
  });

  const [episodes, setEpisodes] = useState<SeriesEpisode[]>(seriesEpisodes);
  const [selectedDrawerSeason, setSelectedDrawerSeason] = useState<number>(
    season ?? 1,
  );
  const [resolving, setResolving] = useState(!directUrl);
  const [buffering, setBuffering] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [playing, setPlaying] = useState(false);
  const [muted, setMuted] = useState(false);
  const [volume, setVolume] = useState(1);
  const [volumeOpen, setVolumeOpen] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const [bufferedPct, setBufferedPct] = useState(0);
  const [controlsVisible, setControlsVisible] = useState(true);
  const [isFullscreen, setIsFullscreen] = useState(false);
  const [fitMode, setFitMode] = useState<FitMode>('contain');
  const [activeDrawer, setActiveDrawer] = useState<ActiveDrawer>('none');
  const [toastMsg, setToastMsg] = useState<string | null>(null);
  const [playbackRate, setPlaybackRate] = useState(1);
  const playbackRateRef = useRef(1);
  playbackRateRef.current = playbackRate;
  const volumeRef = useRef(1);
  volumeRef.current = volume;
  const autoMutedByPolicyRef = useRef(false);
  const audioProbeFailTriggeredRef = useRef(false);

  // Quality, Audio & Subtitle Track States
  const [qualityOptions, setQualityOptions] = useState<QualityOption[]>([
    { index: -1, label: 'Auto' },
  ]);
  const [selectedQuality, setSelectedQuality] = useState<number>(-1);
  const [detectedResolution, setDetectedResolution] = useState<string>('');
  const [audioTracks, setAudioTracks] = useState<TrackOption[]>([
    { index: 0, label: 'Default Audio' },
  ]);
  const [selectedAudio, setSelectedAudio] = useState<number>(0);
  const [selectedAudioLang, setSelectedAudioLang] = useState<string>('');
  const [bgSourcesLoading, setBgSourcesLoading] = useState(false);
  const [subtitleTracks, setSubtitleTracks] = useState<TrackOption[]>([]);
  const [selectedSubtitle, setSelectedSubtitle] = useState<number>(-1); // -1 = Off
  const [subtitleSize, setSubtitleSize] = useState<'sm' | 'md' | 'lg'>('md');
  const [customVttUrl, setCustomVttUrl] = useState<string | null>(null);
  const [isPortraitViewport, setIsPortraitViewport] = useState(false);
  const [forceLandscape, setForceLandscape] = useState(true);
  const [candidates, setCandidates] = useState<PlaybackCandidate[]>([]);
  const [activeCandidateIdx, setActiveCandidateIdx] = useState(0);
  const candidatesRef = useRef<PlaybackCandidate[]>([]);
  const activeCandidateIdxRef = useRef(0);
  const stallTimerRef = useRef<number | null>(null);
  const midStallTimerRef = useRef<number | null>(null);
  const globalTimeoutRef = useRef<number | null>(null);
  const resolveAbortRef = useRef<AbortController | null>(null);
  const candidateStartedRef = useRef(false);
  const lastProgressSecRef = useRef(-1);
  const resumeTimeSecRef = useRef<number | null>(null);
  const unmountedRef = useRef(false);
  const nativeCleanupRef = useRef<(() => void) | null>(null);
  const bgResolvingRef = useRef(false);
  const bgLoadStartedRef = useRef(false);
  const pendingAutoAdvanceRef = useRef(false);
  const pendingAudioFixRef = useRef(false);
  const silentUrlsRef = useRef<Set<string>>(new Set());
  const triedEmbeddedAudioRef = useRef(false);
  const playedMsSinceAttachRef = useRef(0);
  const lastAudioTickMsRef = useRef(0);
  const playbackEpochRef = useRef(0);
  const attachSeqRef = useRef(0);
  const prefetchedNextRef = useRef<string | null>(null);
  const preferredAudioLangRef = useRef<string>('');
  preferredAudioLangRef.current = selectedAudioLang;
  const compatActiveRef = useRef(false);
  const compatOffsetSecRef = useRef(0);
  const compatDurationSecRef = useRef(0);
  const compatAudioIdxRef = useRef(0);
  const compatVTranscodeRef = useRef(false);
  const compatTriedVTranscodeRef = useRef(false);
  const scrubTimerRef = useRef<number | null>(null);
  const isScrubbingRef = useRef(false);
  const pendingScrubSecRef = useRef<number | null>(null);
  const bgStreamInfoAbortRef = useRef<AbortController | null>(null);
  const bgAutoFetchTimerRef = useRef<number | null>(null);

  const fallbackRuntimeSec = useMemo(() => {
    const raw = item.raw as Record<string, unknown> | undefined;
    const vals = [
      raw?.runtime,
      raw?.duration,
      raw?.runtime_minutes,
      raw?.runtimeMinutes,
    ];
    for (const v of vals) {
      if (typeof v === 'number' && Number.isFinite(v) && v > 0) {
        return v <= 420 ? v * 60 : v;
      }
      if (typeof v === 'string') {
        const n = Number(v.replace(/[^0-9.]/g, ''));
        if (Number.isFinite(n) && n > 0) {
          return n <= 420 ? n * 60 : n;
        }
      }
    }
    return 0;
  }, [item]);
  const fallbackRuntimeSecRef = useRef(0);
  fallbackRuntimeSecRef.current = fallbackRuntimeSec;

  const showToast = useCallback((msg: string) => {
    setToastMsg(msg);
    if (toastTimerRef.current) window.clearTimeout(toastTimerRef.current);
    toastTimerRef.current = window.setTimeout(() => setToastMsg(null), 1600);
  }, []);

  // Load embedded / series episodes automatically if missing so Next EP works always
  useEffect(() => {
    if (seriesEpisodes.length > 0) {
      setEpisodes(seriesEpisodes);
      return;
    }
    if (isSeriesItem(item)) {
      loadSeriesDetail(item)
        .then((res) => {
          if (res.episodes.length > 0) setEpisodes(res.episodes);
        })
        .catch(() => {});
    }
  }, [item, seriesEpisodes]);

  useEffect(() => {
    if (season !== undefined) setSelectedDrawerSeason(season);
  }, [season]);

  // Auto-enter fullscreen + landscape orientation right when playback starts
  useEffect(() => {
    const checkViewport = () => {
      setIsPortraitViewport(window.innerHeight > window.innerWidth);
    };
    checkViewport();
    window.addEventListener('resize', checkViewport);

    const enterLandscape = async () => {
      try {
        if (containerRef.current && !document.fullscreenElement) {
          await containerRef.current.requestFullscreen?.();
        }
      } catch {
        // Browser may require gesture on some environments; handled by CSS rotation fallback.
      }
      try {
        const ori = screen.orientation as unknown as {
          lock?: (mode: string) => Promise<void>;
        };
        await ori?.lock?.('landscape');
      } catch {
        // Orientation lock supported on mobile browsers / PWAs; portrait CSS stage handles the rest.
      }
    };
    void enterLandscape();

    return () => {
      window.removeEventListener('resize', checkViewport);
      try {
        const ori = screen.orientation as unknown as { unlock?: () => void };
        ori?.unlock?.();
      } catch {
        // ignore
      }
      if (document.fullscreenElement) {
        document.exitFullscreen?.().catch(() => {});
      }
    };
  }, []);

  const activeSeason = isSeriesItem(item) ? (season ?? 1) : season;
  const activeEpisode = isSeriesItem(item) ? (episode ?? 1) : episode;

  const currentEpisodeMeta = useMemo(() => {
    if (activeSeason === undefined || activeEpisode === undefined) return null;
    return (
      episodes.find(
        (e) => e.season === activeSeason && e.episode === activeEpisode,
      ) ?? null
    );
  }, [episodes, activeEpisode, activeSeason]);

  const nextEpisode = useMemo(() => {
    if (!isSeriesItem(item) || activeSeason === undefined || activeEpisode === undefined) {
      return null;
    }
    const sorted = [...episodes].sort((a, b) =>
      a.season !== b.season ? a.season - b.season : a.episode - b.episode,
    );
    if (sorted.length > 0) {
      const idx = sorted.findIndex(
        (e) => e.season === activeSeason && e.episode === activeEpisode,
      );
      if (idx >= 0 && idx + 1 < sorted.length) {
        return sorted[idx + 1];
      }
      if (idx === -1) {
        const after = sorted.find(
          (e) =>
            e.season > activeSeason ||
            (e.season === activeSeason && e.episode > activeEpisode),
        );
        if (after) return after;
      }
      const totalEps = Number(item.raw?.number_of_episodes ?? 0);
      if (
        Number.isFinite(totalEps) &&
        totalEps > activeEpisode &&
        sorted.length < totalEps
      ) {
        return {
          season: activeSeason,
          episode: activeEpisode + 1,
          title: `Episode ${activeEpisode + 1}`,
          overview: '',
          thumbnail: '',
        };
      }
      if (idx >= 0 && idx + 1 >= sorted.length) {
        return null;
      }
    }
    return {
      season: activeSeason,
      episode: activeEpisode + 1,
      title: `Episode ${activeEpisode + 1}`,
      overview: '',
      thumbnail: '',
    };
  }, [item, activeSeason, activeEpisode, episodes]);

  const seasonNumbers = useMemo(() => {
    const set = new Set(episodes.map((e) => e.season));
    return Array.from(set).sort((a, b) => a - b);
  }, [episodes]);

  const drawerEpisodes = useMemo(
    () =>
      episodes
        .filter((e) => e.season === selectedDrawerSeason)
        .sort((a, b) => a.episode - b.episode),
    [episodes, selectedDrawerSeason],
  );

  const persistProgress = useCallback(() => {
    if (isLive) return;
    const video = videoRef.current;
    if (!video) return;
    const effCurrent = compatActiveRef.current
      ? compatOffsetSecRef.current + (video.currentTime || 0)
      : video.currentTime || 0;
    const effDuration =
      compatActiveRef.current && compatDurationSecRef.current > 0
        ? compatDurationSecRef.current
        : video.duration || 0;
    const posMs = Math.floor(effCurrent * 1000);
    const durMs = Math.floor(effDuration * 1000);
    if (posMs <= 3000) return;
    const tmdbId = getTmdbId(item);
    const currentIsSeries = isSeriesItem(item);
    const existing = loadContinueWatching().filter(
      (c) =>
        !(
          c.platformId === platformId &&
          c.id === tmdbId &&
          isSeriesItem(parseCatalogItem(c.item)) === currentIsSeries
        ),
    );
    existing.unshift({
      id: tmdbId,
      platformId,
      positionMs: posMs,
      durationMs: Number.isFinite(durMs) ? durMs : 0,
      season: activeSeason,
      episode: activeEpisode,
      updatedAt: Date.now(),
      item,
    });
    saveContinueWatching(existing.slice(0, 20));
    onProgressSaved?.();
  }, [isLive, item, platformId, activeSeason, activeEpisode, onProgressSaved]);

  const clearGlobalTimeout = useCallback(() => {
    if (globalTimeoutRef.current) {
      window.clearTimeout(globalTimeoutRef.current);
      globalTimeoutRef.current = null;
    }
  }, []);

  const clearMidStallTimer = useCallback(() => {
    if (midStallTimerRef.current) {
      window.clearTimeout(midStallTimerRef.current);
      midStallTimerRef.current = null;
    }
  }, []);

  const cleanupHls = useCallback(() => {
    if (stallTimerRef.current) {
      window.clearTimeout(stallTimerRef.current);
      stallTimerRef.current = null;
    }
    if (bgAutoFetchTimerRef.current) {
      window.clearTimeout(bgAutoFetchTimerRef.current);
      bgAutoFetchTimerRef.current = null;
    }
    if (bgStreamInfoAbortRef.current) {
      bgStreamInfoAbortRef.current.abort();
      bgStreamInfoAbortRef.current = null;
    }
    clearMidStallTimer();
    if (nativeCleanupRef.current) {
      nativeCleanupRef.current();
      nativeCleanupRef.current = null;
    }
    if (hlsRef.current) {
      hlsRef.current.destroy();
      hlsRef.current = null;
    }
  }, [clearMidStallTimer]);

  const scheduleHide = useCallback(() => {
    if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
    setControlsVisible(true);
    hideTimerRef.current = window.setTimeout(() => {
      if (
        videoRef.current &&
        !videoRef.current.paused &&
        activeDrawer === 'none'
      ) {
        setControlsVisible(false);
        setVolumeOpen(false);
      }
    }, 3600);
  }, [activeDrawer]);

  const attachStreamRef = useRef<
    (
      idx: number,
      compatOverride?: {
        forceCompat?: boolean;
        startSec?: number;
        audioIdx?: number;
        vtranscode?: boolean;
        skipProbe?: boolean;
      },
    ) => void
  >(() => {});
  const triggerBgLoadRef = useRef<() => void>(() => {});

  const startGlobalTimeout = useCallback(
    (epoch: number) => {
      if (globalTimeoutRef.current) return;
      globalTimeoutRef.current = window.setTimeout(() => {
        globalTimeoutRef.current = null;
        if (unmountedRef.current || playbackEpochRef.current !== epoch) return;
        playbackEpochRef.current += 1;
        resolveAbortRef.current?.abort();
        resolveAbortRef.current = null;
        cleanupHls();
        const v = videoRef.current;
        if (v) {
          v.pause();
          v.removeAttribute('src');
          v.load();
        }
        bgResolvingRef.current = false;
        pendingAutoAdvanceRef.current = false;
        setBgSourcesLoading(false);
        setResolving(false);
        setBuffering(false);
        setPlaying(false);
        setError('Stream timed out while buffering. Please retry.');
      }, 65000);
    },
    [cleanupHls],
  );

  const tryNextCandidate = useCallback(
    (reason: string, skipDirectUrl?: string) => {
      if (unmountedRef.current) return;
      const list = candidatesRef.current;
      let nextIdx = activeCandidateIdxRef.current + 1;
      if (skipDirectUrl) {
        while (nextIdx < list.length && list[nextIdx]?.directUrl === skipDirectUrl) {
          nextIdx += 1;
        }
      }
      if (nextIdx < list.length) {
        attachStreamRef.current(nextIdx);
      } else if (bgResolvingRef.current && bgLoadStartedRef.current) {
        cleanupHls();
        pendingAutoAdvanceRef.current = true;
        setError(null);
        setBuffering(true);
      } else if (
        bgResolvingRef.current &&
        !bgLoadStartedRef.current &&
        !directUrl &&
        !isPlaybackFullyResolved(item, activeSeason, activeEpisode)
      ) {
        cleanupHls();
        pendingAutoAdvanceRef.current = true;
        setError(null);
        setBuffering(true);
        triggerBgLoadRef.current();
      } else {
        clearGlobalTimeout();
        cleanupHls();
        setBuffering(false);
        setError(reason || 'Unable to play this stream right now.');
      }
    },
    [activeEpisode, activeSeason, cleanupHls, clearGlobalTimeout, directUrl, item],
  );

  const attachCandidateAt = useCallback(
    (
      idx: number,
      compatOverride?: {
        forceCompat?: boolean;
        startSec?: number;
        audioIdx?: number;
        vtranscode?: boolean;
        skipProbe?: boolean;
      },
    ) => {
      const video = videoRef.current;
      const list = candidatesRef.current;
      const candidate = list[idx];
      if (!video || !candidate) return;

      const epochAtAttach = playbackEpochRef.current;
      const seqAtAttach = ++attachSeqRef.current;
      cleanupHls();
      startGlobalTimeout(epochAtAttach);
      candidateStartedRef.current = false;
      lastProgressSecRef.current = -1;
      playedMsSinceAttachRef.current = 0;
      lastAudioTickMsRef.current = 0;
      activeCandidateIdxRef.current = idx;
      setActiveCandidateIdx(idx);
      setError(null);
      setBuffering(true);
      setQualityOptions([{ index: -1, label: 'Auto' }]);
      setSelectedQuality(-1);
      if (!compatOverride?.skipProbe) {
        compatActiveRef.current = Boolean(candidate.isAudioFixed);
        compatOffsetSecRef.current = 0;
        compatDurationSecRef.current = 0;
        compatAudioIdxRef.current = 0;
        compatVTranscodeRef.current = false;
        compatTriedVTranscodeRef.current = false;
        setAudioTracks([{ index: 0, label: 'Default' }]);
        setSelectedAudio(0);
      }
      if (candidate.languages.length > 0) {
        const curLang = preferredAudioLangRef.current;
        const hasCur =
          curLang &&
          candidate.languages.some((l) => l.toLowerCase() === curLang.toLowerCase());
        if (!hasCur) {
          setSelectedAudioLang(candidate.languages[0]);
        }
      }
      setSubtitleTracks(
        (candidate.subtitles ?? []).map((s, sIdx) => ({
          index: sIdx,
          label: s.lang,
          lang: s.lang,
        })),
      );
      setSelectedSubtitle(-1);
      setDetectedResolution(candidate.label || candidate.quality || '');

      const rawUrl = candidate.url;
      const looksLikeHls =
        !compatOverride?.forceCompat &&
        (candidate.isHls ||
          rawUrl.toLowerCase().includes('.m3u8') ||
          rawUrl.toLowerCase().includes('mpegurl'));

      audioProbeFailTriggeredRef.current = false;

      const clearWatchdog = () => {
        if (stallTimerRef.current) {
          window.clearTimeout(stallTimerRef.current);
          stallTimerRef.current = null;
        }
      };

      const seekInitialIfNeeded = () => {
        if (compatActiveRef.current) return;
        const resumeAt = resumeTimeSecRef.current;
        if (resumeAt !== null && resumeAt > 1) {
          resumeTimeSecRef.current = null;
          if (!Number.isFinite(video.duration) || resumeAt < video.duration - 2) {
            video.currentTime = resumeAt;
            return;
          }
        }
        if (!isLive && initialPositionMs > 3000) {
          const targetSec = initialPositionMs / 1000;
          if (!Number.isFinite(video.duration) || targetSec < video.duration - 3) {
            video.currentTime = targetSec;
          }
        }
      };

      const startPlayback = () => {
        autoMutedByPolicyRef.current = false;
        video.muted = false;
        video.volume = volumeRef.current > 0 ? volumeRef.current : 1;
        setMuted(false);
        video.playbackRate = playbackRateRef.current;
        video.play().catch((err: unknown) => {
          const name =
            err && typeof err === 'object' && 'name' in err
              ? String((err as { name: string }).name)
              : '';
          if (name === 'NotAllowedError') {
            autoMutedByPolicyRef.current = true;
            video.muted = true;
            setMuted(true);
            video.play().catch(() => {});
          }
        });
      };

      const startWatchdog = (ms: number) => {
        clearWatchdog();
        stallTimerRef.current = window.setTimeout(() => {
          if (
            !candidateStartedRef.current &&
            !unmountedRef.current &&
            playbackEpochRef.current === epochAtAttach &&
            attachSeqRef.current === seqAtAttach
          ) {
            tryNextCandidate('Stream timed out while starting playback.');
          }
        }, ms);
      };

      if (looksLikeHls && Hls.isSupported()) {
        startWatchdog(18000);
        const hls = new Hls({
          enableWorker: true,
          lowLatencyMode: isLive,
          startLevel: -1,
          testBandwidth: false,
          startFragPrefetch: true,
          progressive: true,
          abrEwmaDefaultEstimate: 1_200_000,
          maxBufferLength: 30,
          maxMaxBufferLength: 60,
          maxBufferHole: 0.5,
          backBufferLength: 30,
          manifestLoadingTimeOut: 14000,
          manifestLoadingMaxRetry: 3,
          manifestLoadingRetryDelay: 400,
          levelLoadingTimeOut: 14000,
          levelLoadingMaxRetry: 3,
          levelLoadingRetryDelay: 400,
          fragLoadingTimeOut: 18000,
          fragLoadingMaxRetry: 3,
          fragLoadingRetryDelay: 400,
        });
        hlsRef.current = hls;
        hls.loadSource(rawUrl);
        hls.attachMedia(video);

        let recoveredMedia = false;

        hls.on(Hls.Events.MANIFEST_PARSED, (_evt, data) => {
          if (playbackEpochRef.current !== epochAtAttach) return;
          if (data.levels && data.levels.length > 0) {
            const levels: QualityOption[] = [{ index: -1, label: 'Auto' }];
            const seenHeights = new Set<number>();
            data.levels.forEach((lvl, lvlIdx) => {
              const h = lvl.height || 0;
              if (h > 0 && !seenHeights.has(h)) {
                seenHeights.add(h);
                const qText =
                  h >= 2160
                    ? '2160p (4K)'
                    : h >= 1440
                      ? '1440p'
                      : h >= 1080
                        ? '1080p'
                        : `${h}p`;
                levels.push({
                  index: lvlIdx,
                  height: h,
                  label: qText,
                });
              }
            });
            setQualityOptions(levels);
          }
          if (hls.audioTracks && hls.audioTracks.length > 0) {
            const mapped = hls.audioTracks.map((t, aIdx) => ({
              index: aIdx,
              label: cleanTrackLabel(t.name, t.lang, 'Audio', aIdx),
              lang: t.lang,
            }));
            setAudioTracks(mapped);
            const targetLang = preferredAudioLangRef.current || 'Hindi';
            const preferredIdx = mapped.findIndex((t) =>
              t.label.toLowerCase().includes(targetLang.toLowerCase()),
            );
            const chosenAudioIdx =
              preferredIdx >= 0
                ? preferredIdx
                : hls.audioTrack >= 0 && hls.audioTrack < mapped.length
                  ? hls.audioTrack
                  : 0;
            hls.audioTrack = chosenAudioIdx;
            setSelectedAudio(chosenAudioIdx);
          }
          if (hls.subtitleTracks && hls.subtitleTracks.length > 0) {
            setSubtitleTracks(
              hls.subtitleTracks.map((t, sIdx) => ({
                index: sIdx,
                label: cleanTrackLabel(t.name, t.lang, 'Subtitle', sIdx),
                lang: t.lang,
              })),
            );
          }
          seekInitialIfNeeded();
          startPlayback();
        });

        hls.on(Hls.Events.FRAG_BUFFERED, () => {
          if (playbackEpochRef.current !== epochAtAttach) return;
          if (video.paused && !unmountedRef.current) {
            startPlayback();
          }
        });

        hls.on(Hls.Events.AUDIO_TRACKS_UPDATED, () => {
          if (hls.audioTracks.length > 0) {
            const mapped = hls.audioTracks.map((t, aIdx) => ({
              index: aIdx,
              label: cleanTrackLabel(t.name, t.lang, 'Audio', aIdx),
              lang: t.lang,
            }));
            setAudioTracks(mapped);
            if (hls.audioTrack < 0 || hls.audioTrack >= mapped.length) {
              hls.audioTrack = 0;
              setSelectedAudio(0);
            }
          }
        });

        hls.on(Hls.Events.SUBTITLE_TRACKS_UPDATED, () => {
          if (hls.subtitleTracks.length > 0) {
            setSubtitleTracks(
              hls.subtitleTracks.map((t, sIdx) => ({
                index: sIdx,
                label: cleanTrackLabel(t.name, t.lang, 'Subtitle', sIdx),
                lang: t.lang,
              })),
            );
          }
        });

        hls.on(Hls.Events.ERROR, (_evt, data) => {
          if (!data.fatal || playbackEpochRef.current !== epochAtAttach) return;
          if (data.type === Hls.ErrorTypes.MEDIA_ERROR && !recoveredMedia) {
            recoveredMedia = true;
            hls.recoverMediaError();
            return;
          }
          clearWatchdog();
          tryNextCandidate('Stream quality unavailable.');
        });
        return;
      }

      const mountNativeSrc = (playUrl: string, isCompatMode: boolean, vtranscode: boolean) => {
        if (
          unmountedRef.current ||
          playbackEpochRef.current !== epochAtAttach ||
          attachSeqRef.current !== seqAtAttach
        ) {
          return;
        }
        compatActiveRef.current = isCompatMode;
        compatVTranscodeRef.current = vtranscode;
        startWatchdog(isCompatMode ? 24000 : 18000);

        video.preload = 'auto';
        video.src = playUrl;
        video.load();
        let startedNative = false;
        let tornDown = false;
        const onMeta = () => {
          if (tornDown || playbackEpochRef.current !== epochAtAttach) return;
          const vh = video.videoHeight;
          if (!isCompatMode && Number.isFinite(video.duration) && video.duration > 30) {
            compatDurationSecRef.current = video.duration;
            setDuration(video.duration);
          } else if (isCompatMode) {
            const lockedDur =
              compatDurationSecRef.current > 0
                ? compatDurationSecRef.current
                : fallbackRuntimeSecRef.current;
            if (lockedDur > 0) {
              setDuration(lockedDur);
            }
          }
          if (vh > 0) {
            const qText =
              vh >= 2160
                ? '2160p (4K)'
                : vh >= 1440
                  ? '1440p'
                  : vh >= 1080
                    ? '1080p'
                    : `${vh}p`;
            const langSuffix =
              candidate.languages.length > 0
                ? ` (${candidate.languages.join(', ')})`
                : '';
            if (!candidate.label || candidate.quality === 'Auto HD') {
              setDetectedResolution(`${qText}${langSuffix}`);
            }
            setQualityOptions([
              { index: -1, label: 'Auto' },
              { index: 0, label: qText, height: vh },
            ]);
          }
          if (!isCompatMode) {
            const natAudio = (
              video as HTMLVideoElement & {
                audioTracks?: ArrayLike<{
                  enabled: boolean;
                  label: string;
                  language: string;
                }>;
              }
            ).audioTracks;
            if (natAudio && natAudio.length > 0) {
              const parsedAudio: TrackOption[] = [];
              for (let i = 0; i < natAudio.length; i++) {
                const tr = natAudio[i];
                parsedAudio.push({
                  index: i,
                  label: cleanTrackLabel(tr.label, tr.language, 'Audio', i),
                  lang: tr.language,
                });
              }
              setAudioTracks(parsedAudio);
            }
          }
          if (video.textTracks && video.textTracks.length > 0) {
            const nativeSubs: TrackOption[] = [];
            for (let i = 0; i < video.textTracks.length; i++) {
              const tr = video.textTracks[i];
              nativeSubs.push({
                index: i,
                label: cleanTrackLabel(tr.label, tr.language, 'Subtitle', i),
                lang: tr.language,
              });
            }
            setSubtitleTracks(nativeSubs);
          }
          if (!startedNative) {
            startedNative = true;
            seekInitialIfNeeded();
            startPlayback();
          }
        };
        const onCanPlay = () => {
          if (tornDown || playbackEpochRef.current !== epochAtAttach) return;
          if (!startedNative) {
            startedNative = true;
            seekInitialIfNeeded();
            startPlayback();
          }
        };
        const onNativeErr = () => {
          if (tornDown || playbackEpochRef.current !== epochAtAttach) return;
          const errCode = video.error?.code;
          const prevCt = Number.isFinite(video.currentTime) ? video.currentTime : 0;
          const prevDur = Number.isFinite(video.duration) && video.duration > 30 ? video.duration : 0;
          detachNative();
          clearWatchdog();
          // Automatic browser compatibility fallback: if browser can't decode MKV/EAC3/HEVC, immediately remux/transcode the SAME working URL via server FFmpeg!
          if (!isCompatMode && (errCode === 3 || errCode === 4 || candidate.isMkv)) {
            if (compatDurationSecRef.current <= 0) {
              const knownDur = prevDur > 0 ? prevDur : fallbackRuntimeSecRef.current;
              if (knownDur > 0) compatDurationSecRef.current = knownDur;
            }
            if (compatDurationSecRef.current > 0) {
              setDuration(compatDurationSecRef.current);
            }
            const resumeStart =
              !isLive && prevCt > 3
                ? Math.floor(prevCt)
                : !isLive && initialPositionMs > 3000
                  ? Math.floor(initialPositionMs / 1000)
                  : 0;
            compatOffsetSecRef.current = resumeStart;
            setCurrentTime(resumeStart);
            const compatUrl = buildStreamProxyUrl(candidate.directUrl, candidate.headers, {
              compat: true,
              startSec: resumeStart,
              audioIdx: compatAudioIdxRef.current,
              vtranscode: false,
            });
            mountNativeSrc(compatUrl, true, false);
            return;
          }
          if (isCompatMode && !compatTriedVTranscodeRef.current) {
            compatTriedVTranscodeRef.current = true;
            const compatUrl = buildStreamProxyUrl(candidate.directUrl, candidate.headers, {
              compat: true,
              startSec: compatOffsetSecRef.current,
              audioIdx: compatAudioIdxRef.current,
              vtranscode: true,
            });
            mountNativeSrc(compatUrl, true, true);
            return;
          }
          tryNextCandidate('Browser could not decode this stream.');
        };
        const detachNative = () => {
          tornDown = true;
          video.removeEventListener('loadedmetadata', onMeta);
          video.removeEventListener('canplay', onCanPlay);
          video.removeEventListener('error', onNativeErr);
        };
        nativeCleanupRef.current = detachNative;
        video.addEventListener('loadedmetadata', onMeta, { once: true });
        video.addEventListener('canplay', onCanPlay, { once: true });
        video.addEventListener('error', onNativeErr, { once: true });
      };

      // Fast-path when explicitly invoked in compat mode (e.g., seek, audio track switch, or zero-audio recovery)
      if (compatOverride?.forceCompat) {
        const startSec = Math.max(0, Math.floor(compatOverride.startSec ?? 0));
        const audioIdx = compatOverride.audioIdx ?? compatAudioIdxRef.current;
        const vtranscode = compatOverride.vtranscode ?? compatVTranscodeRef.current;
        compatOffsetSecRef.current = startSec;
        compatAudioIdxRef.current = audioIdx;
        const lockedDur =
          compatDurationSecRef.current > 0
            ? compatDurationSecRef.current
            : fallbackRuntimeSecRef.current;
        if (lockedDur > 0) {
          compatDurationSecRef.current = lockedDur;
          setDuration(lockedDur);
        }
        setCurrentTime(startSec);
        const compatUrl = buildStreamProxyUrl(candidate.directUrl, candidate.headers, {
          compat: true,
          startSec,
          audioIdx,
          vtranscode,
        });
        mountNativeSrc(compatUrl, true, vtranscode);
        return;
      }

      if (candidate.isAudioFixed) {
        const lockedDur =
          compatDurationSecRef.current > 0
            ? compatDurationSecRef.current
            : fallbackRuntimeSecRef.current;
        if (lockedDur > 0) setDuration(lockedDur);
        mountNativeSrc(rawUrl, true, false);
        return;
      }

      // INSTANT START: Mount direct proxied stream immediately with ZERO pre-probe wait!
      // Browser parses MP4/MKV header in <1s and supports instant zero-copy HTTP Range seeking.
      mountNativeSrc(rawUrl, false, false);

      // Non-blocking background inspection ONLY for exact duration (if compat fallback is ever needed), multi-audio track labels, and silent-audio/HEVC auto-recovery
      if (!isLive && /^https?:\/\//i.test(candidate.directUrl)) {
        const infoAbort = new AbortController();
        bgStreamInfoAbortRef.current = infoAbort;
        void (async () => {
          const info = await fetchStreamInfo(
            candidate.directUrl,
            candidate.headers,
            infoAbort.signal,
          );
          if (
            !info ||
            infoAbort.signal.aborted ||
            unmountedRef.current ||
            playbackEpochRef.current !== epochAtAttach ||
            attachSeqRef.current !== seqAtAttach
          ) {
            return;
          }

          if (info.durationSec > 30) {
            compatDurationSecRef.current = info.durationSec;
            if (compatActiveRef.current || !(video.duration > 30)) {
              setDuration(info.durationSec);
            }
          }

          if (info.audioTracks.length > 0) {
            const mappedTracks: TrackOption[] = info.audioTracks.map((t, tIdx) => ({
              index: t.index,
              label: cleanTrackLabel(t.title, t.lang, 'Audio', tIdx),
              lang: t.lang || undefined,
            }));
            setAudioTracks(mappedTracks);
            const preferredLang = preferredAudioLangRef.current || 'Hindi';
            const prefTrack = mappedTracks.find((tr) =>
              tr.label.toLowerCase().includes(preferredLang.toLowerCase()),
            );
            const chosenAudio = prefTrack ? prefTrack.index : 0;
            compatAudioIdxRef.current = chosenAudio;
            setSelectedAudio(chosenAudio);
            if (prefTrack) {
              setSelectedAudioLang(prefTrack.label);
            }
          }

          // Only switch to server compat remux if native playback genuinely cannot decode video (HEVC) or decoded 0 audio bytes (EAC3/AC3/DTS)
          if (!compatActiveRef.current) {
            const decodedAudio = (
              video as HTMLVideoElement & { webkitAudioDecodedByteCount?: number }
            ).webkitAudioDecodedByteCount;
            const curPos = Number.isFinite(video.currentTime) ? video.currentTime : 0;

            if (info.needsVideoTranscode && video.videoWidth === 0) {
              compatTriedVTranscodeRef.current = true;
              const startSec =
                curPos > 1
                  ? Math.floor(curPos)
                  : initialPositionMs > 3000
                    ? Math.floor(initialPositionMs / 1000)
                    : 0;
              attachStreamRef.current(idx, {
                forceCompat: true,
                startSec,
                audioIdx: compatAudioIdxRef.current,
                vtranscode: true,
                skipProbe: true,
              });
              return;
            }

            if (
              info.needsRemux &&
              !info.needsVideoTranscode &&
              typeof decodedAudio === 'number' &&
              decodedAudio === 0 &&
              (curPos > 0.2 || video.readyState >= 2)
            ) {
              audioProbeFailTriggeredRef.current = true;
              const startSec =
                curPos > 1
                  ? Math.floor(curPos)
                  : initialPositionMs > 3000
                    ? Math.floor(initialPositionMs / 1000)
                    : 0;
              attachStreamRef.current(idx, {
                forceCompat: true,
                startSec,
                audioIdx: compatAudioIdxRef.current,
                vtranscode: false,
                skipProbe: true,
              });
            }
          }
        })();
      }
    },
    [cleanupHls, initialPositionMs, isLive, startGlobalTimeout, tryNextCandidate],
  );

  attachStreamRef.current = attachCandidateAt;

  const recoverAudioForActiveStream = useCallback(
    (ct: number, activeCand: PlaybackCandidate, allowWaitingForBg: boolean) => {
      const v = videoRef.current;
      if (!v || activeCand.isAudioFixed) return;
      silentUrlsRef.current.add(activeCand.directUrl);

      // 1. Try another embedded audio track inside the active HLS / native container first
      if (!triedEmbeddedAudioRef.current) {
        if (hlsRef.current && hlsRef.current.audioTracks && hlsRef.current.audioTracks.length > 1) {
          const curTrack = hlsRef.current.audioTrack;
          const nextTrack = (curTrack + 1) % hlsRef.current.audioTracks.length;
          triedEmbeddedAudioRef.current = true;
          hlsRef.current.audioTrack = nextTrack;
          setSelectedAudio(nextTrack);
          showToast('Switching audio track…');
          return;
        }
        const natAudio = (
          v as HTMLVideoElement & {
            audioTracks?: ArrayLike<{ enabled: boolean }>;
          }
        ).audioTracks;
        if (natAudio && natAudio.length > 1) {
          triedEmbeddedAudioRef.current = true;
          let curEnabled = 0;
          for (let i = 0; i < natAudio.length; i++) {
            if (natAudio[i].enabled) curEnabled = i;
          }
          const nextTrack = (curEnabled + 1) % natAudio.length;
          for (let i = 0; i < natAudio.length; i++) {
            natAudio[i].enabled = i === nextTrack;
          }
          setSelectedAudio(nextTrack);
          showToast('Switching audio track…');
          return;
        }
      }

      // 2. Guaranteed sound fallback: fix the current stream's audio in-place via AAC stereo remux
      // (or switch to a known-audible mirror ONLY when background sources aren't hijacking an active stream)
      const list = candidatesRef.current;
      const isValidAlt = (c: PlaybackCandidate, idx: number) =>
        idx !== activeCandidateIdxRef.current &&
        !c.isRelayFallback &&
        !c.isAudioFixed &&
        !silentUrlsRef.current.has(c.directUrl);

      let playableIdx = list.findIndex(
        (c, idx) => isValidAlt(c, idx) && !c.isMkv && !c.hasUnsupportedAudio,
      );
      if (playableIdx < 0) {
        playableIdx = list.findIndex(
          (c, idx) => isValidAlt(c, idx) && !c.hasUnsupportedAudio,
        );
      }

      if (playableIdx >= 0) {
        audioProbeFailTriggeredRef.current = true;
        pendingAudioFixRef.current = false;
        if (!isLive && ct > 1.5) {
          resumeTimeSecRef.current = ct;
        }
        showToast('Switching to stream with sound…');
        attachStreamRef.current(playableIdx);
        return;
      }

      // Apply live server-side AAC stereo audio remux on the active stream in-place while preserving full movie duration
      audioProbeFailTriggeredRef.current = true;
      pendingAudioFixRef.current = false;
      if (compatDurationSecRef.current <= 0) {
        const knownDur =
          Number.isFinite(v.duration) && v.duration > 30
            ? v.duration
            : fallbackRuntimeSecRef.current;
        if (knownDur > 0) compatDurationSecRef.current = knownDur;
      }
      const startSec = !isLive && ct > 2 ? Math.floor(ct) : 0;
      resumeTimeSecRef.current = null;
      showToast('Enabling sound compatibility…');
      attachCandidateAt(activeCandidateIdxRef.current, {
        forceCompat: true,
        startSec,
        audioIdx: compatAudioIdxRef.current,
        vtranscode: false,
        skipProbe: true,
      });
    },
    [attachCandidateAt, isLive, showToast],
  );

  const handleSourcesUpdate = useCallback(
    (epoch: number, fullList: PlaybackCandidate[], isFinal: boolean) => {
      if (unmountedRef.current || playbackEpochRef.current !== epoch) return;
      const prevList = candidatesRef.current;
      const prevUrls = new Set(prevList.map((c) => c.url));
      const prevActive = prevList[activeCandidateIdxRef.current];

      // Preserve any live audioFixed candidate appended locally
      const localAudioFixed = prevList.filter((c) => c.isAudioFixed);
      const mergedFull =
        localAudioFixed.length > 0 ? [...fullList, ...localAudioFixed] : fullList;

      candidatesRef.current = mergedFull;
      setCandidates(mergedFull);
      if (isFinal) {
        bgResolvingRef.current = false;
        setBgSourcesLoading(false);
      }

      // Only auto-advance from background sources if playback actually failed/halted and is waiting for a valid link
      if (pendingAutoAdvanceRef.current) {
        const firstUntriedIdx = mergedFull.findIndex(
          (c) => !prevUrls.has(c.url) && !c.isRelayFallback,
        );
        const fallbackUntried =
          firstUntriedIdx >= 0
            ? firstUntriedIdx
            : mergedFull.findIndex((c) => !prevUrls.has(c.url));
        if (fallbackUntried >= 0) {
          pendingAutoAdvanceRef.current = false;
          attachCandidateAt(fallbackUntried);
          return;
        }
        if (isFinal) {
          pendingAutoAdvanceRef.current = false;
          cleanupHls();
          setBuffering(false);
          setError('Unable to play this stream right now.');
          return;
        }
      }

      if (prevActive) {
        const remappedIdx = mergedFull.findIndex((c) => c.url === prevActive.url);
        if (remappedIdx >= 0 && remappedIdx !== activeCandidateIdxRef.current) {
          activeCandidateIdxRef.current = remappedIdx;
          setActiveCandidateIdx(remappedIdx);
        }
      }
    },
    [attachCandidateAt, cleanupHls],
  );

  const triggerBackgroundSourcesLoad = useCallback(() => {
    if (directUrl || bgLoadStartedRef.current) return;
    if (isPlaybackFullyResolved(item, activeSeason, activeEpisode)) {
      bgResolvingRef.current = false;
      setBgSourcesLoading(false);
      return;
    }
    bgLoadStartedRef.current = true;
    bgResolvingRef.current = true;
    setBgSourcesLoading(true);
    const epoch = playbackEpochRef.current;
    void loadBackgroundPlaybackSources(
      item,
      activeSeason,
      activeEpisode,
      (fullList, isFinal) => handleSourcesUpdate(epoch, fullList, isFinal),
    );
  }, [activeEpisode, activeSeason, directUrl, handleSourcesUpdate, item]);

  triggerBgLoadRef.current = triggerBackgroundSourcesLoad;

  const initPlayback = useCallback(async () => {
    const epoch = ++playbackEpochRef.current;
    resolveAbortRef.current?.abort();
    const controller = new AbortController();
    resolveAbortRef.current = controller;

    setError(null);
    clearGlobalTimeout();
    cleanupHls();
    candidateStartedRef.current = false;
    lastProgressSecRef.current = -1;
    pendingAutoAdvanceRef.current = false;
    pendingAudioFixRef.current = false;
    silentUrlsRef.current = new Set();
    triedEmbeddedAudioRef.current = false;
    bgLoadStartedRef.current = false;
    bgResolvingRef.current = false;
    prefetchedNextRef.current = null;
    setPlaying(false);
    setBuffering(false);
    setBgSourcesLoading(false);
    setCurrentTime(0);
    setDuration(0);
    setBufferedPct(0);
    setDetectedResolution('');
    setSelectedAudioLang('');
    candidatesRef.current = [];
    setCandidates([]);
    activeCandidateIdxRef.current = 0;
    setActiveCandidateIdx(0);

    const v = videoRef.current;
    if (v) {
      v.pause();
      v.removeAttribute('src');
      v.load();
    }

    startGlobalTimeout(epoch);

    if (directUrl) {
      setResolving(false);
      const isHttpInsecure =
        typeof window !== 'undefined' &&
        window.location.protocol === 'https:' &&
        directUrl.startsWith('http://');
      const isHls =
        isLive ||
        directUrl.toLowerCase().includes('.m3u8') ||
        directUrl.toLowerCase().includes('mpegurl');
      const proxyUrl = buildStreamProxyUrl(directUrl);
      const directCandidates: PlaybackCandidate[] = isHttpInsecure
        ? [
            {
              url: proxyUrl,
              directUrl,
              label: isLive ? 'Live HD' : 'Auto HD',
              quality: isLive ? 'Live HD' : 'Auto HD',
              languages: [],
              isHls,
              isRelayFallback: false,
            },
            {
              url: directUrl,
              directUrl,
              label: isLive ? 'Live HD' : 'Auto HD',
              quality: isLive ? 'Live HD' : 'Auto HD',
              languages: [],
              isHls,
              isRelayFallback: true,
            },
          ]
        : [
            {
              url: directUrl,
              directUrl,
              label: isLive ? 'Live HD' : 'Auto HD',
              quality: isLive ? 'Live HD' : 'Auto HD',
              languages: [],
              isHls,
              isRelayFallback: false,
            },
            {
              url: proxyUrl,
              directUrl,
              label: isLive ? 'Live HD' : 'Auto HD',
              quality: isLive ? 'Live HD' : 'Auto HD',
              languages: [],
              isHls,
              isRelayFallback: true,
            },
          ];
      candidatesRef.current = directCandidates;
      setCandidates(directCandidates);
      attachCandidateAt(0);
      return;
    }

    setResolving(true);
    try {
      const resolvedList = await resolvePlaybackCandidates(
        item,
        activeSeason,
        activeEpisode,
        (fullList, isFinal) => handleSourcesUpdate(epoch, fullList, isFinal),
        controller.signal,
      );
      if (unmountedRef.current || playbackEpochRef.current !== epoch) return;
      bgResolvingRef.current = !isPlaybackFullyResolved(
        item,
        activeSeason,
        activeEpisode,
      );
      candidatesRef.current = resolvedList;
      setCandidates(resolvedList);
      setResolving(false);
      attachCandidateAt(0);
    } catch (err) {
      if (unmountedRef.current || playbackEpochRef.current !== epoch) return;
      clearGlobalTimeout();
      bgResolvingRef.current = false;
      setBgSourcesLoading(false);
      setResolving(false);
      setBuffering(false);
      setError(
        err instanceof Error ? err.message : 'No playable stream available',
      );
    }
  }, [
    activeEpisode,
    activeSeason,
    attachCandidateAt,
    cleanupHls,
    clearGlobalTimeout,
    directUrl,
    handleSourcesUpdate,
    isLive,
    item,
    startGlobalTimeout,
  ]);

  useEffect(() => {
    unmountedRef.current = false;
    initPlayback();
    return () => {
      unmountedRef.current = true;
      resolveAbortRef.current?.abort();
      resolveAbortRef.current = null;
      persistProgress();
      clearGlobalTimeout();
      cleanupHls();
      if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
      if (toastTimerRef.current) window.clearTimeout(toastTimerRef.current);
      if (scrubTimerRef.current) window.clearTimeout(scrubTimerRef.current);
    };
  }, [initPlayback, cleanupHls, clearGlobalTimeout, persistProgress]);

  useEffect(() => {
    if (isLive) return;
    const id = window.setInterval(persistProgress, 5000);
    return () => window.clearInterval(id);
  }, [isLive, persistProgress]);

  const togglePlay = useCallback(() => {
    const v = videoRef.current;
    if (!v) return;
    if (autoMutedByPolicyRef.current) {
      autoMutedByPolicyRef.current = false;
      v.muted = false;
      v.volume = volumeRef.current > 0 ? volumeRef.current : 1;
      setMuted(false);
    }
    if (v.paused) {
      v.play().catch(() => {});
      scheduleHide();
    } else {
      v.pause();
      setControlsVisible(true);
    }
  }, [scheduleHide]);

  const seekToAbsolute = useCallback(
    (targetSec: number, immediateCompat = false) => {
      const v = videoRef.current;
      if (!v || isLive) return;
      const compatMax =
        compatDurationSecRef.current > 0
          ? compatDurationSecRef.current
          : fallbackRuntimeSecRef.current;
      const maxDur =
        compatActiveRef.current && compatMax > 0
          ? compatMax
          : Number.isFinite(v.duration) && v.duration > 0
            ? v.duration
            : 1e9;
      const clamped = Math.max(0, Math.min(maxDur, targetSec));
      if (compatActiveRef.current) {
        setCurrentTime(clamped);
        if (scrubTimerRef.current) {
          window.clearTimeout(scrubTimerRef.current);
          scrubTimerRef.current = null;
        }
        const runCompatSeek = () => {
          scrubTimerRef.current = null;
          attachCandidateAt(activeCandidateIdxRef.current, {
            forceCompat: true,
            startSec: clamped,
            audioIdx: compatAudioIdxRef.current,
            vtranscode: compatVTranscodeRef.current,
            skipProbe: true,
          });
        };
        if (immediateCompat) {
          runCompatSeek();
        } else {
          scrubTimerRef.current = window.setTimeout(runCompatSeek, 220);
        }
        return;
      }
      v.currentTime = clamped;
      setCurrentTime(clamped);
    },
    [attachCandidateAt, isLive],
  );

  const seekBy = useCallback(
    (deltaSec: number) => {
      const v = videoRef.current;
      if (!v || isLive) return;
      if (autoMutedByPolicyRef.current) {
        autoMutedByPolicyRef.current = false;
        v.muted = false;
        v.volume = volumeRef.current > 0 ? volumeRef.current : 1;
        setMuted(false);
      }
      const curPos = compatActiveRef.current
        ? compatOffsetSecRef.current + (v.currentTime || 0)
        : v.currentTime || 0;
      seekToAbsolute(curPos + deltaSec);
      showToast(deltaSec > 0 ? `+${deltaSec}s` : `${deltaSec}s`);
      scheduleHide();
    },
    [isLive, scheduleHide, seekToAbsolute, showToast],
  );

  const toggleMute = useCallback(() => {
    const v = videoRef.current;
    if (!v) return;
    v.muted = !v.muted;
    setMuted(v.muted);
    scheduleHide();
  }, [scheduleHide]);

  const cycleFitMode = useCallback(() => {
    setFitMode((prev) => {
      const next: FitMode =
        prev === 'contain' ? 'cover' : prev === 'cover' ? 'fill' : 'contain';
      const label =
        next === 'contain'
          ? 'Screen: Fit'
          : next === 'cover'
            ? 'Screen: Zoom Fill'
            : 'Screen: Stretch';
      showToast(label);
      return next;
    });
    scheduleHide();
  }, [scheduleHide, showToast]);

  const applyQuality = (opt: QualityOption) => {
    setSelectedQuality(opt.index);
    if (hlsRef.current) {
      hlsRef.current.currentLevel = opt.index;
    }
    showToast(`Quality: ${opt.label}`);
    setActiveDrawer('none');
  };

  interface AudioLanguageChoice {
    lang: string;
    embeddedIdx: number | null;
    sourceIdx: number | null;
  }

  const audioLanguageChoices = useMemo((): AudioLanguageChoice[] => {
    const map = new Map<string, AudioLanguageChoice>();
    const activeCand = candidates[activeCandidateIdx];
    const activeQuality = activeCand?.quality ?? '';

    const upsert = (
      rawLang: string,
      embeddedIdx: number | null,
      sourceIdx: number | null,
    ) => {
      const clean = normalizeLanguageDisplay(rawLang) ?? rawLang.trim();
      if (!clean) return;
      const key = clean.toLowerCase();
      const existing = map.get(key);
      if (!existing) {
        map.set(key, { lang: clean, embeddedIdx, sourceIdx });
      } else {
        if (embeddedIdx !== null && existing.embeddedIdx === null) {
          existing.embeddedIdx = embeddedIdx;
        }
        if (sourceIdx !== null && existing.sourceIdx === null) {
          existing.sourceIdx = sourceIdx;
        }
      }
    };

    // 1. Embedded tracks from active HLS/native stream
    for (const tr of audioTracks) {
      if (
        audioTracks.length === 1 &&
        (tr.label === 'Default Audio' || tr.label === 'Default') &&
        candidates.some((c) => c.languages.length > 0)
      ) {
        continue;
      }
      upsert(tr.lang || tr.label, tr.index, null);
    }

    // 2. All languages across all resolved candidates (prefer matching current quality first)
    const directCandidates = candidates
      .map((cand, cIdx) => ({ cand, cIdx }))
      .filter(({ cand }) => !cand.isRelayFallback);

    for (const { cand, cIdx } of directCandidates) {
      if (cand.quality === activeQuality) {
        for (const l of cand.languages) {
          upsert(l, null, cIdx);
        }
      }
    }
    for (const { cand, cIdx } of directCandidates) {
      for (const l of cand.languages) {
        upsert(l, null, cIdx);
      }
    }

    if (map.size === 0) {
      upsert('Default Audio', 0, null);
    }

    const rank = (l: string): number => {
      const low = l.toLowerCase();
      if (low === 'hindi') return 0;
      if (low === 'english') return 1;
      if (low === 'tamil') return 2;
      if (low === 'telugu') return 3;
      if (low === 'malayalam') return 4;
      return 10;
    };

    return Array.from(map.values()).sort(
      (a, b) => rank(a.lang) - rank(b.lang) || a.lang.localeCompare(b.lang),
    );
  }, [audioTracks, candidates, activeCandidateIdx]);

  const selectAudioLanguage = (choice: AudioLanguageChoice) => {
    const activeCand = candidates[activeCandidateIdx];

    // 1. If the active stream embeds this audio track, switch track in-place without changing source
    if (choice.embeddedIdx !== null) {
      setSelectedAudio(choice.embeddedIdx);
      setSelectedAudioLang(choice.lang);
      if (compatActiveRef.current) {
        const curPos =
          compatOffsetSecRef.current + (videoRef.current?.currentTime || 0);
        compatAudioIdxRef.current = choice.embeddedIdx;
        attachCandidateAt(activeCandidateIdxRef.current, {
          forceCompat: true,
          startSec: curPos,
          audioIdx: choice.embeddedIdx,
          vtranscode: compatVTranscodeRef.current,
          skipProbe: true,
        });
        showToast(`Audio: ${choice.lang}`);
        setActiveDrawer('none');
        return;
      }
      if (hlsRef.current) {
        hlsRef.current.audioTrack = choice.embeddedIdx;
      }
      const video = videoRef.current as
        | (HTMLVideoElement & {
            audioTracks?: ArrayLike<{ enabled: boolean }>;
          })
        | null;
      if (video?.audioTracks && video.audioTracks.length > 0) {
        for (let i = 0; i < video.audioTracks.length; i++) {
          video.audioTracks[i].enabled = i === choice.embeddedIdx;
        }
      } else if (!hlsRef.current && audioTracks.length > 1) {
        // Chrome does not expose HTMLVideoElement.audioTracks for MKV/MP4; switch track cleanly via compat stream copy
        const curPos = video?.currentTime || 0;
        if (compatDurationSecRef.current <= 0 && video) {
          const knownDur =
            Number.isFinite(video.duration) && video.duration > 30
              ? video.duration
              : fallbackRuntimeSecRef.current;
          if (knownDur > 0) compatDurationSecRef.current = knownDur;
        }
        compatAudioIdxRef.current = choice.embeddedIdx;
        attachCandidateAt(activeCandidateIdxRef.current, {
          forceCompat: true,
          startSec: curPos,
          audioIdx: choice.embeddedIdx,
          vtranscode: compatVTranscodeRef.current,
          skipProbe: true,
        });
      }
      showToast(`Audio: ${choice.lang}`);
      setActiveDrawer('none');
      return;
    }

    // 2. If active quality/source ALREADY contains multiple languages including this language, change audio selection WITHOUT switching sources
    const activeAlreadyHasLang =
      Boolean(activeCand) &&
      activeCand.languages.length > 1 &&
      activeCand.languages.some(
        (l) => l.toLowerCase() === choice.lang.toLowerCase(),
      );

    if (activeAlreadyHasLang) {
      setSelectedAudioLang(choice.lang);
      const matchingEmbedded = audioTracks.find((t) =>
        `${t.label} ${t.lang ?? ''}`
          .toLowerCase()
          .includes(choice.lang.toLowerCase()),
      );
      if (matchingEmbedded) {
        setSelectedAudio(matchingEmbedded.index);
        if (hlsRef.current) {
          hlsRef.current.audioTrack = matchingEmbedded.index;
        }
      }
      showToast(`Audio: ${choice.lang}`);
      setActiveDrawer('none');
      return;
    }

    // 3. Otherwise, load the best source providing this language from current position
    if (choice.sourceIdx !== null && choice.sourceIdx !== activeCandidateIdx) {
      if (!isLive && videoRef.current && videoRef.current.currentTime > 1) {
        resumeTimeSecRef.current = videoRef.current.currentTime;
      }
      setSelectedAudioLang(choice.lang);
      attachCandidateAt(choice.sourceIdx);
      showToast(`Audio: ${choice.lang}`);
      setActiveDrawer('none');
      return;
    }

    setSelectedAudioLang(choice.lang);
    showToast(`Audio: ${choice.lang}`);
    setActiveDrawer('none');
  };

  const applySubtitle = (trackIndex: number, label: string) => {
    setSelectedSubtitle(trackIndex);
    if (hlsRef.current) {
      hlsRef.current.subtitleTrack = trackIndex;
    }
    const video = videoRef.current;
    if (video && video.textTracks) {
      for (let i = 0; i < video.textTracks.length; i++) {
        video.textTracks[i].mode = i === trackIndex ? 'showing' : 'disabled';
      }
    }
    showToast(`Subtitles: ${label}`);
    setActiveDrawer('none');
  };

  const applySpeed = (rate: number) => {
    setPlaybackRate(rate);
    if (videoRef.current) videoRef.current.playbackRate = rate;
    showToast(`Speed: ${rate}x`);
  };

  const toggleFullscreen = useCallback(async () => {
    const el = containerRef.current;
    if (!el) return;
    try {
      if (!document.fullscreenElement) {
        await el.requestFullscreen?.();
        const ori = screen.orientation as unknown as {
          lock?: (mode: string) => Promise<void>;
        };
        await ori?.lock?.('landscape').catch(() => {});
      } else {
        await document.exitFullscreen?.();
      }
    } catch {
      setForceLandscape((f) => !f);
    }
  }, []);

  useEffect(() => {
    const onFs = () => setIsFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', onFs);
    return () => document.removeEventListener('fullscreenchange', onFs);
  }, []);

  const handleClose = useCallback(() => {
    persistProgress();
    try {
      const ori = screen.orientation as unknown as { unlock?: () => void };
      ori?.unlock?.();
    } catch {
      // ignore
    }
    if (document.fullscreenElement) {
      document.exitFullscreen?.().catch(() => {});
    }
    onClose();
  }, [onClose, persistProgress]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        if (activeDrawer !== 'none') setActiveDrawer('none');
        else handleClose();
      } else if (e.key === ' ' || e.key.toLowerCase() === 'k') {
        e.preventDefault();
        togglePlay();
      } else if (e.key === 'ArrowLeft') {
        seekBy(-10);
      } else if (e.key === 'ArrowRight') {
        seekBy(10);
      } else if (e.key.toLowerCase() === 'm') {
        toggleMute();
      } else if (e.key.toLowerCase() === 'f') {
        toggleFullscreen();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [
    activeDrawer,
    handleClose,
    seekBy,
    toggleFullscreen,
    toggleMute,
    togglePlay,
  ]);

  const handleSurfaceClick = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const clickX = e.clientX - rect.left;
    const side: 'left' | 'right' = clickX < rect.width / 2 ? 'left' : 'right';
    const now = Date.now();

    if (autoMutedByPolicyRef.current && videoRef.current) {
      autoMutedByPolicyRef.current = false;
      videoRef.current.muted = false;
      videoRef.current.volume = volumeRef.current > 0 ? volumeRef.current : 1;
      setMuted(false);
      showToast('Sound On');
    }

    if (activeDrawer !== 'none') {
      setActiveDrawer('none');
      scheduleHide();
      return;
    }

    if (
      now - lastTapRef.current.time < 280 &&
      lastTapRef.current.side === side
    ) {
      seekBy(side === 'left' ? -10 : 10);
      lastTapRef.current = { time: 0, side };
      return;
    }

    lastTapRef.current = { time: now, side };

    if (!controlsVisible) {
      setControlsVisible(true);
      scheduleHide();
      return;
    }

    if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
    setControlsVisible(false);
    setVolumeOpen(false);
  };

  const handleVttUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    if (customVttUrl) URL.revokeObjectURL(customVttUrl);
    const url = URL.createObjectURL(file);
    setCustomVttUrl(url);
    const customIdx = subtitleTracks.length;
    setSubtitleTracks((prev) => [
      ...prev,
      { index: customIdx, label: file.name },
    ]);
    setSelectedSubtitle(customIdx);
    showToast(`Loaded: ${file.name}`);
  };

  const progressPct =
    duration > 0 ? Math.min(100, (currentTime / duration) * 100) : 0;

  // Enforce landscape layout cleanly even on portrait mobile screens when OS orientation lock is unavailable
  const rotatePortraitToLandscape = isPortraitViewport && forceLandscape;

  return (
    <div
      ref={containerRef}
      style={{
        ...shimmerVars,
        ...(rotatePortraitToLandscape
          ? {
              width: '100vh',
              height: '100vw',
              top: '50%',
              left: '50%',
              transform: 'translate(-50%, -50%) rotate(90deg)',
            }
          : undefined),
      }}
      onPointerMove={(e) => {
        if (e.pointerType === 'mouse') {
          scheduleHide();
        }
      }}
      onClick={handleSurfaceClick}
      className="fixed inset-0 z-50 bg-black flex flex-col justify-between select-none overflow-hidden touch-manipulation"
    >
      <video
        ref={videoRef}
        playsInline
        preload="auto"
        crossOrigin={customVttUrl ? 'anonymous' : undefined}
        className={`pointer-events-none absolute inset-0 w-full h-full bg-black transition-all duration-200 ${
          fitMode === 'cover'
            ? 'object-cover'
            : fitMode === 'fill'
              ? 'object-fill'
              : 'object-contain'
        } ${
          subtitleSize === 'lg'
            ? 'text-xl'
            : subtitleSize === 'sm'
              ? 'text-xs'
              : 'text-base'
        }`}
        onPlay={() => {
          setPlaying(true);
          scheduleHide();
        }}
        onPause={() => {
          setPlaying(false);
          setBuffering(false);
          clearMidStallTimer();
          clearGlobalTimeout();
          persistProgress();
          setControlsVisible(true);
        }}
        onWaiting={() => {
          const v = videoRef.current;
          if (!v || v.paused || error) return;
          setBuffering(true);
          const epochAtWait = playbackEpochRef.current;
          startGlobalTimeout(epochAtWait);
          if (candidateStartedRef.current && !midStallTimerRef.current) {
            midStallTimerRef.current = window.setTimeout(() => {
              midStallTimerRef.current = null;
              if (
                unmountedRef.current ||
                playbackEpochRef.current !== epochAtWait
              ) {
                return;
              }
              const curVideo = videoRef.current;
              if (
                curVideo &&
                !curVideo.paused &&
                activeCandidateIdxRef.current + 1 < candidatesRef.current.length
              ) {
                if (!isLive && curVideo.currentTime > 1) {
                  resumeTimeSecRef.current = curVideo.currentTime;
                }
                tryNextCandidate('Stream stalled while buffering.');
              }
            }, 15000);
          }
        }}
        onStalled={() => {
          const v = videoRef.current;
          if (!v || v.paused || error || candidateStartedRef.current) return;
          startGlobalTimeout(playbackEpochRef.current);
        }}
        onCanPlay={() => {
          if (candidateStartedRef.current) {
            setBuffering(false);
            clearMidStallTimer();
          }
        }}
        onSeeked={() => {
          const v = videoRef.current;
          if (v) {
            lastProgressSecRef.current = v.currentTime;
          }
          if (v && v.readyState >= 3) {
            setBuffering(false);
            clearMidStallTimer();
          }
        }}
        onPlaying={() => {
          const v = videoRef.current;
          setBuffering(false);
          clearMidStallTimer();
          if (v && (v.currentTime > 0.1 || v.readyState >= 3)) {
            candidateStartedRef.current = true;
            if (stallTimerRef.current) {
              window.clearTimeout(stallTimerRef.current);
              stallTimerRef.current = null;
            }
            if (v.currentTime > 0.1 || isLive) {
              clearGlobalTimeout();
            }
            // Silently load alternate qualities & languages in the background AFTER playback is already running smoothly
            if (!directUrl && !bgLoadStartedRef.current && !bgAutoFetchTimerRef.current) {
              const epochAtPlay = playbackEpochRef.current;
              bgAutoFetchTimerRef.current = window.setTimeout(() => {
                bgAutoFetchTimerRef.current = null;
                if (!unmountedRef.current && playbackEpochRef.current === epochAtPlay) {
                  triggerBgLoadRef.current();
                }
              }, 2500);
            }
          }
          if (
            nextEpisode &&
            prefetchedNextRef.current !== `${nextEpisode.season}:${nextEpisode.episode}`
          ) {
            prefetchedNextRef.current = `${nextEpisode.season}:${nextEpisode.episode}`;
            prefetchPlaybackCandidates(item, nextEpisode.season, nextEpisode.episode);
          }
        }}
        onTimeUpdate={() => {
          const v = videoRef.current;
          if (!v) return;
          const rawCt = v.currentTime ?? 0;
          const ct = compatActiveRef.current
            ? compatOffsetSecRef.current + rawCt
            : rawCt;
          if (!isScrubbingRef.current) {
            setCurrentTime(ct);
          }
          if (
            !v.paused &&
            (lastProgressSecRef.current < 0
              ? rawCt > 0.05
              : Math.abs(rawCt - lastProgressSecRef.current) > 0.05)
          ) {
            lastProgressSecRef.current = rawCt;
            candidateStartedRef.current = true;
            setBuffering(false);
            if (stallTimerRef.current) {
              window.clearTimeout(stallTimerRef.current);
              stallTimerRef.current = null;
            }
            clearMidStallTimer();
            clearGlobalTimeout();
          }
          const compatEffDur =
            compatDurationSecRef.current > 0
              ? compatDurationSecRef.current
              : fallbackRuntimeSecRef.current;
          const effDur =
            compatActiveRef.current && compatEffDur > 0
              ? compatEffDur
              : v.duration;
          if (v.buffered.length > 0 && Number.isFinite(effDur) && effDur > 0) {
            const end =
              (compatActiveRef.current ? compatOffsetSecRef.current : 0) +
              v.buffered.end(v.buffered.length - 1);
            setBufferedPct(Math.min(100, (end / effDur) * 100));
          }
          // Real-time zero-audio codec detection for direct non-compat streams (2.5s fast recovery for EAC3/AC3/DTS)
          if (!v.paused && candidateStartedRef.current && !compatActiveRef.current) {
            const nowMs = Date.now();
            if (lastAudioTickMsRef.current > 0) {
              const delta = Math.min(1000, Math.max(0, nowMs - lastAudioTickMsRef.current));
              playedMsSinceAttachRef.current += delta;
            }
            lastAudioTickMsRef.current = nowMs;
          } else {
            lastAudioTickMsRef.current = 0;
          }

          if (
            !v.paused &&
            !v.muted &&
            !compatActiveRef.current &&
            !audioProbeFailTriggeredRef.current &&
            playedMsSinceAttachRef.current >= 2500 &&
            v.readyState >= 3
          ) {
            const decodedAudio = (
              v as HTMLVideoElement & { webkitAudioDecodedByteCount?: number }
            ).webkitAudioDecodedByteCount;
            const mozHasAudio = (
              v as HTMLVideoElement & { mozHasAudio?: boolean }
            ).mozHasAudio;
            if (typeof decodedAudio === 'number' && decodedAudio > 0) {
              pendingAudioFixRef.current = false;
              audioProbeFailTriggeredRef.current = true;
            } else {
              const activeCand = candidatesRef.current[activeCandidateIdxRef.current];
              const noAudioDecoded =
                (typeof decodedAudio === 'number' && decodedAudio === 0) ||
                (decodedAudio === undefined && mozHasAudio === false);
              if (activeCand && !activeCand.isAudioFixed && noAudioDecoded) {
                recoverAudioForActiveStream(ct, activeCand, false);
              }
            }
          }
        }}
        onDurationChange={() => {
          const vDur = videoRef.current?.duration ?? 0;
          if (compatActiveRef.current) {
            const lockedDur =
              compatDurationSecRef.current > 0
                ? compatDurationSecRef.current
                : fallbackRuntimeSecRef.current;
            if (lockedDur > 0) {
              setDuration(lockedDur);
            }
            return;
          }
          if (Number.isFinite(vDur) && vDur > 0) {
            if (vDur > 30) {
              compatDurationSecRef.current = vDur;
            }
            setDuration(vDur);
          }
        }}
        onEnded={() => {
          if (!isLive && nextEpisode && onPlayNextEpisode) {
            persistProgress();
            onPlayNextEpisode(nextEpisode);
          }
        }}
      >
        {(candidates[activeCandidateIdx]?.subtitles ?? []).map((sub, sIdx) => (
          <track
            key={`${sub.lang}-${sIdx}`}
            kind="subtitles"
            src={sub.url}
            label={sub.lang}
            srcLang={sub.lang.slice(0, 2).toLowerCase()}
          />
        ))}
        {customVttUrl && (
          <track
            kind="subtitles"
            src={customVttUrl}
            label="Custom Subtitle"
            default
          />
        )}
      </video>

      {/* Tap-for-Sound Unmute Pill if browser autoplay policy muted audio */}
      {muted && playing && !resolving && !error && (
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation();
            autoMutedByPolicyRef.current = false;
            if (videoRef.current) {
              videoRef.current.muted = false;
              videoRef.current.volume = volumeRef.current > 0 ? volumeRef.current : 1;
            }
            setMuted(false);
            showToast('Sound On');
          }}
          className="absolute top-16 left-1/2 -translate-x-1/2 z-30 px-4 py-2 rounded-full bg-white text-black text-xs font-extrabold tracking-wide shadow-2xl flex items-center gap-2 cursor-pointer animate-pulse"
        >
          <VolumeX size={15} />
          <span>Tap for Sound</span>
        </button>
      )}

      {/* Center Status Toast */}
      {toastMsg && !(muted && playing) && (
        <div className="pointer-events-none absolute top-16 left-1/2 -translate-x-1/2 z-30 px-4 py-1.5 rounded-full bg-black/80 border border-white/15 text-white text-xs font-bold tracking-wide shadow-xl">
          {toastMsg}
        </div>
      )}

      {/* Loading / Buffering Overlay */}
      {(resolving || (buffering && !error)) && (
        <div className="absolute inset-0 flex flex-col items-center justify-center bg-black/55 pointer-events-none z-10">
          <div
            style={{ borderTopColor: platform.color }}
            className="w-12 h-12 rounded-full border-3 border-white/20 animate-spin"
          />
          <p className="mt-4 text-white font-bold text-sm">
            {resolving ? 'Finding best stream…' : 'Buffering stream…'}
          </p>
        </div>
      )}

      {error && (
        <div
          onClick={(e) => e.stopPropagation()}
          className="absolute inset-0 flex flex-col items-center justify-center bg-black/88 z-30 px-6 text-center gap-4"
        >
          <p className="text-white font-bold text-base max-w-md">{error}</p>
          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={initPlayback}
              style={{ backgroundColor: platform.color }}
              className="px-5 py-2.5 rounded-xl text-white font-bold text-sm flex items-center gap-2 cursor-pointer"
            >
              <RefreshCw size={15} />
              Retry
            </button>
            <button
              type="button"
              onClick={handleClose}
              className="px-5 py-2.5 rounded-xl bg-white/10 text-white font-bold text-sm cursor-pointer"
            >
              Back
            </button>
          </div>
        </div>
      )}

      {/* Top Row — Back Button (returns to Detail Page) + Stream Meta + Close Button */}
      <div
        className={`relative z-20 px-4 sm:px-5 pt-4 flex items-center justify-between transition-opacity duration-200 ${
          controlsVisible || !playing || resolving || buffering || Boolean(error)
            ? 'opacity-100'
            : 'opacity-0 pointer-events-none'
        }`}
      >
        <div className="flex items-center gap-2.5 min-w-0">
          <button
            type="button"
            onClick={(e) => {
              e.stopPropagation();
              handleClose();
            }}
            className="px-3 py-2 rounded-full bg-black/75 hover:bg-white/20 border border-white/25 text-white flex items-center gap-1.5 cursor-pointer transition-colors shrink-0 shadow-lg"
            title="Back to details"
          >
            <ArrowLeft size={20} />
            <span className="text-xs font-bold pr-0.5">Back</span>
          </button>

          {isLive && (
            <span className="px-2.5 py-1 rounded bg-red-600 text-white text-[11px] font-black tracking-wider shrink-0">
              LIVE
            </span>
          )}
          {detectedResolution && (
            <span className="px-2 py-0.5 rounded bg-black/60 border border-white/15 text-white/85 text-[11px] font-bold shrink-0">
              {detectedResolution}
            </span>
          )}
        </div>
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation();
            handleClose();
          }}
          className="p-2 rounded-full bg-black/55 hover:bg-white/20 text-white cursor-pointer transition-colors shrink-0"
          title="Close player"
        >
          <X size={24} strokeWidth={2.2} />
        </button>
      </div>

      {/* Center Transport Controls — Hidden whenever resolving or buffering spinner is active */}
      {!resolving && !buffering && !error && (
        <div
          className={`relative z-10 flex items-center justify-center gap-12 sm:gap-20 transition-opacity duration-200 ${
            controlsVisible || !playing
              ? 'opacity-100'
              : 'opacity-0 pointer-events-none'
          }`}
        >
          {!isLive && (
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation();
                seekBy(-10);
              }}
              className="relative w-12 h-12 sm:w-14 sm:h-14 rounded-full hover:bg-white/10 text-white/90 flex items-center justify-center cursor-pointer transition-transform active:scale-90"
              title="Back 10s"
            >
              <RotateCcw size={34} strokeWidth={1.8} />
              <span className="absolute text-[10px] font-black mt-0.5">10</span>
            </button>
          )}

          <button
            type="button"
            onClick={(e) => {
              e.stopPropagation();
              togglePlay();
            }}
            className="w-16 h-16 sm:w-20 sm:h-20 rounded-full hover:bg-white/10 text-white flex items-center justify-center cursor-pointer transition-transform active:scale-90"
            title={playing ? 'Pause' : 'Play'}
          >
            {playing ? (
              <Pause size={44} className="fill-white" />
            ) : (
              <Play size={44} className="fill-white ml-1" />
            )}
          </button>

          {!isLive && (
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation();
                seekBy(10);
              }}
              className="relative w-12 h-12 sm:w-14 sm:h-14 rounded-full hover:bg-white/10 text-white/90 flex items-center justify-center cursor-pointer transition-transform active:scale-90"
              title="Forward 10s"
            >
              <RotateCw size={34} strokeWidth={1.8} />
              <span className="absolute text-[10px] font-black mt-0.5">10</span>
            </button>
          )}
        </div>
      )}

      {/* Bottom HUD Block — Hidden whenever resolving or buffering spinner is active */}
      {!resolving && !buffering && !error && (
      <div
        onClick={(e) => e.stopPropagation()}
        className={`relative z-20 px-4 sm:px-6 pb-3.5 pt-8 bg-gradient-to-t from-black/95 via-black/75 to-transparent space-y-2.5 transition-opacity duration-200 ${
          controlsVisible || !playing || activeDrawer !== 'none'
            ? 'opacity-100'
            : 'opacity-0 pointer-events-none'
        }`}
      >
        {/* Next EP Pill right above scrubber on bottom-right (exact NetMirror match) */}
        {nextEpisode && onPlayNextEpisode && (
          <div className="flex justify-end">
            <button
              type="button"
              onClick={() => {
                persistProgress();
                onPlayNextEpisode(nextEpisode);
              }}
              className="px-4 py-1.5 rounded-lg bg-[#9A9AA0]/90 hover:bg-white text-black font-extrabold text-xs sm:text-sm flex items-center gap-1.5 shadow-xl cursor-pointer transition-colors"
            >
              <Play size={14} className="fill-black" />
              <span>Next EP</span>
            </button>
          </div>
        )}

        {/* Full-Width Crimson Scrubber Bar */}
        {!isLive && (
          <div className="relative h-5 flex items-center group cursor-pointer">
            <div className="absolute inset-x-0 h-[3.5px] rounded-full bg-white/25 overflow-hidden">
              <div
                style={{ width: `${bufferedPct}%` }}
                className="h-full bg-white/35"
              />
              <div
                style={{ width: `${progressPct}%` }}
                className="h-full bg-[#E50914] -mt-[3.5px]"
              />
            </div>
            <input
              type="range"
              min={0}
              max={duration > 0 ? duration : 100}
              step={1}
              value={Math.min(currentTime, duration > 0 ? duration : 100)}
              onPointerDown={() => {
                isScrubbingRef.current = true;
                pendingScrubSecRef.current = null;
              }}
              onChange={(e) => {
                const val = Number(e.target.value);
                setCurrentTime(val);
                pendingScrubSecRef.current = val;
                if (!isScrubbingRef.current) {
                  seekToAbsolute(val, true);
                }
              }}
              onPointerUp={() => {
                const target = pendingScrubSecRef.current;
                isScrubbingRef.current = false;
                pendingScrubSecRef.current = null;
                if (target !== null) {
                  seekToAbsolute(target, true);
                }
              }}
              onPointerCancel={() => {
                const target = pendingScrubSecRef.current;
                isScrubbingRef.current = false;
                pendingScrubSecRef.current = null;
                if (target !== null) {
                  seekToAbsolute(target, true);
                }
              }}
              onKeyUp={(e) => {
                if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
                  seekToAbsolute(Number((e.target as HTMLInputElement).value), true);
                }
              }}
              className="relative z-10 w-full opacity-0 cursor-pointer h-5"
            />
            <div
              style={{ left: `calc(${progressPct}% - 6px)` }}
              className="pointer-events-none absolute w-3 h-3 rounded-full bg-[#E50914] ring-2 ring-white/80 shadow"
            />
          </div>
        )}

        {/* Exact Bottom Action Bar */}
        <div className="flex items-center justify-between gap-3">
          {/* Left Side: Play, Volume, Time, S·E White Badge, Title + Green Episode Title */}
          <div className="flex items-center gap-2.5 sm:gap-3.5 min-w-0">
            <button
              type="button"
              onClick={togglePlay}
              className="p-1 text-white hover:text-white/80 cursor-pointer shrink-0"
              title={playing ? 'Pause' : 'Play'}
            >
              {playing ? (
                <Pause size={19} className="fill-white" />
              ) : (
                <Play size={19} className="fill-white" />
              )}
            </button>

            <div className="relative flex items-center gap-1.5 shrink-0">
              <button
                type="button"
                onClick={toggleMute}
                onMouseEnter={() => setVolumeOpen(true)}
                className="p-1 text-white hover:text-white/80 cursor-pointer"
                title="Mute / Unmute"
              >
                {muted || volume === 0 ? (
                  <VolumeX size={19} />
                ) : (
                  <Volume2 size={19} />
                )}
              </button>
              {volumeOpen && (
                <input
                  type="range"
                  min={0}
                  max={1}
                  step={0.05}
                  value={muted ? 0 : volume}
                  onChange={(e) => {
                    const v = Number(e.target.value);
                    setVolume(v);
                    setMuted(v === 0);
                    if (videoRef.current) {
                      videoRef.current.volume = v;
                      videoRef.current.muted = v === 0;
                    }
                  }}
                  className="w-16 sm:w-20 accent-[#E50914] cursor-pointer h-1"
                />
              )}
            </div>

            {!isLive ? (
              <span className="text-white/90 text-xs font-mono font-semibold shrink-0 tabular-nums">
                {formatTime(currentTime)} <span className="text-white/45">/</span>{' '}
                {formatTime(duration)}
              </span>
            ) : (
              <span className="text-[#22C55E] text-xs font-bold shrink-0">
                ● LIVE STREAM
              </span>
            )}

            {activeSeason !== undefined && activeEpisode !== undefined && (
              <span className="px-2 py-0.5 rounded-[5px] bg-white text-black text-xs font-black tracking-tight shrink-0 tabular-nums">
                S{activeSeason} • E{activeEpisode}
              </span>
            )}

            <div className="min-w-0 flex items-center gap-1.5 truncate text-xs sm:text-sm font-bold">
              <span className="text-white truncate">{title}</span>
              {currentEpisodeMeta?.title && (
                <>
                  <span className="text-white/60">–</span>
                  <span className="text-[#22C55E] truncate">
                    {currentEpisodeMeta.title}
                  </span>
                </>
              )}
            </div>
          </div>

          {/* Right Side: Exact 6 NetMirror Control Icons */}
          <div className="flex items-center gap-1.5 sm:gap-2.5 shrink-0">
            {/* 1. Audio & Track Info */}
            <button
              type="button"
              onClick={() => {
                triggerBackgroundSourcesLoad();
                setActiveDrawer((d) => (d === 'audio' ? 'none' : 'audio'));
              }}
              className={`p-1.5 rounded-lg cursor-pointer transition-colors ${
                activeDrawer === 'audio'
                  ? 'bg-white/20 text-white'
                  : 'text-white/90 hover:bg-white/10'
              }`}
              title="Audio Tracks"
            >
              <MessageSquareText size={19} />
            </button>

            {/* 2. Episodes & Seasons Drawer */}
            {episodes.length > 0 && (
              <button
                type="button"
                onClick={() =>
                  setActiveDrawer((d) =>
                    d === 'episodes' ? 'none' : 'episodes',
                  )
                }
                className={`p-1.5 rounded-lg cursor-pointer transition-colors ${
                  activeDrawer === 'episodes'
                    ? 'bg-white/20 text-white'
                    : 'text-white/90 hover:bg-white/10'
                }`}
                title="Episodes & Seasons"
              >
                <Layers size={19} />
              </button>
            )}

            {/* 3. Subtitles CC */}
            <button
              type="button"
              onClick={() =>
                setActiveDrawer((d) =>
                  d === 'subtitles' ? 'none' : 'subtitles',
                )
              }
              className={`p-1.5 rounded-lg cursor-pointer transition-colors ${
                activeDrawer === 'subtitles' || selectedSubtitle >= 0
                  ? 'bg-white/20 text-[#22C55E]'
                  : 'text-white/90 hover:bg-white/10'
              }`}
              title="Subtitles (CC)"
            >
              <Captions size={20} />
            </button>

            {/* 4. Settings / Video Quality & Speed */}
            <button
              type="button"
              onClick={() => {
                triggerBackgroundSourcesLoad();
                setActiveDrawer((d) => (d === 'quality' ? 'none' : 'quality'));
              }}
              className={`p-1.5 rounded-lg cursor-pointer transition-colors ${
                activeDrawer === 'quality'
                  ? 'bg-white/20 text-white'
                  : 'text-white/90 hover:bg-white/10'
              }`}
              title="Quality & Playback Settings"
            >
              <Settings size={19} />
            </button>

            {/* 5. Fit Screen Toggle */}
            <button
              type="button"
              onClick={cycleFitMode}
              className="p-1.5 rounded-lg text-white/90 hover:bg-white/10 cursor-pointer flex items-center gap-1"
              title={`Fit Screen (${fitMode})`}
            >
              <PictureInPicture2 size={19} />
            </button>

            {/* 6. Fullscreen & Landscape Lock */}
            <button
              type="button"
              onClick={toggleFullscreen}
              className="p-1.5 rounded-lg text-white/90 hover:bg-white/10 cursor-pointer"
              title="Fullscreen"
            >
              {isFullscreen ? <Minimize2 size={19} /> : <Maximize2 size={19} />}
            </button>
          </div>
        </div>
      </div>
      )}

      {/* Interactive Right Drawer Sheets (Quality / Subtitles / Audio / Episodes) */}
      {activeDrawer !== 'none' && (
        <div
          onClick={(e) => e.stopPropagation()}
          className="absolute right-4 bottom-20 z-30 w-72 sm:w-80 max-h-[65%] rounded-2xl bg-[#11131C]/95 backdrop-blur-xl border border-white/15 shadow-2xl flex flex-col overflow-hidden"
        >
          <div className="px-4 py-3 border-b border-white/10 flex items-center justify-between">
            <h3 className="text-white font-extrabold text-sm">
              {activeDrawer === 'quality'
                ? 'Quality & Speed'
                : activeDrawer === 'subtitles'
                  ? 'Subtitles (CC)'
                  : activeDrawer === 'audio'
                    ? 'Audio Track'
                    : 'Seasons & Episodes'}
            </h3>
            <button
              type="button"
              onClick={() => setActiveDrawer('none')}
              className="p-1 rounded-full hover:bg-white/10 text-white/75 cursor-pointer"
            >
              <X size={16} />
            </button>
          </div>

          <div className="p-3 overflow-y-auto space-y-3 text-xs">
            {activeDrawer === 'quality' && (
              <>
                <div>
                  <p className="text-white/50 font-bold uppercase tracking-wider text-[10px] mb-1.5">
                    Video Quality
                  </p>
                  <div className="space-y-1 max-h-48 overflow-y-auto">
                    {qualityOptions.length > 1 ? (
                      qualityOptions.map((opt) => (
                        <button
                          key={`hls-${opt.index}-${opt.label}`}
                          type="button"
                          onClick={() => applyQuality(opt)}
                          className={`w-full px-3 py-2 rounded-lg flex items-center justify-between font-bold cursor-pointer ${
                            selectedQuality === opt.index
                              ? 'bg-white text-black'
                              : 'bg-white/5 text-white/85 hover:bg-white/10'
                          }`}
                        >
                          <span>{opt.label}</span>
                          {selectedQuality === opt.index && <Check size={14} />}
                        </button>
                      ))
                    ) : (
                      (() => {
                        const dedupedByQuality = new Map<
                          string,
                          { qualityLabel: string; cIdx: number }
                        >();
                        candidates.forEach((cand, cIdx) => {
                          if (cand.isRelayFallback) return;
                          const qName = cand.quality || 'Auto HD';
                          const key = qName.toLowerCase();
                          const existing = dedupedByQuality.get(key);
                          const matchesCurAudio =
                            selectedAudioLang &&
                            cand.languages.some(
                              (l) => l.toLowerCase() === selectedAudioLang.toLowerCase(),
                            );
                          const existingMatchesAudio =
                            existing &&
                            selectedAudioLang &&
                            candidates[existing.cIdx]?.languages.some(
                              (l) => l.toLowerCase() === selectedAudioLang.toLowerCase(),
                            );
                          if (
                            !existing ||
                            cIdx === activeCandidateIdx ||
                            (matchesCurAudio && !existingMatchesAudio && existing.cIdx !== activeCandidateIdx)
                          ) {
                            dedupedByQuality.set(key, { qualityLabel: qName, cIdx });
                          }
                        });
                        return Array.from(dedupedByQuality.values()).map(
                          ({ qualityLabel, cIdx }) => {
                            const isCurrentQual =
                              candidates[activeCandidateIdx]?.quality.toLowerCase() ===
                              qualityLabel.toLowerCase();
                            return (
                              <button
                                key={`qual-${qualityLabel}`}
                                type="button"
                                onClick={() => {
                                  if (cIdx !== activeCandidateIdx) {
                                    if (
                                      !isLive &&
                                      videoRef.current &&
                                      videoRef.current.currentTime > 1
                                    ) {
                                      resumeTimeSecRef.current =
                                        videoRef.current.currentTime;
                                    }
                                    attachCandidateAt(cIdx);
                                  }
                                  showToast(`Quality: ${qualityLabel}`);
                                  setActiveDrawer('none');
                                }}
                                className={`w-full px-3 py-2 rounded-lg flex items-center justify-between gap-2 text-left font-bold cursor-pointer ${
                                  isCurrentQual
                                    ? 'bg-[#E50914] text-white'
                                    : 'bg-white/5 text-white/80 hover:bg-white/10'
                                }`}
                              >
                                <span className="truncate">{qualityLabel}</span>
                                {isCurrentQual && <Check size={14} className="shrink-0" />}
                              </button>
                            );
                          },
                        );
                      })()
                    )}
                  </div>
                </div>

                <div>
                  <p className="text-white/50 font-bold uppercase tracking-wider text-[10px] mb-1.5">
                    Playback Speed
                  </p>
                  <div className="grid grid-cols-5 gap-1.5">
                    {[0.75, 1, 1.25, 1.5, 2].map((r) => (
                      <button
                        key={r}
                        type="button"
                        onClick={() => applySpeed(r)}
                        className={`py-1.5 rounded-lg font-bold cursor-pointer ${
                          playbackRate === r
                            ? 'bg-[#E50914] text-white'
                            : 'bg-white/5 text-white/80 hover:bg-white/10'
                        }`}
                      >
                        {r}x
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <p className="text-white/50 font-bold uppercase tracking-wider text-[10px] mb-1.5">
                    Screen Fit
                  </p>
                  <div className="grid grid-cols-3 gap-1.5">
                    {(
                      [
                        { id: 'contain', label: 'Fit' },
                        { id: 'cover', label: 'Zoom' },
                        { id: 'fill', label: 'Stretch' },
                      ] as const
                    ).map((m) => (
                      <button
                        key={m.id}
                        type="button"
                        onClick={() => {
                          setFitMode(m.id);
                          showToast(`Screen: ${m.label}`);
                        }}
                        className={`py-1.5 rounded-lg font-bold cursor-pointer ${
                          fitMode === m.id
                            ? 'bg-white text-black'
                            : 'bg-white/5 text-white/80 hover:bg-white/10'
                        }`}
                      >
                        {m.label}
                      </button>
                    ))}
                  </div>
                </div>
              </>
            )}

            {activeDrawer === 'audio' && (
              <div className="space-y-1.5">
                {bgSourcesLoading && (
                  <div className="px-3 py-1.5 rounded-lg bg-white/5 text-white/60 text-[11px] flex items-center gap-2">
                    <span className="w-3 h-3 rounded-full border-2 border-white/25 border-t-white animate-spin shrink-0" />
                    <span>Loading available languages…</span>
                  </div>
                )}
                {audioLanguageChoices.map((choice) => {
                  const isActive =
                    selectedAudioLang
                      ? selectedAudioLang.toLowerCase() === choice.lang.toLowerCase()
                      : choice.embeddedIdx !== null && selectedAudio === choice.embeddedIdx;
                  return (
                    <button
                      key={`aud-${choice.lang}`}
                      type="button"
                      onClick={() => selectAudioLanguage(choice)}
                      className={`w-full px-3 py-2 rounded-lg flex items-center justify-between font-bold cursor-pointer ${
                        isActive
                          ? 'bg-white text-black'
                          : 'bg-white/5 text-white/85 hover:bg-white/10'
                      }`}
                    >
                      <span>{choice.lang}</span>
                      {isActive && <Check size={14} />}
                    </button>
                  );
                })}
              </div>
            )}

            {activeDrawer === 'subtitles' && (
              <>
                <div className="space-y-1">
                  <button
                    type="button"
                    onClick={() => applySubtitle(-1, 'Off')}
                    className={`w-full px-3 py-2 rounded-lg flex items-center justify-between font-bold cursor-pointer ${
                      selectedSubtitle === -1
                        ? 'bg-white text-black'
                        : 'bg-white/5 text-white/85 hover:bg-white/10'
                    }`}
                  >
                    <span>Off</span>
                    {selectedSubtitle === -1 && <Check size={14} />}
                  </button>
                  {subtitleTracks.map((tr) => (
                    <button
                      key={tr.index}
                      type="button"
                      onClick={() => applySubtitle(tr.index, tr.label)}
                      className={`w-full px-3 py-2 rounded-lg flex items-center justify-between font-bold cursor-pointer ${
                        selectedSubtitle === tr.index
                          ? 'bg-white text-black'
                          : 'bg-white/5 text-white/85 hover:bg-white/10'
                      }`}
                    >
                      <span className="truncate">{tr.label}</span>
                      {selectedSubtitle === tr.index && <Check size={14} />}
                    </button>
                  ))}
                </div>

                <div>
                  <p className="text-white/50 font-bold uppercase tracking-wider text-[10px] mb-1.5">
                    Subtitle Size
                  </p>
                  <div className="grid grid-cols-3 gap-1.5">
                    {(['sm', 'md', 'lg'] as const).map((sz) => (
                      <button
                        key={sz}
                        type="button"
                        onClick={() => setSubtitleSize(sz)}
                        className={`py-1.5 rounded-lg font-bold uppercase cursor-pointer ${
                          subtitleSize === sz
                            ? 'bg-white text-black'
                            : 'bg-white/5 text-white/80'
                        }`}
                      >
                        {sz}
                      </button>
                    ))}
                  </div>
                </div>

                <label className="block w-full py-2 px-3 rounded-lg bg-white/10 hover:bg-white/15 text-white font-bold text-center cursor-pointer">
                  Load External .VTT Subtitle
                  <input
                    type="file"
                    accept=".vtt"
                    onChange={handleVttUpload}
                    className="hidden"
                  />
                </label>
              </>
            )}

            {activeDrawer === 'episodes' && (
              <>
                {seasonNumbers.length > 1 && (
                  <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar pb-1">
                    {seasonNumbers.map((s) => (
                      <button
                        key={s}
                        type="button"
                        onClick={() => setSelectedDrawerSeason(s)}
                        className={`px-2.5 py-1 rounded-md font-bold shrink-0 cursor-pointer ${
                          selectedDrawerSeason === s
                            ? 'bg-white text-black'
                            : 'bg-white/5 text-white/75'
                        }`}
                      >
                        Season {s}
                      </button>
                    ))}
                  </div>
                )}
                <div className="space-y-1.5">
                  {drawerEpisodes.map((ep) => {
                    const current =
                      ep.season === activeSeason && ep.episode === activeEpisode;
                    return (
                      <button
                        key={`${ep.season}-${ep.episode}`}
                        type="button"
                        onClick={() => {
                          if (!onPlayNextEpisode) return;
                          persistProgress();
                          setActiveDrawer('none');
                          onPlayNextEpisode(ep);
                        }}
                        className={`w-full p-2.5 rounded-xl text-left flex items-center gap-2.5 cursor-pointer transition-colors ${
                          current
                            ? 'bg-[#22C55E]/20 border border-[#22C55E]/60 text-white'
                            : 'bg-white/5 hover:bg-white/10 text-white/85'
                        }`}
                      >
                        <span className="px-2 py-0.5 rounded bg-white text-black font-black text-[11px] shrink-0">
                          E{ep.episode}
                        </span>
                        <div className="min-w-0 flex-1">
                          <p className="font-bold truncate">{ep.title}</p>
                          {ep.durationMin && (
                            <p className="text-[10px] text-white/50">
                              {ep.durationMin}m
                            </p>
                          )}
                        </div>
                        {current && (
                          <span className="text-[10px] font-black text-[#22C55E] shrink-0">
                            PLAYING
                          </span>
                        )}
                      </button>
                    );
                  })}
                </div>
              </>
            )}
          </div>
        </div>
      )}
    </div>
  );
};
