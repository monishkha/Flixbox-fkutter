import {
  CatalogItem,
  getImdbId,
  getTmdbId,
  LiveChannel,
  parseCatalogItem,
  SeriesEpisode,
} from '../types/catalog';

const API_BASE = (import.meta.env.VITE_API_BASE_URL || '/api').replace(/\/+$/, '');
let worldRegionMode = false;

const GLOBAL_BRANDS = new Set([
  'apple',
  'discovery',
  'aha',
]);

/* -------------------------------------------------------------------------- */
/* Fast In-Memory + SessionStorage SWR Cache + Request Deduplication          */
/* -------------------------------------------------------------------------- */
interface CacheEntry<T = unknown> {
  ts: number;
  data: T;
}

const MEMORY_CACHE = new Map<string, CacheEntry>();
const INFLIGHT_MAP = new Map<string, Promise<unknown>>();
const STORAGE_PREFIX = 'flixbox_api_v2:';
const FRESH_TTL_MS = 5 * 60 * 1000; // 5 min fresh
const STALE_TTL_MS = 30 * 60 * 1000; // 30 min stale-while-revalidate

function readCache<T>(key: string): { data: T; fresh: boolean } | null {
  const now = Date.now();
  const mem = MEMORY_CACHE.get(key);
  if (mem) {
    const age = now - mem.ts;
    if (age <= STALE_TTL_MS) {
      return { data: mem.data as T, fresh: age <= FRESH_TTL_MS };
    }
    MEMORY_CACHE.delete(key);
  }

  try {
    const raw = sessionStorage.getItem(STORAGE_PREFIX + key);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as CacheEntry<T>;
    if (!parsed || typeof parsed.ts !== 'number') return null;
    const age = now - parsed.ts;
    if (age > STALE_TTL_MS) {
      sessionStorage.removeItem(STORAGE_PREFIX + key);
      return null;
    }
    MEMORY_CACHE.set(key, parsed);
    return { data: parsed.data, fresh: age <= FRESH_TTL_MS };
  } catch {
    return null;
  }
}

function writeCache<T>(key: string, data: T): void {
  const entry: CacheEntry<T> = { ts: Date.now(), data };
  MEMORY_CACHE.set(key, entry);
  try {
    const serialized = JSON.stringify(entry);
    if (serialized.length < 450_000) {
      sessionStorage.setItem(STORAGE_PREFIX + key, serialized);
    }
  } catch {
    // Ignore storage quota errors cleanly.
  }
}

export function setWorldRegionMode(world: boolean): void {
  worldRegionMode = world;
}

function buildUrl(
  path: string,
  params?: Record<string, string | number | undefined>,
  worldRegionOverride?: boolean,
): string {
  const query = new URLSearchParams();
  const cleanParams: Record<string, string> = {};

  if (params) {
    for (const [k, v] of Object.entries(params)) {
      if (v !== undefined && v !== '') {
        cleanParams[k] = String(v);
      }
    }
  }

  if (path.startsWith('/catalog/')) {
    const useWorld = worldRegionOverride ?? worldRegionMode;
    const brand = (cleanParams.brand ?? '').toLowerCase();
    const isGlobalBrand = GLOBAL_BRANDS.has(brand);

    if (useWorld) {
      delete cleanParams.language;
    }

    if (isGlobalBrand) {
      delete cleanParams.region;
      delete cleanParams.language;
    } else if (useWorld) {
      delete cleanParams.region;
    } else {
      cleanParams.region = 'IN';
    }
  }

  for (const [k, v] of Object.entries(cleanParams)) {
    query.set(k, v);
  }

  const qs = query.toString();
  return `${API_BASE}${path}${qs ? `?${qs}` : ''}`;
}

async function fetchFreshJson<T>(url: string, cacheKey: string): Promise<T> {
  const existing = INFLIGHT_MAP.get(cacheKey);
  if (existing) return existing as Promise<T>;

  const p = (async () => {
    let lastStatus = 0;
    for (let attempt = 0; attempt < 3; attempt++) {
      const res = await fetch(url, {
        headers: { Accept: 'application/json' },
      });
      lastStatus = res.status;
      if (res.status === 429 && attempt < 2) {
        await new Promise((r) => setTimeout(r, 500 * (attempt + 1)));
        continue;
      }
      if (!res.ok) {
        throw new Error(`API HTTP ${res.status}: ${url}`);
      }
      const json = (await res.json()) as T;
      if (
        !(
          json &&
          typeof json === 'object' &&
          'rateLimited' in (json as Record<string, unknown>) &&
          (json as Record<string, unknown>).rateLimited === true
        )
      ) {
        writeCache(cacheKey, json);
      }
      return json;
    }
    throw new Error(`API HTTP ${lastStatus}: ${url}`);
  })().finally(() => {
    INFLIGHT_MAP.delete(cacheKey);
  });

  INFLIGHT_MAP.set(cacheKey, p);
  return p;
}

async function apiGet<T = unknown>(
  path: string,
  params?: Record<string, string | number | undefined>,
  worldRegionOverride?: boolean,
): Promise<T> {
  const url = buildUrl(path, params, worldRegionOverride);
  const cacheKey = url;
  const cached = readCache<T>(cacheKey);

  if (cached) {
    if (!cached.fresh) {
      // Stale-while-revalidate quietly in background
      void fetchFreshJson<T>(url, cacheKey).catch(() => {});
    }
    return cached.data;
  }

  return fetchFreshJson<T>(url, cacheKey);
}

