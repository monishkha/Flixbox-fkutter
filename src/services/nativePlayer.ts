import { Capacitor, registerPlugin } from '@capacitor/core';

export interface NativePlayerSubtitle {
  url: string;
  lang: string;
}

export interface NativePlayerCandidate {
  url: string;
  label: string;
  quality: string;
  languages?: string[];
  headers?: Record<string, string>;
  isHls?: boolean;
  subtitles?: NativePlayerSubtitle[];
}

export interface NativePlayerOpenOptions {
  title: string;
  subtitle?: string;
  season?: number;
  episode?: number;
  isLive?: boolean;
  hasNextEpisode?: boolean;
  nextEpisodeLabel?: string;
  initialPositionMs?: number;
  activeIndex?: number;
  candidates: NativePlayerCandidate[];
}

export interface NativePlayerResult {
  positionMs: number;
  durationMs: number;
  playNext?: boolean;
  completed?: boolean;
  activeIndex?: number;
}

export interface FlixBoxPlayerPlugin {
  play(options: NativePlayerOpenOptions): Promise<NativePlayerResult>;
  updateCandidates(options: { candidates: NativePlayerCandidate[] }): Promise<void>;
}

export const FlixBoxPlayer = registerPlugin<FlixBoxPlayerPlugin>('FlixBoxPlayer');

export function isAndroidNative(): boolean {
  try {
    return Capacitor.isNativePlatform() && Capacitor.getPlatform() === 'android';
  } catch {
    return false;
  }
}

export function isCapacitorNative(): boolean {
  try {
    return Capacitor.isNativePlatform();
  } catch {
    return false;
  }
}
