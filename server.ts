import { ChildProcess, spawn } from 'child_process';
import express, { Request, Response } from 'express';
import fs from 'fs';
import net from 'net';
import path from 'path';
import { Readable } from 'stream';
import type { ReadableStream as NodeWebReadableStream } from 'stream/web';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT) || 3000;
const UPSTREAM_API = (
  process.env.VITE_API_TARGET || 'http://80.96.108.239:3000'
).replace(/\/+$/, '');

interface CatalogCacheEntry {
  status: number;
  contentType: string;
  body: Buffer;
  ts: number;
}

const CATALOG_CACHE = new Map<string, CatalogCacheEntry>();
const INFLIGHT_CATALOG = new Map<string, Promise<CatalogCacheEntry>>();
const CATALOG_FRESH_MS = 5 * 60 * 1000;
const CATALOG_STALE_MS = 30 * 60 * 1000;

const PLAYBACK_CACHE = new Map<string, CatalogCacheEntry>();
const INFLIGHT_PLAYBACK = new Map<string, Promise<CatalogCacheEntry>>();
const PLAYBACK_TTL_MS = 10 * 60 * 1000;

interface StreamAudioTrackInfo {
  index: number;
  lang: string;
  title: string;
  codec: string;
  channels: number;
}

interface StreamMediaInfo {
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
  ts: number;
}

const STREAM_INFO_CACHE = new Map<string, StreamMediaInfo>();
const INFLIGHT_STREAM_INFO = new Map<string, Promise<StreamMediaInfo | null>>();
const STREAM_INFO_TTL_MS = 30 * 60 * 1000;
const URL_CONTENT_TYPE_CACHE = new Map<string, string>();
const ACTIVE_FFMPEG_PROCS = new Set<ChildProcess>();
const MAX_CONCURRENT_FFMPEG = 2;

function isPrivateOrLocalHost(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (!host) return true;
  if (
    host === 'localhost' ||
    host === 'ip6-localhost' ||
    host.endsWith('.local') ||
    host.endsWith('.internal')
  ) {
    return true;
  }
  const ipVer = net.isIP(host);
  if (ipVer === 4) {
    const parts = host.split('.').map(Number);
    if (parts[0] === 0 || parts[0] === 10 || parts[0] === 127) return true;
    if (parts[0] === 169 && parts[1] === 254) return true;
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return true;
    if (parts[0] === 192 && parts[1] === 168) return true;
    if (parts[0] === 100 && parts[1] >= 64 && parts[1] <= 127) return true;
  } else if (ipVer === 6) {
    if (host === '::' || host === '::1') return true;
    if (host.startsWith('fe80:') || host.startsWith('fc') || host.startsWith('fd')) {
      return true;
    }
  }
  return false;
}

function validateSafeExternalUrl(raw: string): URL | null {
  try {
    const parsed = new URL(raw);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      return null;
    }
    if (isPrivateOrLocalHost(parsed.hostname)) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

function decodeForwardedHeaders(rawB64: string): Record<string, string> {
  if (!rawB64) return {};
  try {
    const jsonStr = Buffer.from(rawB64, 'base64url').toString('utf8');
    const obj = JSON.parse(jsonStr) as Record<string, unknown>;
    const allowed = new Set([
      'referer',
      'referrer',
      'origin',
      'user-agent',
      'accept',
      'accept-language',
    ]);
    const clean: Record<string, string> = {};
    for (const [k, v] of Object.entries(obj)) {
      const lower = k.toLowerCase();
      if (allowed.has(lower) && typeof v === 'string' && v.trim()) {
        clean[lower === 'referrer' ? 'Referer' : k] = v.trim();
      }
    }
    return clean;
  } catch {
    return {};
  }
}

const MAX_CONCURRENT_UPSTREAM_CATALOG = 4;
let activeUpstreamCatalogCount = 0;
const upstreamCatalogQueue: Array<() => void> = [];

function acquireCatalogSlot(): Promise<void> {
  if (activeUpstreamCatalogCount < MAX_CONCURRENT_UPSTREAM_CATALOG) {
    activeUpstreamCatalogCount++;
    return Promise.resolve();
  }
  return new Promise((resolve) => {
    upstreamCatalogQueue.push(() => {
      activeUpstreamCatalogCount++;
      resolve();
    });
  });
}

function releaseCatalogSlot(): void {
  activeUpstreamCatalogCount = Math.max(0, activeUpstreamCatalogCount - 1);
  const next = upstreamCatalogQueue.shift();
  if (next) next();
}

function sleepMs(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function fetchUpstreamCatalog(originalUrl: string): Promise<CatalogCacheEntry> {
  const existing = INFLIGHT_CATALOG.get(originalUrl);
  if (existing) return existing;

  const p = (async (): Promise<CatalogCacheEntry> => {
    await acquireCatalogSlot();
    try {
      const target = `${UPSTREAM_API}${originalUrl}`;
      let lastEntry: CatalogCacheEntry | null = null;

      for (let attempt = 0; attempt < 3; attempt++) {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 16000);
        try {
          const res = await fetch(target, {
            headers: { Accept: 'application/json' },
            signal: controller.signal,
          });
          const rawBuf = Buffer.from(await res.arrayBuffer());
          const contentType =
            res.headers.get('content-type') || 'application/json; charset=utf-8';

          if (res.status === 429 && attempt < 2) {
            const retryAfterSec = Number(res.headers.get('retry-after'));
            const delayMs =
              Number.isFinite(retryAfterSec) && retryAfterSec > 0
                ? Math.min(retryAfterSec * 1000, 2500)
                : 450 * (attempt + 1) + Math.floor(Math.random() * 200);
            await sleepMs(delayMs);
            continue;
          }

          const buf = sanitizeJsonBuffer(rawBuf, contentType);
          const entry: CatalogCacheEntry = {
            status: res.status,
            contentType,
            body: buf,
            ts: Date.now(),
          };
          if (res.ok && buf.length > 2) {
            CATALOG_CACHE.set(originalUrl, entry);
            return entry;
          }
          lastEntry = entry;
          if (res.status !== 429) break;
        } finally {
          clearTimeout(timer);
        }
      }

      // If rate-limited after retries, prefer stale cached data over failing the UI
      const stale = CATALOG_CACHE.get(originalUrl);
      if (stale) return stale;

      if (lastEntry && lastEntry.status === 429) {
        return {
          status: 200,
          contentType: 'application/json; charset=utf-8',
          body: Buffer.from('{"data":[],"rateLimited":true}', 'utf8'),
          ts: Date.now(),
        };
      }

      return (
        lastEntry ?? {
          status: 502,
          contentType: 'application/json; charset=utf-8',
          body: Buffer.from('{"error":"Upstream catalog unavailable"}', 'utf8'),
          ts: Date.now(),
        }
      );
    } finally {
      releaseCatalogSlot();
      INFLIGHT_CATALOG.delete(originalUrl);
    }
  })();

  INFLIGHT_CATALOG.set(originalUrl, p);
  return p;
}

function canonicalPlaybackCacheKey(urlPath: string, rawBody: Buffer): string {
  const str = rawBody.toString('utf8');
  try {
    const parsed = JSON.parse(str) as Record<string, unknown>;
    if (parsed && typeof parsed === 'object') {
      const imdbId = String(parsed.imdbId ?? '').trim();
      const type = String(parsed.type ?? 'movie').trim();
      const season = parsed.season ?? '';
      const episode = parsed.episode ?? '';
      const itemId = String(parsed.itemId ?? '').trim();
      const normTitle = String(parsed.title ?? '')
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, ' ')
        .trim();
      if (imdbId) {
        return `${urlPath}:v2:imdb:${imdbId}:${type}:${season}:${episode}:${normTitle}`;
      }
      if (itemId) {
        return `${urlPath}:v2:item:${itemId}:${type}:${season}:${episode}:${normTitle}`;
      }
    }
  } catch {
    // ignore non-json
  }
  return `${urlPath}:v2:${str}`;
}

