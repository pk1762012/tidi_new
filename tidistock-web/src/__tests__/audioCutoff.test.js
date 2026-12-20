import { describe, expect, it } from 'vitest';
import {
  FREE_AUDIO_TRIAL_MS,
  PREVIEW_CUTOFF_SECONDS,
  clampSeekTime,
  evaluateAudioAccess,
  formatDuration,
  shouldTriggerAudioCutoff,
} from '../lib/audioCutoff';

describe('audioCutoff.js — 3-day free access -> 30-second preview cutoff', () => {
  const start = 1_766_000_000_000;

  it('grants unlimited access to Pro subscribers even after trial expires', () => {
    const access = evaluateAudioAccess({
      isPro: true,
      trialStartedAt: start,
      now: start + 10 * 24 * 60 * 60 * 1000,
    });
    expect(access.mode).toBe('pro_full');
    expect(access.hasFullAccess).toBe(true);
    expect(access.cutoffSeconds).toBeNull();
    expect(shouldTriggerAudioCutoff(120, access)).toBe(false);
  });

  it('grants full access during the 3-day free trial window', () => {
    const day2 = start + 36 * 60 * 60 * 1000;
    const access = evaluateAudioAccess({
      isPro: false,
      trialStartedAt: start,
      now: day2,
    });
    expect(access.mode).toBe('trial_full');
    expect(access.hasFullAccess).toBe(true);
    expect(access.trialDaysRemaining).toBe(2);
    expect(shouldTriggerAudioCutoff(95, access)).toBe(false);
  });

  it('enforces 30-second preview cutoff after the 3-day free trial expires', () => {
    const expiredNow = start + FREE_AUDIO_TRIAL_MS + 1000;
    const access = evaluateAudioAccess({
      isPro: false,
      trialStartedAt: start,
      now: expiredNow,
    });
    expect(access.mode).toBe('preview_cutoff');
    expect(access.hasFullAccess).toBe(false);
    expect(access.cutoffSeconds).toBe(PREVIEW_CUTOFF_SECONDS);

    expect(shouldTriggerAudioCutoff(29.5, access)).toBe(false);
    expect(shouldTriggerAudioCutoff(30.0, access)).toBe(true);
    expect(shouldTriggerAudioCutoff(45, access)).toBe(true);
  });

  it('clamps scrubbing past 30s when in preview cutoff mode', () => {
    const access = evaluateAudioAccess({
      isPro: false,
      trialStartedAt: start,
      now: start + FREE_AUDIO_TRIAL_MS + 5000,
    });

    expect(clampSeekTime(15, 185, access)).toEqual({ time: 15, hitCutoff: false });
    expect(clampSeekTime(75, 185, access)).toEqual({ time: 30, hitCutoff: true });
  });

  it('allows full playback for free tracks regardless of trial expiry', () => {
    const access = evaluateAudioAccess({
      isPro: false,
      trialStartedAt: start,
      now: start + FREE_AUDIO_TRIAL_MS + 99999,
      trackRequiresPro: false,
    });
    expect(access.mode).toBe('free_full');
    expect(access.hasFullAccess).toBe(true);
  });

  it('formats durations as mm:ss', () => {
    expect(formatDuration(0)).toBe('0:00');
    expect(formatDuration(30)).toBe('0:30');
    expect(formatDuration(185)).toBe('3:05');
  });
});