async function apiPost<T = unknown>(
  path: string,
  body: Record<string, unknown>,
  signal?: AbortSignal,
): Promise<T> {
  const timeoutSignal = AbortSignal.timeout(45000);
  const combinedSignal = signal
    ? AbortSignal.any([signal, timeoutSignal])
    : timeoutSignal;

  const res = await fetch(`${API_BASE}${path}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Accept: 'application/json',
    },
    body: JSON.stringify(body),
    signal: combinedSignal,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const errMsg =
      data && typeof data === 'object' && 'error' in data
        ? String((data as Record<string, unknown>).error)
        : `API HTTP ${res.status}`;
    throw new Error(errMsg);
  }
  return data as T;
}

function extractItems(payload: unknown): CatalogItem[] {
  const list = Array.isArray(payload)
    ? payload
    : payload && typeof payload === 'object'
      ? ((payload as Record<string, unknown>).data ??
        (payload as Record<string, unknown>).items ??
        (payload as Record<string, unknown>).results ??
        [])
      : [];

  if (!Array.isArray(list)) return [];
  return list
    .filter((entry): entry is Record<string, unknown> => Boolean(entry && typeof entry === 'object'))
    .map((entry) => parseCatalogItem(entry));
}

export function peekCachedBrowse(
  type: 'movie' | 'series',
  apiBrand: string,
  tab = 'All',
  limit = 0,
  worldRegion?: boolean,
): CatalogItem[] | null {
  const params: Record<string, string | number | undefined> = {
    type,
    brand: apiBrand || 'all',
    tab: tab || 'All',
  };
  if (limit > 0) params.limit = limit;
  const url = buildUrl('/catalog/category', params, worldRegion);
  const cached = readCache<unknown>(url);
  if (!cached) return null;
  const items = extractItems(cached.data);
  return limit > 0 ? items.slice(0, limit) : items;
}

export function peekCachedLanguage(
  type: 'movie' | 'series',
  brand: string,
  language: string,
): CatalogItem[] | null {
  const url = buildUrl(
    '/catalog/category',
    {
      type,
      brand: brand || 'all',
      tab: 'All',
      language,
    },
    false,
  );
  const cached = readCache<unknown>(url);
  if (!cached) return null;
  return extractItems(cached.data);
}

export async function loadDashboardCategories(apiBrand: string): Promise<string[]> {
  try {
    const res = await apiGet<unknown>('/catalog/categories', {
      brand: apiBrand || 'none',
    });
    const list = Array.isArray(res)
      ? res
      : res && typeof res === 'object' && Array.isArray((res as Record<string, unknown>).data)
        ? ((res as Record<string, unknown>).data as unknown[])
        : [];
    const seen = new Set<string>();
    const names: string[] = [];
    for (const entry of list) {
      const label =
        typeof entry === 'string'
          ? entry
          : entry && typeof entry === 'object'
            ? String(
                (entry as Record<string, unknown>).name ??
                  (entry as Record<string, unknown>).label ??
                  '',
              )
            : '';
      if (label && !seen.has(label.toLowerCase())) {
        seen.add(label.toLowerCase());
        names.push(label);
      }
    }
    return names.length > 0 ? names : ['All'];
  } catch {
    return ['All'];
  }
}

export async function loadBrowseData(
  type: 'movie' | 'series',
  apiBrand: string,
  tab = 'All',
  limit = 0,
  worldRegion?: boolean,
): Promise<CatalogItem[]> {
  const params: Record<string, string | number | undefined> = {
    type,
    brand: apiBrand || 'all',
    tab: tab || 'All',
  };
  if (limit > 0) {
    params.limit = limit;
  }
  const data = await apiGet<unknown>('/catalog/category', params, worldRegion);
  const items = extractItems(data);
  return limit > 0 ? items.slice(0, limit) : items;
}

export async function loadLanguageData(
  type: 'movie' | 'series',
  brand: string,
  language: string,
): Promise<CatalogItem[]> {
  const data = await apiGet<unknown>(
    '/catalog/category',
    {
      type,
      brand: brand || 'all',
      tab: 'All',
      language,
    },
    false,
  );
  return extractItems(data);
}

export async function loadBrandLanguageMerged(
  apiBrand: string,
  langCode: string,
): Promise<CatalogItem[]> {
  if (langCode === 'all') {
    const [m, s] = await Promise.all([
      loadBrowseData('movie', apiBrand, 'All', 0).catch(() => []),
      loadBrowseData('series', apiBrand, 'All', 0).catch(() => []),
    ]);
    return [...m, ...s];
  }
  const [m, s] = await Promise.all([
    loadLanguageData('movie', apiBrand, langCode).catch(() => []),
    loadLanguageData('series', apiBrand, langCode).catch(() => []),
  ]);
  return [...m, ...s];
}

export const ALL_OTT_BRANDS = [
  'netflix',
  'prime',
  'jiohotstar',
  'zee5',
  'apple',
  'sonyliv',
  'discovery',
  'aha',
] as const;

export function peekCachedOttIndia(
  type: 'movie' | 'series',
  apiBrand: string,
): CatalogItem[] | null {
  const brand = apiBrand || 'all';
  const hi = peekCachedLanguage(type, brand, 'hi') ?? [];
  const te = peekCachedLanguage(type, brand, 'te') ?? [];
  const ta = peekCachedLanguage(type, brand, 'ta') ?? [];
  const ml = peekCachedLanguage(type, brand, 'ml') ?? [];
  const combined = [...hi, ...ta, ...te, ...ml];
  if (combined.length === 0) return null;
  const seen = new Set<string>();
  return combined.filter((item) => {
    const k = `${item.type}:${getTmdbId(item) || item.id || item.title.toLowerCase()}`;
    if (seen.has(k)) return false;
    seen.add(k);
    return true;
  });
}

export async function loadOttIndiaCatalog(
  type: 'movie' | 'series',
  apiBrand: string,
): Promise<CatalogItem[]> {
  const brand = apiBrand || 'all';
  const langs = ['hi', 'ta', 'te', 'ml'];
  const batches = await Promise.all(
    langs.map((l) => loadLanguageData(type, brand, l).catch(() => [])),
  );
  const merged = batches.flat();
  const seen = new Set<string>();
  const deduped = merged.filter((item) => {
    const k = `${item.type}:${getTmdbId(item) || item.id || item.title.toLowerCase()}`;
    if (seen.has(k)) return false;
    seen.add(k);
    return true;
  });

  if (deduped.length >= 12) return deduped;

  const fallback = await loadBrowseData(type, brand, 'All', 0, false).catch(() => []);
  for (const item of fallback) {
    const k = `${item.type}:${getTmdbId(item) || item.id || item.title.toLowerCase()}`;
    if (!seen.has(k)) {
      seen.add(k);
      deduped.push(item);
    }
  }
  return deduped;
}

export async function loadAllIndianLanguages(apiBrand: string): Promise<CatalogItem[]> {
  const langs = ['hi', 'te', 'ta', 'ml'];
  const brand = apiBrand || 'none';
  const requests = langs.flatMap((l) => [
    loadLanguageData('movie', brand, l).catch(() => []),
    loadLanguageData('series', brand, l).catch(() => []),
  ]);
  const results = await Promise.all(requests);
  const merged = results.flat();
  const seen = new Set<string>();
  return merged.filter((item) => {
    const key = `${item.type}:${getTmdbId(item) || item.title.toLowerCase()}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

export function peekUnifiedCatalogCaches(worldRegion: boolean): CatalogItem[][] {
  const lists: CatalogItem[][] = [
    peekCachedBrowse('movie', 'all', 'All', 0, worldRegion) ?? [],
    peekCachedBrowse('series', 'all', 'All', 0, worldRegion) ?? [],
    peekCachedBrowse('movie', 'none', 'All', 0, worldRegion) ?? [],
    peekCachedBrowse('series', 'none', 'All', 0, worldRegion) ?? [],
    peekCachedLanguage('movie', 'none', 'hi') ?? [],
    peekCachedLanguage('series', 'none', 'hi') ?? [],
    peekCachedLanguage('movie', 'none', 'te') ?? [],
    peekCachedLanguage('series', 'none', 'te') ?? [],
    peekCachedLanguage('movie', 'all', 'hi') ?? [],
    peekCachedLanguage('series', 'all', 'hi') ?? [],
    peekCachedLanguage('movie', 'all', 'te') ?? [],
    peekCachedLanguage('series', 'all', 'te') ?? [],
  ];
  for (const brand of ALL_OTT_BRANDS) {
    lists.push(peekCachedBrowse('movie', brand, 'All', 0, worldRegion) ?? []);
    lists.push(peekCachedBrowse('series', brand, 'All', 0, worldRegion) ?? []);
  }
  return lists.filter((l) => l.length > 0);
}

export async function loadAllOttAndNonOttCatalogs(
  worldRegion: boolean,
  onBatch: (items: CatalogItem[]) => void,
): Promise<number> {
  let foundCount = 0;
  const emit = (batch: CatalogItem[]) => {
    if (batch.length > 0) {
      foundCount += batch.length;
      onBatch(batch);
    }
  };

  // 1. Primary unified ('all') + dedicated Non-OTT ('none') feeds paint immediately (4 requests)
  const primaryJobs = [
    loadBrowseData('movie', 'all', 'All', 0, worldRegion).then(emit).catch(() => {}),
    loadBrowseData('series', 'all', 'All', 0, worldRegion).then(emit).catch(() => {}),
    loadBrowseData('movie', 'none', 'All', 0, worldRegion).then(emit).catch(() => {}),
    loadBrowseData('series', 'none', 'All', 0, worldRegion).then(emit).catch(() => {}),
  ];

  // 2. Lazy queue for OTT & regional feeds so we never trigger HTTP 429 burst limits
  const lazyTasks: Array<() => Promise<void>> = [
    ...ALL_OTT_BRANDS.flatMap((brand) => [
      () => loadBrowseData('movie', brand, 'All', 0, worldRegion).then(emit).catch(() => {}),
      () => loadBrowseData('series', brand, 'All', 0, worldRegion).then(emit).catch(() => {}),
    ]),
    ...['hi', 'te', 'ta', 'ml'].flatMap((lang) => [
      () => loadLanguageData('movie', 'none', lang).then(emit).catch(() => {}),
      () => loadLanguageData('series', 'none', lang).then(emit).catch(() => {}),
      () => loadLanguageData('movie', 'all', lang).then(emit).catch(() => {}),
      () => loadLanguageData('series', 'all', lang).then(emit).catch(() => {}),
    ]),
  ];

  const runBatched = async (concurrency = 3, pauseMs = 160) => {
    for (let i = 0; i < lazyTasks.length; i += concurrency) {
      const slice = lazyTasks.slice(i, i + concurrency);
      await Promise.allSettled(slice.map((fn) => fn()));
      if (i + concurrency < lazyTasks.length) {
        await new Promise((r) => setTimeout(r, pauseMs));
      }
    }
  };

  await Promise.allSettled(primaryJobs);

  // If primary didn't return anything yet, wait for OTT/regional before declaring error
  if (foundCount === 0) {
    await runBatched(3, 140);
  } else {
    void runBatched(3, 180);
  }

  return foundCount;
}

let prefetchStarted = false;
export function warmTopPlatformsCache(
  brands: string[],
  worldRegion: boolean,
): void {
  if (prefetchStarted) return;
  prefetchStarted = true;

  // Low-priority staggered background warming so the active tab isn't slowed down
  const queue = [...brands.filter(Boolean)];
  const step = async () => {
    const brand = queue.shift();
    if (!brand) return;
    try {
      await Promise.allSettled([
        loadBrowseData('movie', brand, 'All', 0, worldRegion),
        loadBrowseData('series', brand, 'All', 0, worldRegion),
      ]);
    } catch {
      // ignore background errors
    }
    if (queue.length > 0) {
      window.setTimeout(() => {
        void step();
      }, 280);
    }
  };

  window.setTimeout(() => {
    void step();
  }, 1600);
}

export async function searchMovies(
  query: string,
  skip = 0,
  limit = 24,
): Promise<CatalogItem[]> {
  const data = await apiGet<unknown>('/catalog/search', {
    query,
    skip,
    limit,
  });
  return extractItems(data).slice(0, limit);
}

function parseSeasonNum(val: unknown, fallback: number): number {
  if (val === undefined || val === null || val === '') return fallback;
  const n = Number(val);
  return Number.isFinite(n) && n >= 0 ? n : fallback;
}

function parseEpisodeObj(
  ep: Record<string, unknown>,
  fallbackSeason: number,
  fallbackEpNum = 1,
): SeriesEpisode {
  const season = parseSeasonNum(ep.season ?? ep.season_number, fallbackSeason);
  const epRaw = Number(ep.episode ?? ep.episode_number ?? fallbackEpNum);
  const episode = Number.isFinite(epRaw) && epRaw > 0 ? epRaw : fallbackEpNum;
  const rawTitle = String(ep.title ?? ep.name ?? '').trim();
  const title =
    rawTitle && !rawTitle.includes('${') && !rawTitle.includes('{episode}')
      ? rawTitle
      : `Episode ${episode}`;
  return {
    season,
    episode,
    title,
    overview: String(ep.overview ?? ep.description ?? ''),
    thumbnail: String(ep.still_path ?? ep.thumbnail ?? ep.image ?? ''),
    url: String(ep.url ?? ep.link ?? ''),
    durationMin: Number(ep.runtime) || undefined,
  };
}

export async function loadSeriesDetail(
  item: CatalogItem,
): Promise<{ seasons: number[]; episodes: SeriesEpisode[] }> {
  const raw = item.raw ?? {};
  const episodes: SeriesEpisode[] = [];
  const seenEp = new Set<string>();

  const pushUniqueEp = (ep: SeriesEpisode) => {
    const k = `${ep.season}:${ep.episode}`;
    if (seenEp.has(k)) return;
    seenEp.add(k);
    episodes.push(ep);
  };

  if (Array.isArray(raw.seasons)) {
    for (const sVal of raw.seasons) {
      if (!sVal || typeof sVal !== 'object') continue;
      const sObj = sVal as Record<string, unknown>;
      const sNum = parseSeasonNum(sObj.season_number ?? sObj.season, 1);
      if (Array.isArray(sObj.episodes) && sObj.episodes.length > 0) {
        sObj.episodes.forEach((epVal, idx) => {
          if (epVal && typeof epVal === 'object') {
            pushUniqueEp(
              parseEpisodeObj(epVal as Record<string, unknown>, sNum, idx + 1),
            );
          }
        });
      } else {
        const count = Number(sObj.episode_count ?? 0);
        if (sNum > 0 && Number.isFinite(count) && count > 0) {
          const capped = Math.min(Math.floor(count), 50);
          for (let eNum = 1; eNum <= capped; eNum++) {
            pushUniqueEp({
              season: sNum,
              episode: eNum,
              title: `Episode ${eNum}`,
              overview: String(sObj.overview ?? ''),
              thumbnail: String(sObj.poster_path ?? item.backdropPath ?? item.posterPath ?? ''),
              url: '',
            });
          }
        }
      }
    }
  }

  if (episodes.length === 0 && Array.isArray(raw.episodes)) {
    raw.episodes.forEach((epVal, idx) => {
      if (epVal && typeof epVal === 'object') {
        pushUniqueEp(
          parseEpisodeObj(epVal as Record<string, unknown>, 1, idx + 1),
        );
      }
    });
  }

  if (episodes.length === 0 && Array.isArray(raw.videos)) {
    raw.videos.forEach((epVal, idx) => {
      if (epVal && typeof epVal === 'object') {
        pushUniqueEp(
          parseEpisodeObj(epVal as Record<string, unknown>, 1, idx + 1),
        );
      }
    });
  }

  // Fallback synthesis when upstream gives season/episode totals without episode objects
  if (episodes.length === 0) {
    const totalSeasons = Math.min(Math.max(Number(raw.number_of_seasons ?? 1) || 1, 1), 10);
    const totalEps = Number(raw.number_of_episodes ?? 0);
    const perSeason = totalEps > 0 ? Math.min(Math.max(Math.ceil(totalEps / totalSeasons), 1), 24) : 10;
    for (let s = 1; s <= totalSeasons; s++) {
      for (let e = 1; e <= perSeason; e++) {
        pushUniqueEp({
          season: s,
          episode: e,
          title: `Episode ${e}`,
          overview: item.overview || '',
          thumbnail: item.backdropPath || item.posterPath || '',
          url: '',
        });
      }
    }
  }

  const regular = episodes.filter((e) => e.season > 0);
  const finalEpisodes = regular.length > 0 ? regular : episodes;
  const seasons = Array.from(new Set(finalEpisodes.map((e) => e.season))).sort(
    (a, b) => a - b,
  );
  return { seasons, episodes: finalEpisodes };
}

export async function loadLiveTvChannels(): Promise<LiveChannel[]> {
  const data = await apiGet<Record<string, unknown>>('/live-tv/channels');
  const rawList = Array.isArray(data)
    ? data
    : Array.isArray(data.channels)
      ? data.channels
      : Array.isArray(data.data)
        ? data.data
        : [];

  return rawList
    .filter((entry): entry is Record<string, unknown> => Boolean(entry && typeof entry === 'object'))
    .map((ch, idx) => {
      const streamUrl = String(ch.streamUrl ?? ch.url ?? '').trim();
      return {
        id: String(ch.id ?? `ch-${idx}`),
        name: String(ch.name ?? 'Live Channel'),
        category: String(ch.category ?? 'General'),
        logo: String(ch.logo ?? ''),
        streamUrl,
        url: streamUrl,
      };
    })
    .filter((ch) => Boolean(ch.url));
}

export interface PlaybackCandidate {
  url: string;
  directUrl: string;
  label: string;
  quality: string;
  languages: string[];
  contentType?: string;
  headers?: Record<string, unknown>;
  isHls: boolean;
  isMkv?: boolean;
  hasUnsupportedAudio?: boolean;
  isAudioFixed?: boolean;
  score?: number;
  isRelayFallback?: boolean;
  subtitles?: Array<{ url: string; lang: string }>;
}

function encodeB64UrlUtf8(obj: Record<string, string>): string {
  try {
    const json = JSON.stringify(obj);
    const bytes = new TextEncoder().encode(json);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) {
      bin += String.fromCharCode(bytes[i]);
    }
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  } catch {
    return '';
  }
}

export interface StreamAudioTrackInfo {
  index: number;
  lang: string;
  title: string;
  codec: string;
  channels: number;
}

export interface StreamMediaInfo {
  ok: boolean;
  durationSec: number;
  formatName: string;
  isMkv: boolean;
  isHls: boolean;
  videoCodec: string;
  audioCodec: string;
  needsRemux: boolean;
  needsVideoTranscode: boolean;
  audioTracks: StreamAudioTrackInfo[];
}

export function buildStreamProxyUrl(
  rawUrl: string,
  headers?: Record<string, unknown>,
  opts?: {
    compat?: boolean;
    audioFix?: boolean;
    startSec?: number;
    audioIdx?: number;
    vtranscode?: boolean;
  },
): string {
  const qs = new URLSearchParams({ url: rawUrl });
  if (headers && typeof headers === 'object') {
    const clean: Record<string, string> = {};
    for (const [k, v] of Object.entries(headers)) {
      if (typeof v === 'string' && v.trim()) {
        clean[k] = v.trim();
      }
    }
    if (Object.keys(clean).length > 0) {
      const encoded = encodeB64UrlUtf8(clean);
      if (encoded) qs.set('h', encoded);
    }
  }
  if (opts?.compat || opts?.audioFix) {
    qs.set('compat', '1');
    if (opts.startSec && opts.startSec > 1) {
      qs.set('start', String(Math.floor(opts.startSec)));
    }
    if (typeof opts.audioIdx === 'number' && opts.audioIdx >= 0) {
      qs.set('audioIdx', String(Math.floor(opts.audioIdx)));
    }
    if (opts.vtranscode) {
      qs.set('vtranscode', '1');
    }
  }
  return `${API_BASE}/stream-proxy?${qs.toString()}`;
}

export async function fetchStreamInfo(
  rawUrl: string,
  headers?: Record<string, unknown>,
  signal?: AbortSignal,
): Promise<StreamMediaInfo | null> {
  const qs = new URLSearchParams({ url: rawUrl });
  if (headers && typeof headers === 'object') {
    const clean: Record<string, string> = {};
    for (const [k, v] of Object.entries(headers)) {
      if (typeof v === 'string' && v.trim()) {
        clean[k] = v.trim();
      }
    }
    if (Object.keys(clean).length > 0) {
      const encoded = encodeB64UrlUtf8(clean);
      if (encoded) qs.set('h', encoded);
    }
  }
  try {
    const timeoutSignal = AbortSignal.timeout(8500);
    const combinedSignal = signal
      ? AbortSignal.any([signal, timeoutSignal])
      : timeoutSignal;
    const res = await fetch(`${API_BASE}/stream-info?${qs.toString()}`, {
      headers: { Accept: 'application/json' },
      signal: combinedSignal,
    });
    if (!res.ok) return null;
    const json = (await res.json()) as StreamMediaInfo;
    return json?.ok ? json : null;
  } catch {
    return null;
  }
}

interface RawPlaybackSource {
  url?: unknown;
  provider?: unknown;
  quality?: unknown;
  languages?: unknown;
  language?: unknown;
  audio?: unknown;
  title?: unknown;
  subtitles?: unknown;
  contentType?: unknown;
  description?: unknown;
  headers?: unknown;
  status?: unknown;
  verified?: unknown;
  _alive?: unknown;
  _mismatch?: unknown;
  _resolvedFilename?: unknown;
  _latencyMs?: unknown;
  _detectedFormat?: unknown;
}

interface MediaMatchCriteria {
  title: string;
  year?: string;
  isSeries: boolean;
  season?: number;
  episode?: number;
}

function sourceMatchesMedia(
  src: RawPlaybackSource,
  _req?: MediaMatchCriteria,
): boolean {
  return src._alive !== false && src._mismatch !== true;
}

const LANGUAGE_PATTERNS: Array<{ name: string; regex: RegExp }> = [
  { name: 'Hindi', regex: /\b(hindi|hin)\b/i },
  { name: 'English', regex: /\b(english|eng)\b/i },
  { name: 'Tamil', regex: /\b(tamil|tam)\b/i },
  { name: 'Telugu', regex: /\b(telugu|tel)\b/i },
  { name: 'Malayalam', regex: /\b(malayalam|mal)\b/i },
  { name: 'Kannada', regex: /\b(kannada|kan)\b/i },
  { name: 'Bengali', regex: /\b(bengali|bangla|ben)\b/i },
  { name: 'Marathi', regex: /\b(marathi|mar)\b/i },
  { name: 'Punjabi', regex: /\b(punjabi|pan)\b/i },
  { name: 'Gujarati', regex: /\b(gujarati|guj)\b/i },
  { name: 'Urdu', regex: /\b(urdu|urd)\b/i },
  { name: 'Spanish', regex: /\b(spanish|espanol|spa)\b/i },
  { name: 'French', regex: /\b(french|francais|fre|fra)\b/i },
  { name: 'Japanese', regex: /\b(japanese|jpn)\b/i },
  { name: 'Korean', regex: /\b(korean|kor)\b/i },
  { name: 'German', regex: /\b(german|deutsch|ger|deu)\b/i },
  { name: 'Arabic', regex: /\b(arabic|ara)\b/i },
  { name: 'Portuguese', regex: /\b(portuguese|por)\b/i },
  { name: 'Italian', regex: /\b(italian|ita)\b/i },
  { name: 'Russian', regex: /\b(russian|rus)\b/i },
  { name: 'Chinese', regex: /\b(chinese|mandarin|cantonese|chi|zho)\b/i },
  { name: 'Indonesian', regex: /\b(indonesian|ind)\b/i },
  { name: 'Thai', regex: /\b(thai|tha)\b/i },
  { name: 'Turkish', regex: /\b(turkish|tur)\b/i },
];

const ISO_LANG_MAP: Record<string, string> = {
  hi: 'Hindi',
  hin: 'Hindi',
  en: 'English',
  eng: 'English',
  ta: 'Tamil',
  tam: 'Tamil',
  te: 'Telugu',
  tel: 'Telugu',
  ml: 'Malayalam',
  mal: 'Malayalam',
  kn: 'Kannada',
  kan: 'Kannada',
  bn: 'Bengali',
  ben: 'Bengali',
  mr: 'Marathi',
  mar: 'Marathi',
  pa: 'Punjabi',
  pan: 'Punjabi',
  gu: 'Gujarati',
  guj: 'Gujarati',
  ur: 'Urdu',
  urd: 'Urdu',
  es: 'Spanish',
  spa: 'Spanish',
  fr: 'French',
  fre: 'French',
  fra: 'French',
  ja: 'Japanese',
  jpn: 'Japanese',
  ko: 'Korean',
  kor: 'Korean',
  de: 'German',
  ger: 'German',
  deu: 'German',
  ar: 'Arabic',
  ara: 'Arabic',
  pt: 'Portuguese',
  por: 'Portuguese',
  it: 'Italian',
  ita: 'Italian',
  ru: 'Russian',
  rus: 'Russian',
  zh: 'Chinese',
  chi: 'Chinese',
  zho: 'Chinese',
  id: 'Indonesian',
  ind: 'Indonesian',
  th: 'Thai',
  tha: 'Thai',
  tr: 'Turkish',
  tur: 'Turkish',
  nl: 'Dutch',
  dut: 'Dutch',
  nld: 'Dutch',
};

export function normalizeLanguageDisplay(raw: string): string | null {
  const cleaned = raw
    .replace(/\[[^\]]*\]/g, ' ')
    .replace(/\.(srt|vtt|ass|ssa)$/i, '')
    .trim();
  if (!cleaned) return null;
  const code = cleaned.toLowerCase().split(/[-_\s]/)[0];
  if (ISO_LANG_MAP[code]) return ISO_LANG_MAP[code];
  for (const { name, regex } of LANGUAGE_PATTERNS) {
    if (regex.test(cleaned)) return name;
  }
  return null;
}