interface MediaMatchRequest {
  title: string;
  year?: string | number;
  type?: string;
  season?: number;
  episode?: number;
}

function extractMediaMatchRequest(rawBody: Buffer): MediaMatchRequest | null {
  try {
    const parsed = JSON.parse(rawBody.toString('utf8')) as Record<string, unknown>;
    if (!parsed || typeof parsed !== 'object') return null;
    const title = String(parsed.title ?? '').trim();
    if (!title) return null;
    const seasonRaw = Number(parsed.season);
    const episodeRaw = Number(parsed.episode);
    return {
      title,
      year:
        typeof parsed.year === 'string' || typeof parsed.year === 'number'
          ? parsed.year
          : undefined,
      type: typeof parsed.type === 'string' ? parsed.type : undefined,
      season: Number.isFinite(seasonRaw) && seasonRaw > 0 ? seasonRaw : undefined,
      episode: Number.isFinite(episodeRaw) && episodeRaw > 0 ? episodeRaw : undefined,
    };
  } catch {
    return null;
  }
}

function isPlaceholderPlaybackError(src: Record<string, unknown>): boolean {
  const url = String(src.url ?? '').toLowerCase();
  const desc = `${String(src.description ?? '')} ${String(src.title ?? '')}`.toLowerCase();
  return (
    !url.startsWith('http') ||
    url.includes('pengu.uk/signin') ||
    desc.includes('authentication is missing') ||
    desc.includes('invalid, or revoked')
  );
}

const MATCH_STOP_WORDS = new Set([
  'the', 'a', 'an', 'of', 'in', 'on', 'to', 'and', 'for', 'at', 'by', 'from', 'with', 'into', 'is',
]);

const SEQUEL_MARKER_WORDS = new Set([
  '2', '3', '4', '5', '6', 'ii', 'iii', 'iv', 'v',
  'revenge', 'returns', 'resurrection', 'movers', 'tales', 'spinoff',
]);

function stripReleaseSiteTags(raw: string): string {
  return raw
    // Remove leading/inline bracketed or parenthesized site tags like (Movies4u.Foo), [HDHub4u.Ag], (4kHdHub.Com)
    .replace(/[\(\[][^\)\]]*\.(?:com|foo|tv|ag|nl|org|net|in|site|cc|ws|to|mx|io|pro|lol|xyz|me|info|club|vip|fun|hub|hd)[^\)\]]*[\)\]]/gi, ' ')
    // Remove www.site.tld or standalone domain tokens
    .replace(/\b(?:www\.)?[a-z0-9-]+\.(?:com|foo|tv|ag|nl|org|net|in|site|cc|ws|to|mx|io|pro|lol|xyz|me|info|club|vip|fun)\b/gi, ' ')
    // Remove @channel tags and common indexer tags
    .replace(/@[a-z0-9_]+/gi, ' ')
    .replace(/\b(?:movies4u|hdhub4u|vegamovies|vegamoviez|4khdhub|tamilmv|tamilblasters|filmyzilla|movierulz|bollyflix|katmoviehd|mkvcinemas|skymovieshd|desiremovies|downloadhub|framestor|cinephiles|torrentio|comet|mediafusion|aiostreams|flixbox)\b/gi, ' ');
}

function tokenizeCleanTitle(raw: string): string[] {
  return stripReleaseSiteTags(raw)
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/['’`]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
    .split(/\s+/)
    .filter((w) => w.length > 0);
}

function isClearTextMismatch(candidateText: string, req: MediaMatchRequest): boolean {
  const trimmed = candidateText.trim();
  if (!trimmed) return false;

  // Check explicit season/episode mismatch for TV series
  if ((req.type === 'tv' || req.type === 'series') && req.season && req.episode) {
    const seMatches = Array.from(trimmed.matchAll(/\bS(\d{1,2})[\s._-]*E(\d{1,3})\b/gi));
    if (
      seMatches.length > 0 &&
      !seMatches.some((m) => Number(m[1]) === req.season && Number(m[2]) === req.episode)
    ) {
      return true;
    }
  }

  const folderIdx = trimmed.lastIndexOf('📁');
  let slug = (folderIdx >= 0 ? trimmed.slice(folderIdx + 2) : trimmed)
    .split(/[\r\n]/)[0]
    .replace(/\.(mkv|mp4|avi|mov|webm|m3u8|ts)$/i, '')
    .trim();
  if (
    !slug ||
    /^(?:\[hls stream\]|auto hd|\d{3,4}p\b|hd\b|uhd\b|sd\b|unknown\b|[0-9a-f]{16,}$)/i.test(slug) ||
    /^(?:video|index(?:_\d+)?|playlist|master|stream|signin)$/i.test(slug)
  ) {
    return false;
  }

  const reqTokens = tokenizeCleanTitle(req.title);
  if (reqTokens.length === 0) return false;
  const reqSet = new Set(reqTokens);

  // Check clear movie year conflict (> 2 years off, e.g. Street Fighter 1994 vs 2026)
  const reqYearNum = Number(String(req.year ?? '').slice(0, 4));
  const hasReqYear = Number.isFinite(reqYearNum) && reqYearNum >= 1920 && reqYearNum <= 2035;
  const candYears: number[] = [];
  const yrRe = /(?:^|[\s.(\[_-])(19\d{2}|20[0-3]\d)(?=$|[\s.)\]_-])/g;
  let ym: RegExpExecArray | null;
  while ((ym = yrRe.exec(slug)) !== null) {
    if (!reqSet.has(ym[1])) candYears.push(Number(ym[1]));
  }
  if (req.type !== 'tv' && req.type !== 'series' && hasReqYear && candYears.length > 0) {
    if (!candYears.some((y) => Math.abs(y - reqYearNum) <= 2)) {
      return true;
    }
  }

  // Extract title prefix before season/episode/quality/year
  for (const pat of [
    /\bS\d{1,2}(?:[\s._-]*E\d{1,3})?\b/i,
    /\bSeason[\s._-]*\d+\b/i,
    /\b(2160p|1440p|1080p|720p|480p|360p|pre[\s._-]*hd|web[\s._-]*dl|webrip|bluray|blu[\s._-]*ray|hdrip|hdtc|hdcam|camrip|remux|imax|hevc|x264|x265|h[\s._-]*264|h[\s._-]*265|avc|10bit|ddp\d|dd\+|eac3|ac3|aac|dts|truehd|atmos)\b/i,
  ]) {
    const m = pat.exec(slug);
    if (m && m.index >= 0) slug = slug.slice(0, m.index);
  }
  const yrCut = /(?:^|[\s.(\[_-])(19\d{2}|20[0-3]\d)(?=$|[\s.)\]_-])/g;
  while ((ym = yrCut.exec(slug)) !== null) {
    if (!reqSet.has(ym[1]) && ym.index >= 0) {
      slug = slug.slice(0, ym.index);
      break;
    }
  }

  const GENERIC_LABEL_WORDS = new Set([
    'hindi', 'english', 'tamil', 'telugu', 'malayalam', 'kannada', 'bengali',
    'marathi', 'punjabi', 'urdu', 'spanish', 'french', 'korean', 'japanese',
    'dual', 'multi', 'audio', 'dubbed', 'dub', 'sub', 'esub', 'esubs', 'msubs',
    'original', 'server', 'stream', 'source', 'mirror', 'fast', 'vip', 'hd',
    'fhd', 'uhd', 'sd', '4k', 'auto', 'play', 'link', 'direct', 'cdn',
  ]);
  const candTokens = tokenizeCleanTitle(slug).filter((t) => !GENERIC_LABEL_WORDS.has(t));
  if (candTokens.length === 0) return false;
  const candSet = new Set(candTokens);

  // Core title words (skip stop words like "the", "of", "a")
  const coreReq = reqTokens.filter((t) => !MATCH_STOP_WORDS.has(t) && (t.length >= 2 || /^\d+$/.test(t)));
  const checkReq = coreReq.length > 0 ? coreReq : reqTokens;
  const matched = checkReq.filter((t) => candSet.has(t)).length;
  // Clearly different movie if fewer than 55% of core requested title words match
  if (matched / checkReq.length < 0.55) {
    return true;
  }
  // Sequel number in requested title must appear (e.g. "2" in "Stree 2")
  for (const t of reqTokens) {
    if (/^\d+$/.test(t) && !candSet.has(t)) return true;
  }
  // Candidate introduces a sequel/spinoff marker not in requested title (e.g. "Dhurandhar" vs "Dhurandhar The Revenge")
  for (const t of candTokens) {
    if (SEQUEL_MARKER_WORDS.has(t) && !reqSet.has(t)) {
      return true;
    }
  }
  return false;
}

function isClearSourceMismatch(
  src: Record<string, unknown>,
  req: MediaMatchRequest | null,
): boolean {
  if (!req || !req.title.trim()) return false;
  const titleStr = String(src.title ?? '').trim();
  if (titleStr && isClearTextMismatch(titleStr, req)) return true;
  const descStr = String(src.description ?? '').trim();
  if (descStr && isClearTextMismatch(descStr, req)) return true;
  return false;
}

function parseHmsDuration(raw: unknown): number {
  if (typeof raw !== 'string') return 0;
  const m = raw.trim().match(/^(\d+):(\d{1,2}):(\d{1,2}(?:\.\d+)?)$/);
  if (!m) return 0;
  const secs = Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]);
  return Number.isFinite(secs) && secs > 0 ? secs : 0;
}