function canonicalizeLanguages(langs: string[]): string[] {
  const rank = (l: string): number => {
    const low = l.toLowerCase();
    if (low === 'hindi') return 0;
    if (low === 'english') return 1;
    if (low === 'tamil') return 2;
    if (low === 'telugu') return 3;
    if (low === 'malayalam') return 4;
    if (low === 'kannada') return 5;
    if (low === 'bengali') return 6;
    if (low === 'marathi') return 7;
    if (low === 'punjabi') return 8;
    return 20;
  };
  return [...langs].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
}

function getLanguagePriorityScore(languages: string[], metaText = ''): number {
  const lower = languages.map((l) => l.toLowerCase());
  const hasHindi = lower.includes('hindi');
  const hasEnglish = lower.includes('english');
  if (hasHindi && hasEnglish) return 3000;
  if (hasHindi) return 2000;
  if (/\boriginal\b/i.test(metaText)) return 1400;
  if (hasEnglish) return 1000;
  return lower.length > 0 ? 200 : 0;
}

function isPlaceholderErrorSource(src: RawPlaybackSource): boolean {
  const url = String(src.url ?? '').toLowerCase();
  const meta = `${String(src.description ?? '')} ${String(src.title ?? '')}`.toLowerCase();
  return (
    url.includes('pengu.uk/signin') ||
    meta.includes('authentication is missing') ||
    meta.includes('invalid, or revoked') ||
    meta.includes('select this stream to')
  );
}

function extractLanguagesFromSource(src: RawPlaybackSource): string[] {
  const langs: string[] = [];
  const addLang = (l: string | null) => {
    if (l && !langs.includes(l)) langs.push(l);
  };

  if (Array.isArray(src.languages)) {
    for (const entry of src.languages) {
      if (typeof entry === 'string') {
        addLang(normalizeLanguageDisplay(entry) ?? (entry.trim() || null));
      }
    }
  }
  if (typeof src.language === 'string' && src.language.trim()) {
    addLang(normalizeLanguageDisplay(src.language));
  }
  if (Array.isArray(src.audio)) {
    for (const entry of src.audio) {
      if (typeof entry === 'string') {
        addLang(normalizeLanguageDisplay(entry));
      }
    }
  }

  let safeUrlPath = '';
  try {
    safeUrlPath = decodeURIComponent(String(src.url ?? '')).replace(/[._/+&-]+/g, ' ');
  } catch {
    safeUrlPath = String(src.url ?? '').replace(/[._/+&-]+/g, ' ');
  }

  const metaText = [src.description, src.title, src.provider, safeUrlPath]
    .filter((v) => typeof v === 'string')
    .join(' ');

  if (metaText) {
    for (const { name, regex } of LANGUAGE_PATTERNS) {
      if (regex.test(metaText)) addLang(name);
    }
    if (
      /\bdual[\s._-]*audio\b/i.test(metaText) ||
      /\bhin(?:di)?[\s._+/-]+eng(?:lish)?\b/i.test(metaText)
    ) {
      addLang('Hindi');
      addLang('English');
    } else if (langs.length === 0 && /\bmulti[\s._-]*audio\b/i.test(metaText)) {
      addLang('Multi-Audio');
    }
  }

  return canonicalizeLanguages(langs);
}