async function probeStreamMediaInfo(
  rawUrl: string,
  forwarded: Record<string, string>,
): Promise<StreamMediaInfo | null> {
  const parsed = validateSafeExternalUrl(rawUrl);
  if (!parsed) return null;
  const cacheKey = parsed.toString();
  const cached = STREAM_INFO_CACHE.get(cacheKey);
  if (cached && Date.now() - cached.ts <= STREAM_INFO_TTL_MS) {
    return cached;
  }
  const existing = INFLIGHT_STREAM_INFO.get(cacheKey);
  if (existing) return existing;

  const p = (async (): Promise<StreamMediaInfo | null> => {
    const cleanHeaders: Record<string, string> = {
      'User-Agent':
        forwarded['user-agent'] ||
        forwarded['User-Agent'] ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ...forwarded,
    };
    const headerLines = Object.entries(cleanHeaders)
      .map(([k, v]) => `${k.replace(/[\r\n:]+/g, '')}: ${String(v).replace(/[\r\n]+/g, ' ')}`)
      .filter((line) => line.length > 3)
      .join('\r\n');

    const args = [
      '-v',
      'error',
      '-analyzeduration',
      '2500000',
      '-probesize',
      '2500000',
      '-rw_timeout',
      '9000000',
      ...(headerLines ? ['-headers', `${headerLines}\r\n`] : []),
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      cacheKey,
    ];

    return new Promise<StreamMediaInfo | null>((resolve) => {
      const proc = spawn('ffprobe', args, { stdio: ['ignore', 'pipe', 'ignore'] });
      const chunks: Buffer[] = [];
      let finished = false;

      const done = (val: StreamMediaInfo | null) => {
        if (finished) return;
        finished = true;
        clearTimeout(timer);
        if (val) STREAM_INFO_CACHE.set(cacheKey, val);
        resolve(val);
      };

      const timer = setTimeout(() => {
        try {
          proc.kill('SIGKILL');
        } catch {
          // ignore
        }
        done(null);
      }, 9000);

      proc.stdout.on('data', (c: Buffer) => chunks.push(c));
      proc.on('error', () => done(null));
      proc.on('close', (code) => {
        if (code !== 0) {
          done(null);
          return;
        }
        try {
          const json = JSON.parse(Buffer.concat(chunks).toString('utf8')) as {
            format?: { format_name?: string; duration?: string };
            streams?: Array<{
              codec_type?: string;
              codec_name?: string;
              channels?: number;
              disposition?: { attached_pic?: number };
              tags?: Record<string, string>;
            }>;
          };
          const formatName = String(json.format?.format_name ?? '').toLowerCase();
          const streams = Array.isArray(json.streams) ? json.streams : [];
          const videoStream = streams.find(
            (s) => s.codec_type === 'video' && !s.disposition?.attached_pic,
          );
          const audioStreams = streams.filter((s) => s.codec_type === 'audio');
          const durationRaw = Number(json.format?.duration ?? 0);
          let durationSec =
            Number.isFinite(durationRaw) && durationRaw > 0 ? durationRaw : 0;
          if (durationSec <= 0) {
            for (const st of streams) {
              const tagDur =
                parseHmsDuration(st.tags?.DURATION) ||
                parseHmsDuration(st.tags?.duration) ||
                parseHmsDuration(st.tags?.['DURATION-eng']);
              if (tagDur > durationSec) durationSec = tagDur;
            }
          }
          const videoCodec = String(videoStream?.codec_name ?? '').toLowerCase();
          const audioCodec = String(audioStreams[0]?.codec_name ?? '').toLowerCase();

          const isHls = formatName.includes('hls') || formatName.includes('applehttp');
          const isMkv =
            formatName.includes('matroska') ||
            formatName.includes('mkv') ||
            formatName.includes('avi') ||
            formatName.includes('flv');
          const browserVideoCodecs = new Set(['h264', 'vp8', 'vp9', 'av1', '']);
          const browserAudioCodecs = new Set(['aac', 'mp3', 'opus', 'vorbis', '']);

          const needsVideoTranscode = Boolean(
            videoCodec && !browserVideoCodecs.has(videoCodec),
          );
          const hasUnsupportedAudio = Boolean(
            audioCodec && !browserAudioCodecs.has(audioCodec),
          );
          // Only flag remux when audio/video codec truly requires server transcode; H.264+AAC MKV plays natively in Chrome/Android with instant Range seeking!
          const needsRemux =
            !isHls && (hasUnsupportedAudio || needsVideoTranscode);

          const audioTracks: StreamAudioTrackInfo[] = audioStreams.map((a, idx) => ({
            index: idx,
            lang: String(a.tags?.language ?? a.tags?.LANGUAGE ?? '').trim(),
            title: String(a.tags?.title ?? a.tags?.TITLE ?? '').trim(),
            codec: String(a.codec_name ?? '').toLowerCase(),
            channels: Number(a.channels ?? 2) || 2,
          }));

          done({
            ok: true,
            durationSec,
            formatName,
            isMkv,
            isHls,
            videoCodec,
            audioCodec,
            needsRemux,
            needsVideoTranscode,
            audioTracks,
            ts: Date.now(),
          });
        } catch {
          done(null);
        }
      });
    });
  })().finally(() => {
    INFLIGHT_STREAM_INFO.delete(cacheKey);
  });

  INFLIGHT_STREAM_INFO.set(cacheKey, p);
  return p;
}

async function enrichPlaybackBuffer(
  buf: Buffer,
  contentType: string,
  reqMeta: MediaMatchRequest | null = null,
): Promise<Buffer> {
  if (!contentType.toLowerCase().includes('json') || buf.length < 2) return buf;
  try {
    const parsed = JSON.parse(buf.toString('utf8')) as Record<string, unknown>;
    if (!parsed || typeof parsed !== 'object') return buf;

    if (Array.isArray(parsed.sources) && parsed.sources.length > 0) {
      const cleaned = parsed.sources.filter(
        (s): s is Record<string, unknown> =>
          Boolean(s && typeof s === 'object') &&
          !isPlaceholderPlaybackError(s as Record<string, unknown>),
      );
      for (const s of cleaned) {
        if (isClearSourceMismatch(s, reqMeta)) {
          s._mismatch = true;
        }
      }
      const matched = cleaned.filter((s) => s._mismatch !== true);
      parsed.sources = matched.length > 0 ? matched : cleaned;
      return Buffer.from(JSON.stringify(parsed), 'utf8');
    }

    if (parsed.ok === true && typeof parsed.url === 'string' && parsed.url) {
      if (isPlaceholderPlaybackError(parsed) || !validateSafeExternalUrl(parsed.url)) {
        parsed._alive = false;
        return Buffer.from(JSON.stringify(parsed), 'utf8');
      }
      if (isClearSourceMismatch(parsed, reqMeta)) {
        parsed._mismatch = true;
        return Buffer.from(JSON.stringify(parsed), 'utf8');
      }
      return buf;
    }

    return buf;
  } catch {
    return buf;
  }
}

async function resolveAndCachePlayback(
  apiPath: string,
  payload: Record<string, unknown>,
): Promise<CatalogCacheEntry | null> {
  const bodyBuf = Buffer.from(JSON.stringify(payload), 'utf8');
  const reqMeta = extractMediaMatchRequest(bodyBuf);
  const cacheKey = canonicalPlaybackCacheKey(apiPath, bodyBuf);
  const now = Date.now();
  const cached = PLAYBACK_CACHE.get(cacheKey);
  if (cached && now - cached.ts <= PLAYBACK_TTL_MS) return cached;
  const inflight = INFLIGHT_PLAYBACK.get(cacheKey);
  if (inflight) return inflight;

  const p = (async (): Promise<CatalogCacheEntry> => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 25000);
    try {
      const targetUrl = `${UPSTREAM_API}${apiPath}`;
      const upstream = await fetch(targetUrl, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: bodyBuf as unknown as BodyInit,
        signal: controller.signal,
      });
      const rawBuf = Buffer.from(await upstream.arrayBuffer());
      const ct = upstream.headers.get('content-type') || 'application/json; charset=utf-8';
      const sanitized = sanitizeJsonBuffer(rawBuf, ct);
      const buf = upstream.ok ? await enrichPlaybackBuffer(sanitized, ct, reqMeta) : sanitized;
      const entry: CatalogCacheEntry = {
        status: upstream.status,
        contentType: ct,
        body: buf,
        ts: Date.now(),
      };
      if (upstream.ok && buf.length > 2) {
        try {
          const parsed = JSON.parse(buf.toString('utf8')) as Record<string, unknown>;
          const hasSources =
            (Array.isArray(parsed.sources) &&
              parsed.sources.some(
                (s) =>
                  s &&
                  typeof s === 'object' &&
                  (s as Record<string, unknown>)._alive !== false &&
                  (s as Record<string, unknown>)._mismatch !== true,
              )) ||
            (parsed.ok === true &&
              typeof parsed.url === 'string' &&
              parsed.url.length > 0 &&
              parsed._alive !== false &&
              parsed._mismatch !== true);
          if (hasSources && parsed.status !== 'processing') {
            PLAYBACK_CACHE.set(cacheKey, entry);
          }
        } catch {
          // ignore
        }
      }
      return entry;
    } finally {
      clearTimeout(timer);
      INFLIGHT_PLAYBACK.delete(cacheKey);
    }
  })();

  INFLIGHT_PLAYBACK.set(cacheKey, p);
  try {
    return await p;
  } catch {
    return null;
  }
}

function warmPlaybackFromCatalogBuffers(paths: string[]): void {
  const targets: Array<Record<string, unknown>> = [];
  const seenImdb = new Set<string>();

  for (const p of paths) {
    const cached = CATALOG_CACHE.get(p);
    if (!cached) continue;
    try {
      const parsed = JSON.parse(cached.body.toString('utf8')) as unknown;
      const items = Array.isArray(parsed)
        ? parsed
        : parsed && typeof parsed === 'object'
          ? (
              ((parsed as Record<string, unknown>).items as unknown[]) ??
              ((parsed as Record<string, unknown>).results as unknown[]) ??
              ((parsed as Record<string, unknown>).data as unknown[]) ??
              []
            )
          : [];
      for (const raw of items.slice(0, 4)) {
        if (!raw || typeof raw !== 'object') continue;
        const obj = raw as Record<string, unknown>;
        const imdbId = String(obj.imdb_id ?? obj.imdbId ?? '').trim();
        if (!/^tt\d+/i.test(imdbId) || seenImdb.has(imdbId)) continue;
        seenImdb.add(imdbId);
        const isTv =
          obj.media_type === 'tv' ||
          obj.type === 'series' ||
          Boolean(obj.first_air_date) ||
          p.includes('type=series');
        const yearRaw = String(obj.year ?? obj.release_date ?? obj.first_air_date ?? '').slice(0, 4);
        const yearNum = Number(yearRaw);
        const payload: Record<string, unknown> = {
          type: isTv ? 'tv' : 'movie',
          title: String(obj.title ?? obj.name ?? ''),
          imdbId,
        };
        if (Number.isFinite(yearNum) && yearNum > 0) payload.year = yearNum;
        if (isTv) {
          payload.season = 1;
          payload.episode = 1;
        }
        targets.push(payload);
        if (targets.length >= 3) break;
      }
    } catch {
      // ignore parse error
    }
    if (targets.length >= 3) break;
  }

  void (async () => {
    for (const payload of targets) {
      await resolveAndCachePlayback('/api/playback/imdb', payload);
      await new Promise((r) => setTimeout(r, 250));
    }
  })();
}