function extractCleanQuality(src: RawPlaybackSource): string {
  const combined = [src.quality, src.description, src.title, src.url]
    .filter((v) => typeof v === 'string')
    .join(' ');
  if (/\b(2160p?|4k|uhd)\b/i.test(combined)) return '2160p (4K)';
  if (/\b1440p?\b/i.test(combined)) return '1440p';
  if (/\b1080p?\b/i.test(combined)) return '1080p';
  if (/\b720p?\b/i.test(combined)) return '720p';
  if (/\b480p?\b/i.test(combined)) return '480p';
  if (/\b360p?\b/i.test(combined)) return '360p';
  const q = String(src.quality ?? '').trim();
  return /^(?:hd|fhd|uhd|sd|web-dl|bluray|\d{3,4}p)$/i.test(q) ? q : 'Auto HD';
}

function formatQualityWithLanguages(quality: string, languages: string[]): string {
  return languages.length > 0
    ? `${quality} (${languages.join(', ')})`
    : quality;
}

function extractSubtitlesFromSource(
  rawSubs: unknown,
  headers?: Record<string, unknown>,
): Array<{ url: string; lang: string }> {
  if (!Array.isArray(rawSubs)) return [];
  const out: Array<{ url: string; lang: string }> = [];
  const seen = new Set<string>();
  for (const sub of rawSubs) {
    if (!sub || typeof sub !== 'object') continue;
    const obj = sub as Record<string, unknown>;
    const rawUrl = String(obj.url ?? obj.src ?? obj.file ?? '').trim();
    if (!/^https?:\/\//i.test(rawUrl)) continue;
    const langLabel =
      normalizeLanguageDisplay(String(obj.lang ?? obj.language ?? obj.label ?? '')) ??
      normalizeLanguageDisplay(rawUrl) ??
      'Subtitles';
    const proxied = buildStreamProxyUrl(rawUrl, headers);
    const dedupKey = `${langLabel}:${rawUrl}`;
    if (seen.has(dedupKey)) continue;
    seen.add(dedupKey);
    out.push({ url: proxied, lang: langLabel });
  }
  return out;
}

function isHlsStream(url: string, contentType: string): boolean {
  const u = url.toLowerCase();
  const ct = contentType.toLowerCase();
  return (
    ct.includes('mpegurl') ||
    ct.includes('m3u8') ||
    /\.m3u8(\?|$)/i.test(u)
  );
}

function isMkvStream(url: string, contentType: string, metaText: string): boolean {
  const u = url.toLowerCase();
  const ct = contentType.toLowerCase();
  return (
    ct.includes('matroska') ||
    ct.includes('mkv') ||
    /\.mkv(\?|$)/i.test(u) ||
    metaText.toLowerCase().includes('.mkv')
  );
}

function hasLikelyUnsupportedAudioCodec(metaText: string): boolean {
  const low = metaText.toLowerCase();
  const explicitlyAac = /\b(aac|mp4a|opus|2\.0|stereo)\b/.test(low);
  if (explicitlyAac) return false;
  if (/\b(dd\+|ddp[\s._-]*5\.1|ddp|dd[\s._-]*5\.1|eac3|e-ac-3|ac3|ac-3|dts|truehd|atmos)\b/.test(low)) {
    return true;
  }
  if (/\b5\.1\b/.test(low)) {
    return true;
  }
  return false;
}

function parseFileSizeGb(metaText: string): number | null {
  const m = metaText.match(/(\d+(?:\.\d+)?)\s*(gb|mb)\b/i);
  if (!m) return null;
  const val = Number(m[1]);
  if (!Number.isFinite(val)) return null;
  return m[2].toLowerCase() === 'gb' ? val : val / 1024;
}

function evaluateSourceCompatibility(src: RawPlaybackSource, langs: string[]): {
  score: number;
  isMkv: boolean;
  hasUnsupportedAudio: boolean;
} {
  const url = String(src.url ?? '').toLowerCase();
  const ct = String(src.contentType ?? '').toLowerCase();
  const desc = String(src.description ?? '').toLowerCase();
  const title = String(src.title ?? '').toLowerCase();
  const quality = String(src.quality ?? '').toLowerCase();
  const detectedFormat = String(src._detectedFormat ?? '').toLowerCase();
  const combinedMeta = `${desc} ${title} ${url}`;

  const hls = detectedFormat === 'hls' || isHlsStream(url, ct);
  const mkv = !hls && (detectedFormat === 'mkv' || isMkvStream(url, ct, combinedMeta));
  const mp4 =
    !hls &&
    !mkv &&
    (detectedFormat === 'mp4' || ct.includes('video/mp4') || /\.mp4(\?|$)/i.test(url));
  const webm = !hls && !mkv && (ct.includes('video/webm') || /\.webm(\?|$)/i.test(url));
  const unsupportedAudio = hasLikelyUnsupportedAudioCodec(combinedMeta);

  // Container score dominates so browser-audio streams (HLS/MP4/WebM) ALWAYS rank above MKV
  let score = 0;
  if (src._alive === false) {
    score -= 50_000;
  } else if (src._alive === true) {
    score += 2_000;
    const lat = Number(src._latencyMs);
    if (Number.isFinite(lat) && lat >= 0) {
      score += Math.max(0, Math.round(600 - Math.min(600, lat / 2)));
    }
  }

  if (hls) score += 12_000;
  else if (mp4) score += 10_500;
  else if (webm) score += 9_500;
  else if (mkv) score += 0;
  else if (ct.includes('octet-stream')) score += 2_000;
  else score += 4_500;

  if (unsupportedAudio) {
    score -= 3_800;
  } else if (/\b(aac|mp4a|opus|2\.0|stereo)\b/.test(combinedMeta)) {
    score += 700;
  }

  if (/\b(hevc|h\.265|x265|10bit|dolby[\s._-]*vision|\bdv\b)\b/.test(combinedMeta)) {
    score -= 4_500;
  } else if (/\b(x264|avc|h\.264)\b/.test(combinedMeta)) {
    score += 350;
  }

  // Prefer fast, reasonably sized files over 10GB-35GB remuxes that buffer endlessly
  const sizeGb = parseFileSizeGb(combinedMeta);
  if (sizeGb !== null) {
    if (sizeGb > 10) score -= 2_500;
    else if (sizeGb > 5) score -= 1_200;
    else if (sizeGb <= 2.6) score += 500;
  }

  // Prefer fast streaming CDNs over slow MKV hosts
  if (
    url.includes('hakunaymatata') ||
    url.includes('bakayaro') ||
    url.includes('flonub') ||
    url.includes('b-cdn.net') ||
    url.includes('r2.dev')
  ) {
    score += 400;
  }
  if (url.includes('googleusercontent.com') && src._alive !== true) score -= 2_500;
  if (mkv && url.includes('plavio.site')) score -= 900;
  if (mkv && url.includes('pixeldrain')) score -= 150;

  // Language preference within browser-playable tier
  score += getLanguagePriorityScore(langs, combinedMeta);

  // Quality tie-breaker
  if (quality.includes('1080')) score += 120;
  else if (quality.includes('720')) score += 110;
  else if (quality.includes('4k') || quality.includes('2160')) score += 40;
  else if (quality.includes('480')) score += 60;

  if (src.verified === true) score += 40;
  if (src.status === 200 || src.status === 206) score += 20;

  return { score, isMkv: mkv, hasUnsupportedAudio: unsupportedAudio };
}

function scorePlaybackCandidate(c: PlaybackCandidate): number {
  if (typeof c.score === 'number') return c.score;
  const url = c.directUrl.toLowerCase();
  const ct = (c.contentType ?? '').toLowerCase();
  const mkv = c.isMkv ?? (!c.isHls && isMkvStream(url, ct, url));
  let score = getLanguagePriorityScore(c.languages, c.label);

  if (c.isHls || isHlsStream(url, ct)) score += 12_000;
  else if (!mkv && (ct.includes('video/mp4') || /\.mp4(\?|$)/i.test(url))) score += 10_500;
  else if (!mkv && (ct.includes('video/webm') || /\.webm(\?|$)/i.test(url))) score += 9_500;
  else if (!mkv) score += 4_500;

  if (c.hasUnsupportedAudio) score -= 3_800;
  if (c.quality.includes('1080')) score += 120;
  else if (c.quality.includes('720')) score += 110;
  else if (c.quality.includes('4K') || c.quality.includes('2160')) score += 40;

  return score;
}

function buildCandidatesFromSources(
  sources: RawPlaybackSource[],
  topLevelSubs?: unknown,
  matchCriteria?: MediaMatchCriteria,
): PlaybackCandidate[] {
  const valid = sources.filter(
    (s) =>
      typeof s?.url === 'string' &&
      /^https?:\/\//i.test(String(s.url)) &&
      !isPlaceholderErrorSource(s) &&
      sourceMatchesMedia(s, matchCriteria),
  );
  const aliveOrUnprobed = valid.filter((s) => s._alive !== false);
  if (aliveOrUnprobed.length === 0) return [];
  const pool = aliveOrUnprobed;

  const scored = pool.map((s) => {
    const langs = extractLanguagesFromSource(s);
    const compat = evaluateSourceCompatibility(s, langs);
    return { s, langs, compat };
  });
  scored.sort((a, b) => b.compat.score - a.compat.score);

  const out: PlaybackCandidate[] = [];
  const seenUrls = new Set<string>();
  const labelCounts = new Map<string, number>();

  for (const { s, langs, compat } of scored) {
    const rawUrl = String(s.url).trim();
    if (!rawUrl || seenUrls.has(rawUrl)) continue;
    seenUrls.add(rawUrl);

    const ct = String(s.contentType ?? '');
    const hls = String(s._detectedFormat ?? '').toLowerCase() === 'hls' || isHlsStream(rawUrl, ct);
    const hdrObj =
      s.headers && typeof s.headers === 'object'
        ? (s.headers as Record<string, unknown>)
        : undefined;
    const quality = extractCleanQuality(s);
    const label = formatQualityWithLanguages(quality, langs);

    // Keep source list tight and focused (max 2 per label, max 6 total) so failover never stalls on dead mirrors
    const countForLabel = labelCounts.get(label) ?? 0;
    if (countForLabel >= 2 || out.length >= 6) continue;
    labelCounts.set(label, countForLabel + 1);

    // Always route through same-origin /api/stream-proxy so CORS, Referer headers, Content-Disposition: attachment, and Range requests work reliably in all browsers
    const proxyUrl = buildStreamProxyUrl(rawUrl, hdrObj);
    const subtitles = extractSubtitlesFromSource(s.subtitles ?? topLevelSubs, hdrObj);

    out.push({
      url: proxyUrl,
      directUrl: rawUrl,
      label,
      quality,
      languages: langs,
      contentType: ct || undefined,
      headers: hdrObj,
      isHls: hls,
      isMkv: compat.isMkv,
      hasUnsupportedAudio: compat.hasUnsupportedAudio,
      score: compat.score,
      isRelayFallback: false,
      subtitles: subtitles.length > 0 ? subtitles : undefined,
    });
  }

  return out;
}

const PLAYBACK_CANDIDATE_CACHE = new Map<
  string,
  { ts: number; data: PlaybackCandidate[]; fullResolved?: boolean }
>();
const PLAYBACK_INFLIGHT = new Map<string, Promise<PlaybackCandidate[]>>();
const BACKGROUND_SOURCES_INFLIGHT = new Map<string, Promise<PlaybackCandidate[]>>();
const BACKGROUND_LISTENERS = new Map<
  string,
  Set<(fullList: PlaybackCandidate[], isFinal: boolean) => void>
>();
const PLAYBACK_CACHE_TTL_MS = 10 * 60 * 1000;
const WARMED_STREAM_URLS = new Set<string>();

function addBackgroundListener(
  key: string,
  cb?: (fullList: PlaybackCandidate[], isFinal: boolean) => void,
): void {
  if (!cb) return;
  let set = BACKGROUND_LISTENERS.get(key);
  if (!set) {
    set = new Set();
    BACKGROUND_LISTENERS.set(key, set);
  }
  set.add(cb);
}

function notifyBackgroundListeners(
  key: string,
  fullList: PlaybackCandidate[],
  isFinal: boolean,
): void {
  const set = BACKGROUND_LISTENERS.get(key);
  if (!set || set.size === 0) return;
  for (const cb of Array.from(set)) {
    try {
      cb(fullList, isFinal);
    } catch {
      // ignore subscriber error
    }
  }
  if (isFinal) {
    BACKGROUND_LISTENERS.delete(key);
  }
}

function playbackCacheKey(
  item: CatalogItem,
  isSeries: boolean,
  season?: number,
  episode?: number,
): string {
  const id = getImdbId(item) || getTmdbId(item) || item.id || item.title.toLowerCase();
  const titleSlug = item.title.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  return `v2:${id}:${isSeries ? 'tv' : 'movie'}:${season ?? ''}:${episode ?? ''}:${titleSlug}`;
}

export function warmTopCandidateStream(candidate: PlaybackCandidate | undefined): void {
  if (!candidate || WARMED_STREAM_URLS.has(candidate.url)) return;
  if (!candidate.url.startsWith('/api/')) return;
  WARMED_STREAM_URLS.add(candidate.url);
  if (candidate.isHls) {
    void fetch(candidate.url, { method: 'GET' }).catch(() => {});
  } else {
    void fetch(candidate.url, {
      method: 'GET',
      headers: { Range: 'bytes=0-65535' },
    }).catch(() => {});
  }
}

export function peekCachedPlaybackCandidates(
  item: CatalogItem,
  season?: number,
  episode?: number,
): PlaybackCandidate[] | null {
  const isSeries =
    (season !== undefined && episode !== undefined) ||
    item.type === 'series' ||
    item.raw.media_type === 'tv' ||
    Boolean(item.raw.first_air_date);
  const key = playbackCacheKey(
    item,
    isSeries,
    isSeries ? season ?? 1 : undefined,
    isSeries ? episode ?? 1 : undefined,
  );
  const hit = PLAYBACK_CANDIDATE_CACHE.get(key);
  if (hit && Date.now() - hit.ts <= PLAYBACK_CACHE_TTL_MS) {
    return hit.data;
  }
  return null;
}

export function prefetchPlaybackCandidates(
  item: CatalogItem,
  season?: number,
  episode?: number,
): void {
  const existing = peekCachedPlaybackCandidates(item, season, episode);
  if (existing) {
    warmTopCandidateStream(existing[0]);
    return;
  }
  void resolvePlaybackCandidates(item, season, episode)
    .then((cands) => {
      warmTopCandidateStream(cands[0]);
    })
    .catch(() => {});
}

function mergeUniqueCandidates(
  primary: PlaybackCandidate[],
  extra: PlaybackCandidate[],
): PlaybackCandidate[] {
  const directSeen = new Set<string>();
  const relaySeen = new Set<string>();
  const labelCounts = new Map<string, number>();
  const directList: PlaybackCandidate[] = [];
  const relayList: PlaybackCandidate[] = [];

  for (const cand of [...primary, ...extra]) {
    if (cand.isRelayFallback) {
      if (!relaySeen.has(cand.directUrl)) {
        relaySeen.add(cand.directUrl);
        relayList.push(cand);
      }
    } else if (!directSeen.has(cand.directUrl)) {
      const cnt = labelCounts.get(cand.label) ?? 0;
      if (cnt >= 2) continue;
      labelCounts.set(cand.label, cnt + 1);
      directSeen.add(cand.directUrl);
      directList.push(cand);
    }
  }
  directList.sort((a, b) => scorePlaybackCandidate(b) - scorePlaybackCandidate(a));
  relayList.sort((a, b) => scorePlaybackCandidate(b) - scorePlaybackCandidate(a));
  return [...directList, ...relayList];
}

export async function resolvePlaybackCandidates(
  item: CatalogItem,
  season?: number,
  episode?: number,
  onAllSourcesReady?: (fullList: PlaybackCandidate[], isFinal: boolean) => void,
  signal?: AbortSignal,
): Promise<PlaybackCandidate[]> {
  const isSeries =
    (season !== undefined && episode !== undefined) ||
    item.type === 'series' ||
    item.raw.media_type === 'tv' ||
    Boolean(item.raw.first_air_date);

  const resolvedSeason = isSeries ? season ?? 1 : undefined;
  const resolvedEpisode = isSeries ? episode ?? 1 : undefined;
  const key = playbackCacheKey(item, isSeries, resolvedSeason, resolvedEpisode);

  const cached = PLAYBACK_CANDIDATE_CACHE.get(key);
  if (cached && Date.now() - cached.ts <= PLAYBACK_CACHE_TTL_MS) {
    if (!cached.fullResolved && onAllSourcesReady) {
      if (BACKGROUND_SOURCES_INFLIGHT.has(key)) {
        addBackgroundListener(key, onAllSourcesReady);
      } else {
        onAllSourcesReady(cached.data, true);
      }
    }
    return cached.data;
  }

  const inflight = PLAYBACK_INFLIGHT.get(key);
  if (inflight) {
    addBackgroundListener(key, onAllSourcesReady);
    return inflight;
  }

  const imdbId = getImdbId(item);
  const yearNum = Number(item.year);

  const body: Record<string, unknown> = {
    type: isSeries ? 'tv' : 'movie',
    title: item.title,
  };
  if (item.year) {
    body.year = Number.isFinite(yearNum) && yearNum > 0 ? yearNum : item.year;
  }
  if (isSeries) {
    body.season = resolvedSeason;
    body.episode = resolvedEpisode;
  }

  const catalogResolveBody: Record<string, unknown> = {
    ...body,
    itemId: item.id,
    catalogId: String(item.raw?.catalog_id ?? item.raw?.catalogId ?? ''),
    catalogType: String(item.raw?.catalog_type ?? (isSeries ? 'series' : 'movie')),
  };

  const matchCriteria: MediaMatchCriteria = {
    title: item.title,
    year: item.year,
    isSeries,
    season: resolvedSeason,
    episode: resolvedEpisode,
  };

  const matchesRequestedMedia = (res: Record<string, unknown>): boolean => {
    if (res._alive === false || res._mismatch === true) return false;
    if (imdbId && typeof res.imdbId === 'string' && res.imdbId.trim()) {
      if (res.imdbId.trim().toLowerCase() !== imdbId.trim().toLowerCase()) {
        return false;
      }
    }
    return true;
  };

  const tryImdbSingle = async (): Promise<PlaybackCandidate[]> => {
    for (let attempt = 0; attempt < 4; attempt++) {
      const res = await apiPost<Record<string, unknown>>(
        '/playback/imdb',
        body,
        signal,
      );
      if (res.status === 'processing' && attempt < 3) {
        await new Promise((r) => setTimeout(r, 650));
        continue;
      }
      if (!matchesRequestedMedia(res)) {
        throw new Error('Playback stream mismatch or unavailable');
      }
      if (res.ok === true && typeof res.url === 'string' && res.url) {
        const ranked = buildCandidatesFromSources(
          [
            {
              url: res.url,
              provider: res.provider,
              quality: res.quality,
              languages: res.languages,
              description: res.description,
              title: res.title,
              headers: res.headers,
              contentType: res.contentType,
              subtitles: res.subtitles,
              _alive: res._alive,
              _mismatch: res._mismatch,
            },
          ],
          res.subtitles,
          matchCriteria,
        );
        if (ranked.length > 0) return ranked;
      }
      break;
    }
    throw new Error('No direct stream available');
  };

  const tryImdbSources = async (): Promise<PlaybackCandidate[]> => {
    for (let attempt = 0; attempt < 3; attempt++) {
      const res = await apiPost<Record<string, unknown>>(
        '/playback/imdb/sources',
        body,
        signal,
      );
      if (res.status === 'processing' && attempt < 2) {
        await new Promise((r) => setTimeout(r, 650));
        continue;
      }
      if (!matchesRequestedMedia(res)) {
        throw new Error('Multi-quality streams mismatched');
      }
      if (Array.isArray(res.sources) && res.sources.length > 0) {
        const ranked = buildCandidatesFromSources(
          res.sources as RawPlaybackSource[],
          res.subtitles,
          matchCriteria,
        );
        if (ranked.length > 0) return ranked;
      }
      if (typeof res.url === 'string' && res.url) {
        const ranked = buildCandidatesFromSources(
          [res as unknown as RawPlaybackSource],
          res.subtitles,
          matchCriteria,
        );
        if (ranked.length > 0) return ranked;
      }
      break;
    }
    throw new Error('No multi-quality streams available');
  };

  const tryCatalogEndpoint = async (): Promise<PlaybackCandidate[]> => {
    for (let attempt = 0; attempt < 4; attempt++) {
      const result = await apiPost<Record<string, unknown>>(
        '/playback/addon',
        catalogResolveBody,
        signal,
      );
      if (result.status === 'processing' && attempt < 3) {
        await new Promise((r) => setTimeout(r, 650));
        continue;
      }
      if (!matchesRequestedMedia(result)) {
        throw new Error('Catalog stream mismatch');
      }
      if (Array.isArray(result.sources) && result.sources.length > 0) {
        const ranked = buildCandidatesFromSources(
          result.sources as RawPlaybackSource[],
          result.subtitles,
          matchCriteria,
        );
        if (ranked.length > 0) return ranked;
      }
      if (
        result.ok === true &&
        result.status === 'ready' &&
        typeof result.url === 'string' &&
        result.url
      ) {
        const ranked = buildCandidatesFromSources(
          [
            {
              url: result.url,
              provider: result.provider,
              quality: result.quality,
              languages: result.languages,
              description: result.description,
              title: result.title,
              headers: result.headers,
              contentType: result.contentType,
              subtitles: result.subtitles,
              _alive: result._alive,
              _mismatch: result._mismatch,
            },
          ],
          result.subtitles,
          matchCriteria,
        );
        if (ranked.length > 0) return ranked;
      }
      throw new Error(
        String(
          result.error ??
            result.reason ??
            'Playback stream unavailable for this title.',
        ),
      );
    }
    throw new Error('Playback stream unavailable for this title.');
  };

  // Match Flutter's resolveCloudflareStream fallback (/gateway/resolve + /gateway/resolve/status)
  const tryGatewayFallback = async (): Promise<PlaybackCandidate[]> => {
    const movieId = getTmdbId(item);
    if (!movieId) throw new Error('No movie ID for gateway fallback');
    const gwBody: Record<string, unknown> = {
      movieId,
      title: item.title,
      type: isSeries ? 'series' : 'movie',
    };
    if (isSeries) {
      gwBody.season = resolvedSeason;
      gwBody.episode = resolvedEpisode;
    }
    const gwRes = await apiPost<Record<string, unknown>>(
      '/gateway/resolve',
      gwBody,
      signal,
    );
    const extractGatewaySource = (
      payload: Record<string, unknown>,
    ): PlaybackCandidate[] | null => {
      const src =
        payload.source && typeof payload.source === 'object'
          ? (payload.source as RawPlaybackSource)
          : null;
      if (src && typeof src.url === 'string' && src.url.trim()) {
        const ranked = buildCandidatesFromSources([src], undefined, matchCriteria);
        if (ranked.length > 0) return ranked;
      }
      return null;
    };

    if (gwRes.ok === true) {
      const immediate = extractGatewaySource(gwRes);
      if (immediate) return immediate;
      if (gwRes.status === 'processing') {
        for (let attempt = 0; attempt < 20; attempt++) {
          if (signal?.aborted) throw new Error('Aborted');
          await new Promise((r) => setTimeout(r, 1500));
          const params: Record<string, string | number | undefined> = {
            movieId,
            ...(isSeries
              ? {
                  type: 'series',
                  season: resolvedSeason,
                  episode: resolvedEpisode,
                }
              : {}),
          };
          const statusRes = await fetch(
            buildUrl('/gateway/resolve/status', params),
            { headers: { Accept: 'application/json' }, signal },
          ).then((r) => r.json() as Promise<Record<string, unknown>>);
          if (statusRes.ok === true && statusRes.status === 'ready') {
            const ready = extractGatewaySource(statusRes);
            if (ready) return ready;
          }
          if (statusRes.status === 'error' || statusRes.ok === false) {
            break;
          }
        }
      }
    }
    throw new Error('Gateway fallback stream unavailable');
  };

  addBackgroundListener(key, onAllSourcesReady);

  const promise = (async (): Promise<PlaybackCandidate[]> => {
    let firstAvailable: PlaybackCandidate[] = [];
    let resolvedViaSingle = false;

    if (imdbId) {
      body.imdbId = imdbId;
      try {
        firstAvailable = await tryImdbSingle();
        resolvedViaSingle = true;
      } catch {
        try {
          firstAvailable = await tryImdbSources();
        } catch {
          try {
            firstAvailable = await tryCatalogEndpoint();
          } catch {
            firstAvailable = await tryGatewayFallback();
          }
        }
      }
    } else {
      try {
        firstAvailable = await tryCatalogEndpoint();
      } catch {
        firstAvailable = await tryGatewayFallback();
      }
    }

    if (firstAvailable.length === 0) {
      BACKGROUND_LISTENERS.delete(key);
      throw new Error('Playback stream unavailable for this title.');
    }

    const alreadyFull = !resolvedViaSingle;
    PLAYBACK_CANDIDATE_CACHE.set(key, {
      ts: Date.now(),
      data: firstAvailable,
      fullResolved: alreadyFull,
    });
    if (alreadyFull) {
      notifyBackgroundListeners(key, firstAvailable, true);
    }
    return firstAvailable;
  })()
    .catch((err) => {
      BACKGROUND_LISTENERS.delete(key);
      throw err;
    })
    .finally(() => {
      PLAYBACK_INFLIGHT.delete(key);
    });

  PLAYBACK_INFLIGHT.set(key, promise);
  return promise;
}

export async function loadBackgroundPlaybackSources(
  item: CatalogItem,
  season?: number,
  episode?: number,
  onAllSourcesReady?: (fullList: PlaybackCandidate[], isFinal: boolean) => void,
): Promise<PlaybackCandidate[]> {
  const isSeries =
    (season !== undefined && episode !== undefined) ||
    item.type === 'series' ||
    item.raw.media_type === 'tv' ||
    Boolean(item.raw.first_air_date);

  const resolvedSeason = isSeries ? season ?? 1 : undefined;
  const resolvedEpisode = isSeries ? episode ?? 1 : undefined;
  const key = playbackCacheKey(item, isSeries, resolvedSeason, resolvedEpisode);

  const cached = PLAYBACK_CANDIDATE_CACHE.get(key);
  if (cached?.fullResolved && Date.now() - cached.ts <= PLAYBACK_CACHE_TTL_MS) {
    onAllSourcesReady?.(cached.data, true);
    return cached.data;
  }

  addBackgroundListener(key, onAllSourcesReady);

  const existingBg = BACKGROUND_SOURCES_INFLIGHT.get(key);
  if (existingBg) return existingBg;

  const imdbId = getImdbId(item);
  if (!imdbId) {
    const data = cached?.data ?? [];
    notifyBackgroundListeners(key, data, true);
    return data;
  }

  const yearNum = Number(item.year);
  const body: Record<string, unknown> = {
    type: isSeries ? 'tv' : 'movie',
    title: item.title,
    imdbId,
  };
  if (item.year) {
    body.year = Number.isFinite(yearNum) && yearNum > 0 ? yearNum : item.year;
  }
  if (isSeries) {
    body.season = resolvedSeason;
    body.episode = resolvedEpisode;
  }

  const bgMatchCriteria: MediaMatchCriteria = {
    title: item.title,
    year: item.year,
    isSeries,
    season: resolvedSeason,
    episode: resolvedEpisode,
  };

  const bgPromise = (async (): Promise<PlaybackCandidate[]> => {
    const baseList = PLAYBACK_CANDIDATE_CACHE.get(key)?.data ?? [];
    try {
      let extra: PlaybackCandidate[] = [];
      for (let attempt = 0; attempt < 3; attempt++) {
        const res = await apiPost<Record<string, unknown>>(
          '/playback/imdb/sources',
          body,
        );
        if (res.status === 'processing' && attempt < 2) {
          await new Promise((r) => setTimeout(r, 300));
          continue;
        }
        if (res._mismatch === true) break;
        if (imdbId && typeof res.imdbId === 'string' && res.imdbId.trim()) {
          if (res.imdbId.trim().toLowerCase() !== imdbId.trim().toLowerCase()) {
            break;
          }
        }
        if (Array.isArray(res.sources) && res.sources.length > 0) {
          extra = buildCandidatesFromSources(
            res.sources as RawPlaybackSource[],
            res.subtitles,
            bgMatchCriteria,
          );
          break;
        }
        if (typeof res.url === 'string' && res.url) {
          extra = buildCandidatesFromSources(
            [res as unknown as RawPlaybackSource],
            res.subtitles,
            bgMatchCriteria,
          );
          break;
        }
        break;
      }
      const merged =
        extra.length > 0 ? mergeUniqueCandidates(baseList, extra) : baseList;
      PLAYBACK_CANDIDATE_CACHE.set(key, {
        ts: Date.now(),
        data: merged,
        fullResolved: true,
      });
      notifyBackgroundListeners(key, merged, true);
      return merged;
    } catch {
      PLAYBACK_CANDIDATE_CACHE.set(key, {
        ts: Date.now(),
        data: baseList,
        fullResolved: true,
      });
      notifyBackgroundListeners(key, baseList, true);
      return baseList;
    } finally {
      BACKGROUND_SOURCES_INFLIGHT.delete(key);
    }
  })();

  BACKGROUND_SOURCES_INFLIGHT.set(key, bgPromise);
  return bgPromise;
}

export function isPlaybackFullyResolved(
  item: CatalogItem,
  season?: number,
  episode?: number,
): boolean {
  const isSeries =
    (season !== undefined && episode !== undefined) ||
    item.type === 'series' ||
    item.raw.media_type === 'tv' ||
    Boolean(item.raw.first_air_date);
  const key = playbackCacheKey(
    item,
    isSeries,
    isSeries ? season ?? 1 : undefined,
    isSeries ? episode ?? 1 : undefined,
  );
  const hit = PLAYBACK_CANDIDATE_CACHE.get(key);
  return Boolean(hit?.fullResolved) && !BACKGROUND_SOURCES_INFLIGHT.has(key);
}

export async function resolvePlaybackSource(
  item: CatalogItem,
  season?: number,
  episode?: number,
): Promise<{ url: string; label: string }> {
  const candidates = await resolvePlaybackCandidates(item, season, episode);
  return {
    url: candidates[0].url,
    label: candidates[0].label,
  };
}