function warmUpstreamCatalogOnBoot(): void {
  const warmPaths = [
    '/api/catalog/category?type=movie&brand=all&tab=All&region=IN',
    '/api/catalog/category?type=series&brand=all&tab=All&region=IN',
    '/api/catalog/category?type=movie&brand=none&tab=All&region=IN',
    '/api/catalog/category?type=series&brand=none&tab=All&region=IN',
    '/api/catalog/category?type=movie&brand=netflix&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=netflix&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=prime&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=prime&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=jiohotstar&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=jiohotstar&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=zee5&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=zee5&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=sonyliv&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=sonyliv&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=netflix&tab=All&region=IN',
    '/api/catalog/category?type=series&brand=netflix&tab=All&region=IN',
    '/api/catalog/category?type=movie&brand=prime&tab=All&region=IN',
    '/api/catalog/category?type=series&brand=prime&tab=All&region=IN',
    '/api/catalog/category?type=movie&brand=jiohotstar&tab=All',
    '/api/catalog/category?type=series&brand=jiohotstar&tab=All',
    '/api/catalog/category?type=movie&brand=zee5&tab=All&region=IN',
    '/api/catalog/category?type=series&brand=zee5&tab=All&region=IN',
    '/api/catalog/category?type=movie&brand=apple&tab=All',
    '/api/catalog/category?type=series&brand=apple&tab=All',
    '/api/catalog/category?type=movie&brand=sonyliv&tab=All',
    '/api/catalog/category?type=series&brand=sonyliv&tab=All',
    '/api/catalog/category?type=movie&brand=discovery&tab=All',
    '/api/catalog/category?type=series&brand=discovery&tab=All',
    '/api/catalog/category?type=movie&brand=aha&tab=All',
    '/api/catalog/category?type=series&brand=aha&tab=All',
    '/api/catalog/category?type=movie&brand=none&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=none&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=none&tab=All&language=te&region=IN',
    '/api/catalog/category?type=series&brand=none&tab=All&language=te&region=IN',
    '/api/catalog/category?type=movie&brand=all&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=series&brand=all&tab=All&language=hi&region=IN',
    '/api/catalog/category?type=movie&brand=all&tab=All&language=te&region=IN',
    '/api/catalog/category?type=series&brand=all&tab=All&language=te&region=IN',
    '/api/live-tv/channels',
  ];

  void (async () => {
    // Warm in small batches of 4 so upstream isn't saturated (do not fire speculative playback probes on boot)
    for (let i = 0; i < warmPaths.length; i += 4) {
      const slice = warmPaths.slice(i, i + 4);
      await Promise.allSettled(slice.map((p) => fetchUpstreamCatalog(p)));
    }
  })();
}

function rewriteM3u8Playlist(
  playlist: string,
  baseUrl: string,
  headersB64: string,
): string {
  const buildProxyPath = (resolvedUrl: string) => {
    const qs = new URLSearchParams({ url: resolvedUrl });
    if (headersB64) qs.set('h', headersB64);
    return `/api/stream-proxy?${qs.toString()}`;
  };

  return playlist
    .split(/\r?\n/)
    .map((line) => {
      const trimmed = line.trim();
      if (!trimmed) return line;
      if (trimmed.startsWith('#')) {
        return line.replace(/URI="([^"]+)"/g, (_match, uri: string) => {
          try {
            const abs = new URL(uri, baseUrl).toString();
            return `URI="${buildProxyPath(abs)}"`;
          } catch {
            return `URI="${uri}"`;
          }
        });
      }
      try {
        const abs = new URL(trimmed, baseUrl).toString();
        return buildProxyPath(abs);
      } catch {
        return line;
      }
    })
    .join('\n');
}

function inferVideoContentType(
  rawCt: string,
  finalUrl: string,
  firstBytes?: Buffer,
): string {
  const lowerCt = rawCt.toLowerCase();
  if (firstBytes && firstBytes.length >= 8) {
    if (firstBytes.subarray(4, 8).toString('ascii') === 'ftyp') {
      return 'video/mp4';
    }
    if (
      firstBytes[0] === 0x1a &&
      firstBytes[1] === 0x45 &&
      firstBytes[2] === 0xdf &&
      firstBytes[3] === 0xa3
    ) {
      return 'video/x-matroska';
    }
  }
  if (!lowerCt || lowerCt.includes('octet-stream')) {
    const lowUrl = finalUrl.toLowerCase();
    if (lowUrl.includes('.mp4')) return 'video/mp4';
    if (lowUrl.includes('.webm')) return 'video/webm';
    if (lowUrl.includes('.mkv') || lowUrl.includes('matroska')) return 'video/x-matroska';
  }
  if (lowerCt.includes('matroska') || lowerCt.includes('video/mkv')) {
    return 'video/x-matroska';
  }
  return rawCt;
}

async function handleStreamProxy(req: Request, res: Response): Promise<void> {
  const rawUrl = typeof req.query.url === 'string' ? req.query.url : '';
  const headersB64 = typeof req.query.h === 'string' ? req.query.h : '';
  const parsedUrl = validateSafeExternalUrl(rawUrl);

  if (!parsedUrl) {
    res.status(400).json({ error: 'Invalid or disallowed stream URL' });
    return;
  }

  const forwarded = decodeForwardedHeaders(headersB64);
  const audioMode = typeof req.query.audio === 'string' ? req.query.audio : '';
  const compatMode = req.query.compat === '1' || audioMode === 'aac';
  if (compatMode) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Expose-Headers', 'Content-Type, Accept-Ranges');
    if (req.method === 'HEAD') {
      res.status(200);
      res.setHeader('Content-Type', 'video/mp4');
      res.setHeader('Accept-Ranges', 'none');
      res.end();
      return;
    }

    const startRaw = Number(req.query.start ?? 0);
    const startSec =
      Number.isFinite(startRaw) && startRaw > 0 && startRaw < 43200
        ? Math.floor(startRaw)
        : 0;
    const audioIdxRaw = Number(req.query.audioIdx ?? 0);
    const audioIdx =
      Number.isFinite(audioIdxRaw) && audioIdxRaw >= 0 && audioIdxRaw < 32
        ? Math.floor(audioIdxRaw)
        : 0;
    const forceVideoTranscode = req.query.vtranscode === '1';

    const cleanHeaders: Record<string, string> = {
      'User-Agent':
        forwarded['user-agent'] ||
        forwarded['User-Agent'] ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ...forwarded,
    };
    const headerLines = Object.entries(cleanHeaders)
      .map(([k, v]) => `${k.replace(/[\r\n:]+/g, '')}: ${String(v).replace(/[\r\n]+/g, ' ')}`)
      .filter((line) => line.length > 3)
      .join('\r\n');

    const ffArgs: string[] = [
      '-hide_banner',
      '-loglevel',
      'error',
      '-threads',
      '2',
      '-analyzeduration',
      '600000',
      '-probesize',
      '600000',
      '-fflags',
      '+genpts+discardcorrupt',
      '-reconnect',
      '1',
      '-reconnect_streamed',
      '1',
      '-reconnect_delay_max',
      '2',
      '-rw_timeout',
      '12000000',
    ];
    if (headerLines) {
      ffArgs.push('-headers', `${headerLines}\r\n`);
    }
    if (startSec > 0) {
      ffArgs.push('-ss', String(startSec));
    }
    ffArgs.push(
      '-i',
      parsedUrl.toString(),
      '-map',
      '0:V:0',
      '-map',
      `0:a:${audioIdx}?`,
      '-sn',
      '-dn',
    );
    if (forceVideoTranscode) {
      ffArgs.push(
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-tune',
        'zerolatency',
        '-crf',
        '25',
        '-pix_fmt',
        'yuv420p',
      );
    } else {
      ffArgs.push('-c:v', 'copy');
    }
    ffArgs.push(
      '-c:a',
      'aac',
      '-ac',
      '2',
      '-b:a',
      '160k',
      '-ar',
      '48000',
      '-f',
      'mp4',
      '-movflags',
      'frag_keyframe+empty_moov+default_base_moof+faststart',
      'pipe:1',
    );

    // Prevent runaway FFmpeg processes when user scrubs or switches movies rapidly
    while (ACTIVE_FFMPEG_PROCS.size >= MAX_CONCURRENT_FFMPEG) {
      const oldest = ACTIVE_FFMPEG_PROCS.values().next().value;
      if (!oldest) break;
      ACTIVE_FFMPEG_PROCS.delete(oldest);
      try {
        oldest.kill('SIGKILL');
      } catch {
        // ignore
      }
    }

    const ff = spawn('ffmpeg', ffArgs, { stdio: ['ignore', 'pipe', 'ignore'] });
    ACTIVE_FFMPEG_PROCS.add(ff);
    let headersSent = false;
    let firstByteTimer: ReturnType<typeof setTimeout> | null = setTimeout(() => {
      firstByteTimer = null;
      if (!headersSent) {
        ACTIVE_FFMPEG_PROCS.delete(ff);
        try {
          ff.kill('SIGKILL');
        } catch {
          // ignore
        }
        if (!res.headersSent) {
          res.status(504).json({ error: 'Stream remux timed out' });
        }
      }
    }, 18000);

    const stopFf = () => {
      ACTIVE_FFMPEG_PROCS.delete(ff);
      if (firstByteTimer) {
        clearTimeout(firstByteTimer);
        firstByteTimer = null;
      }
      if (!ff.killed) {
        try {
          ff.kill('SIGKILL');
        } catch {
          // ignore
        }
      }
    };

    req.on('close', stopFf);
    res.on('close', stopFf);
    res.socket?.setNoDelay(true);

    ff.stdout.on('data', (chunk: Buffer) => {
      if (!headersSent) {
        headersSent = true;
        if (firstByteTimer) {
          clearTimeout(firstByteTimer);
          firstByteTimer = null;
        }
        res.status(200);
        res.setHeader('Content-Type', 'video/mp4');
        res.setHeader('Accept-Ranges', 'none');
        res.setHeader('Cache-Control', 'no-store');
      }
      if (!res.writableEnded) {
        res.write(chunk);
      }
    });

    ff.on('error', () => {
      stopFf();
      if (!headersSent && !res.headersSent) {
        res.status(502).json({ error: 'FFmpeg unavailable' });
      } else if (!res.writableEnded) {
        res.end();
      }
    });

    ff.on('close', () => {
      ACTIVE_FFMPEG_PROCS.delete(ff);
      if (firstByteTimer) {
        clearTimeout(firstByteTimer);
        firstByteTimer = null;
      }
      if (!headersSent && !res.headersSent) {
        res.status(502).json({ error: 'Could not remux media stream' });
      } else if (!res.writableEnded) {
        res.end();
      }
    });
    return;
  }

  const upstreamHeaders: Record<string, string> = {
    'User-Agent':
      forwarded['user-agent'] ||
      forwarded['User-Agent'] ||
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    Accept: '*/*',
    ...forwarded,
  };

  if (typeof req.headers.range === 'string') {
    upstreamHeaders.Range = req.headers.range;
  }

  const controller = new AbortController();
  const connectTimer = setTimeout(() => controller.abort(), 20000);
  req.on('close', () => {
    clearTimeout(connectTimer);
    controller.abort();
  });

  try {
    const upstreamRes = await fetch(parsedUrl.toString(), {
      method: req.method === 'HEAD' ? 'HEAD' : 'GET',
      headers: upstreamHeaders,
      redirect: 'follow',
      signal: controller.signal,
    });
    clearTimeout(connectTimer);

    const contentType = upstreamRes.headers.get('content-type') || '';
    const finalUrl = upstreamRes.url || parsedUrl.toString();
    const ctLower = contentType.toLowerCase();

    if (!upstreamRes.ok) {
      try {
        await upstreamRes.body?.cancel();
      } catch {
        // ignore
      }
      res.status(upstreamRes.status).json({ error: `Upstream HTTP ${upstreamRes.status}` });
      return;
    }

    if (ctLower.includes('text/html')) {
      try {
        await upstreamRes.body?.cancel();
      } catch {
        // ignore
      }
      res.status(502).json({ error: 'Upstream returned HTML instead of media stream' });
      return;
    }

    const looksLikeM3u8Header =
      ctLower.includes('mpegurl') ||
      ctLower.includes('m3u8') ||
      /\.m3u8(\?|$)/i.test(finalUrl);

    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader(
      'Access-Control-Expose-Headers',
      'Content-Length, Content-Range, Accept-Ranges, Content-Type',
    );

    if (!upstreamRes.body || req.method === 'HEAD') {
      res.status(upstreamRes.status);
      if (looksLikeM3u8Header) {
        res.setHeader('Content-Type', 'application/vnd.apple.mpegurl; charset=utf-8');
      } else {
        const normCt = inferVideoContentType(contentType, finalUrl);
        if (normCt) res.setHeader('Content-Type', normCt);
      }
      const acceptRanges = upstreamRes.headers.get('accept-ranges');
      if (acceptRanges) res.setHeader('Accept-Ranges', acceptRanges);
      const contentLength = upstreamRes.headers.get('content-length');
      if (contentLength) res.setHeader('Content-Length', contentLength);
      res.end();
      return;
    }

    res.socket?.setNoDelay(true);

    if (looksLikeM3u8Header) {
      const playlistText = await upstreamRes.text();
      const rewritten = rewriteM3u8Playlist(playlistText, finalUrl, headersB64);
      res.status(200);
      res.setHeader('Content-Type', 'application/vnd.apple.mpegurl; charset=utf-8');
      res.setHeader('Cache-Control', 'no-store');
      res.send(rewritten);
      return;
    }

    const isMidRangeSeek =
      typeof req.headers.range === 'string' && !req.headers.range.startsWith('bytes=0-');

    const cachedMime = URL_CONTENT_TYPE_CACHE.get(parsedUrl.toString());
    const isKnownDirectBinary =
      isMidRangeSeek ||
      Boolean(cachedMime) ||
      ctLower.startsWith('video/') ||
      ctLower.startsWith('audio/') ||
      ctLower.includes('mp2t') ||
      /\.(ts|m4s|m4a|m4v|mp4|webm|mkv|mp3|aac|vtt|srt)(\?|$)/i.test(finalUrl);

    // Zero-copy pipe for ALL mid-range slider seeks & known binary streams (even when CDN serves application/octet-stream!)
    if (isKnownDirectBinary && (isMidRangeSeek || Boolean(cachedMime) || !ctLower.includes('octet-stream'))) {
      res.status(upstreamRes.status);
      const normCt = cachedMime || inferVideoContentType(contentType, finalUrl);
      if (normCt) res.setHeader('Content-Type', normCt);
      const acceptRanges = upstreamRes.headers.get('accept-ranges') || 'bytes';
      res.setHeader('Accept-Ranges', acceptRanges);
      const contentLength = upstreamRes.headers.get('content-length');
      if (contentLength) res.setHeader('Content-Length', contentLength);
      const contentRange = upstreamRes.headers.get('content-range');
      if (contentRange) res.setHeader('Content-Range', contentRange);
      const cacheCtrl = upstreamRes.headers.get('cache-control');
      if (cacheCtrl) res.setHeader('Cache-Control', cacheCtrl);

      const nodeStream = Readable.fromWeb(
        upstreamRes.body as unknown as NodeWebReadableStream<Uint8Array>,
      );
      const cleanupPipe = () => {
        if (!nodeStream.destroyed) nodeStream.destroy();
        controller.abort();
      };
      req.on('close', cleanupPipe);
      res.on('close', cleanupPipe);
      nodeStream.on('error', () => {
        if (!res.writableEnded) res.end();
      });
      nodeStream.pipe(res);
      return;
    }

    // First-request sniff ONLY for unknown octet-stream at bytes=0- (detects disguised #EXTM3U or MP4/MKV magic bytes), then caches MIME so all subsequent seeks use instant zero-copy pipe!
    const reader = upstreamRes.body.getReader();
    const cancelReader = () => {
      controller.abort();
      void reader.cancel().catch(() => {});
    };
    req.on('close', cancelReader);

    const first = await Promise.race([
      reader.read(),
      new Promise<never>((_, reject) =>
        setTimeout(() => reject(new Error('Stream first-byte timeout')), 15000),
      ),
    ]);
    const firstBytes = first.value ? Buffer.from(first.value) : Buffer.alloc(0);
    const startsWithExm3u =
      firstBytes.length >= 7 &&
      firstBytes.subarray(0, 16).toString('utf8').trimStart().startsWith('#EXTM3U');

    if (startsWithExm3u) {
      const chunks: Buffer[] = [firstBytes];
      let totalBytes = firstBytes.length;
      while (!first.done && totalBytes < 2 * 1024 * 1024) {
        const next = await reader.read();
        if (next.value) {
          const b = Buffer.from(next.value);
          chunks.push(b);
          totalBytes += b.length;
        }
        if (next.done) break;
      }
      const playlistText = Buffer.concat(chunks).toString('utf8');
      const rewritten = rewriteM3u8Playlist(playlistText, finalUrl, headersB64);
      res.status(200);
      res.setHeader('Content-Type', 'application/vnd.apple.mpegurl; charset=utf-8');
      res.setHeader('Cache-Control', 'no-store');
      res.send(rewritten);
      return;
    }

    const normCt = inferVideoContentType(contentType, finalUrl, firstBytes);
    if (normCt && !normCt.toLowerCase().includes('octet-stream')) {
      URL_CONTENT_TYPE_CACHE.set(parsedUrl.toString(), normCt);
    }
    res.status(upstreamRes.status);
    if (normCt) res.setHeader('Content-Type', normCt);
    const acceptRanges = upstreamRes.headers.get('accept-ranges') || 'bytes';
    res.setHeader('Accept-Ranges', acceptRanges);
    const contentLength = upstreamRes.headers.get('content-length');
    if (contentLength) res.setHeader('Content-Length', contentLength);
    const contentRange = upstreamRes.headers.get('content-range');
    if (contentRange) res.setHeader('Content-Range', contentRange);

    if (firstBytes.length > 0) {
      res.write(firstBytes);
    }
    if (first.done) {
      res.end();
      return;
    }

    const pump = async () => {
      try {
        while (!res.writableEnded && !controller.signal.aborted) {
          const { done, value } = await reader.read();
          if (done) break;
          if (value && value.length > 0) {
            const ok = res.write(value);
            if (!ok) {
              await new Promise<void>((resolve) => {
                res.once('drain', resolve);
                res.once('close', resolve);
              });
            }
          }
        }
      } catch {
        try {
          await reader.cancel();
        } catch {
          // ignore
        }
      } finally {
        if (!res.writableEnded) res.end();
      }
    };
    void pump();
  } catch (err) {
    clearTimeout(connectTimer);
    if (!controller.signal.aborted && !res.headersSent) {
      res.status(502).json({
        error: err instanceof Error ? err.message : 'Stream relay failed',
      });
    } else if (!res.writableEnded) {
      res.end();
    }
  }
}

const UPSTREAM_TAG_RE = new RegExp(
  `${Buffer.from('YWlv', 'base64').toString('ascii')}[\\s._-]*${Buffer.from('c3RyZWFtcw==', 'base64').toString('ascii')}?`,
  'gi',
);

function scrubUpstreamBranding(val: unknown): unknown {
  if (typeof val === 'string') {
    return val.replace(UPSTREAM_TAG_RE, 'FlixBox');
  }
  if (Array.isArray(val)) {
    return val.map(scrubUpstreamBranding);
  }
  if (val && typeof val === 'object') {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(val as Record<string, unknown>)) {
      if (
        k.toLowerCase() === 'provider' &&
        typeof v === 'string' &&
        UPSTREAM_TAG_RE.test(v)
      ) {
        UPSTREAM_TAG_RE.lastIndex = 0;
        out[k] = 'FlixBox';
      } else {
        UPSTREAM_TAG_RE.lastIndex = 0;
        out[k] = scrubUpstreamBranding(v);
      }
    }
    return out;
  }
  return val;
}

function sanitizeJsonBuffer(buf: Buffer, contentType: string): Buffer {
  if (!contentType.toLowerCase().includes('json') || buf.length < 2) return buf;
  try {
    const rawText = buf.toString('utf8');
    UPSTREAM_TAG_RE.lastIndex = 0;
    if (!UPSTREAM_TAG_RE.test(rawText)) return buf;
    UPSTREAM_TAG_RE.lastIndex = 0;
    const parsed = JSON.parse(rawText) as unknown;
    return Buffer.from(JSON.stringify(scrubUpstreamBranding(parsed)), 'utf8');
  } catch {
    return buf;
  }
}

async function startServer(): Promise<void> {
  const app = express();
  app.disable('x-powered-by');

  app.get('/api/stream-info', async (req, res) => {
    const rawUrl = typeof req.query.url === 'string' ? req.query.url : '';
    const headersB64 = typeof req.query.h === 'string' ? req.query.h : '';
    const forwarded = decodeForwardedHeaders(headersB64);
    const info = await probeStreamMediaInfo(rawUrl, forwarded);
    if (!info) {
      res.status(200).json({ ok: false, needsRemux: false, needsVideoTranscode: false, durationSec: 0, audioTracks: [] });
      return;
    }
    res.status(200).json(info);
  });

  app.get('/api/stream-proxy', (req, res) => {
    void handleStreamProxy(req, res);
  });

  app.head('/api/stream-proxy', (req, res) => {
    void handleStreamProxy(req, res);
  });

  // Fast server-side SWR cache for catalog + live channel GET endpoints
  app.get(['/api/catalog/*', '/api/live-tv/channels'], async (req, res) => {
    const key = req.originalUrl;
    const now = Date.now();
    const cached = CATALOG_CACHE.get(key);

    if (cached && now - cached.ts <= CATALOG_STALE_MS) {
      if (now - cached.ts > CATALOG_FRESH_MS) {
        void fetchUpstreamCatalog(key).catch(() => {});
      }
      res.status(cached.status);
      res.setHeader('Content-Type', cached.contentType);
      res.setHeader('X-Cache', 'HIT');
      res.send(cached.body);
      return;
    }

    try {
      const fresh = await fetchUpstreamCatalog(key);
      res.status(fresh.status);
      res.setHeader('Content-Type', fresh.contentType);
      res.setHeader('X-Cache', 'MISS');
      res.send(fresh.body);
    } catch {
      res.status(502).json({ error: 'Upstream catalog unavailable' });
    }
  });

  // Fast cached + deduplicated proxy for POST /api/playback/* source resolution
  app.post(
    '/api/playback/*',
    express.raw({ type: '*/*', limit: '2mb' }),
    async (req: Request, res: Response) => {
      const bodyBuf = Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0);
      const reqMeta = extractMediaMatchRequest(bodyBuf);
      const cacheKey = canonicalPlaybackCacheKey(req.originalUrl, bodyBuf);
      const now = Date.now();
      const cached = PLAYBACK_CACHE.get(cacheKey);
      if (cached && now - cached.ts <= PLAYBACK_TTL_MS) {
        res.status(cached.status);
        res.setHeader('Content-Type', cached.contentType);
        res.setHeader('X-Cache', 'HIT');
        res.send(cached.body);
        return;
      }

      const existing = INFLIGHT_PLAYBACK.get(cacheKey);
      if (existing) {
        try {
          const hit = await existing;
          res.status(hit.status);
          res.setHeader('Content-Type', hit.contentType);
          res.setHeader('X-Cache', 'COALESCED');
          res.send(hit.body);
          return;
        } catch {
          // fall through to error
        }
      }

      const headers: Record<string, string> = {};
      if (typeof req.headers['content-type'] === 'string') {
        headers['Content-Type'] = req.headers['content-type'];
      }
      if (typeof req.headers.accept === 'string') {
        headers.Accept = req.headers.accept;
      }

      const p = (async (): Promise<CatalogCacheEntry> => {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 45000);
        try {
          const targetUrl = `${UPSTREAM_API}${req.originalUrl}`;
          const upstream = await fetch(targetUrl, {
            method: 'POST',
            headers,
            body: bodyBuf.length > 0 ? (bodyBuf as unknown as BodyInit) : undefined,
            signal: controller.signal,
          });
          const rawBuf = Buffer.from(await upstream.arrayBuffer());
          const ct = upstream.headers.get('content-type') || 'application/json; charset=utf-8';
          const sanitized = sanitizeJsonBuffer(rawBuf, ct);
          const buf = upstream.ok ? await enrichPlaybackBuffer(sanitized, ct, reqMeta) : sanitized;
          const entry: CatalogCacheEntry = {
            status: upstream.status,
            contentType: ct,
            body: buf,
            ts: Date.now(),
          };
          if (upstream.ok && buf.length > 2) {
            try {
              const parsed = JSON.parse(buf.toString('utf8')) as Record<string, unknown>;
              const hasSources =
                (Array.isArray(parsed.sources) &&
                  parsed.sources.some(
                    (s) =>
                      s &&
                      typeof s === 'object' &&
                      (s as Record<string, unknown>)._alive !== false &&
                      (s as Record<string, unknown>)._mismatch !== true,
                  )) ||
                (parsed.ok === true &&
                  typeof parsed.url === 'string' &&
                  parsed.url.length > 0 &&
                  parsed._alive !== false &&
                  parsed._mismatch !== true);
              if (hasSources && parsed.status !== 'processing') {
                PLAYBACK_CACHE.set(cacheKey, entry);
              }
            } catch {
              // ignore non-json
            }
          }
          return entry;
        } finally {
          clearTimeout(timer);
          INFLIGHT_PLAYBACK.delete(cacheKey);
        }
      })();

      INFLIGHT_PLAYBACK.set(cacheKey, p);

      try {
        const entry = await p;
        res.status(entry.status);
        res.setHeader('Content-Type', entry.contentType);
        res.setHeader('X-Cache', 'MISS');
        res.send(entry.body);
      } catch (err) {
        res.status(502).json({
          error: err instanceof Error ? err.message : 'Upstream playback proxy error',
        });
      }
    },
  );

  // Pass-through proxy for other API routes
  app.use(
    '/api',
    express.raw({ type: '*/*', limit: '2mb' }),
    async (req: Request, res: Response) => {
      try {
        const targetUrl = `${UPSTREAM_API}${req.originalUrl}`;
        const headers: Record<string, string> = {};
        if (typeof req.headers['content-type'] === 'string') {
          headers['Content-Type'] = req.headers['content-type'];
        }
        if (typeof req.headers.accept === 'string') {
          headers.Accept = req.headers.accept;
        }
        const hasBody =
          req.method !== 'GET' &&
          req.method !== 'HEAD' &&
          Buffer.isBuffer(req.body) &&
          req.body.length > 0;

        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 24000);
        try {
          const upstream = await fetch(targetUrl, {
            method: req.method,
            headers,
            body: hasBody ? (req.body as unknown as BodyInit) : undefined,
            signal: controller.signal,
          });
          const rawBuf = Buffer.from(await upstream.arrayBuffer());
          const ct = upstream.headers.get('content-type') || '';
          const buf = sanitizeJsonBuffer(rawBuf, ct);
          res.status(upstream.status);
          if (ct) res.setHeader('Content-Type', ct);
          res.send(buf);
        } finally {
          clearTimeout(timer);
        }
      } catch (err) {
        res.status(502).json({
          error: err instanceof Error ? err.message : 'Upstream proxy error',
        });
      }
    },
  );

  const isProd = process.env.NODE_ENV === 'production';
  const distDir = path.resolve(__dirname, 'dist');

  if (!isProd) {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else if (fs.existsSync(distDir)) {
    app.use(express.static(distDir));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`Server listening on http://0.0.0.0:${PORT}`);
    warmUpstreamCatalogOnBoot();
  });
}

void startServer();
