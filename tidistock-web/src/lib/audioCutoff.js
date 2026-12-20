/**
 * Audio Trial & 30-Second Preview Cutoff Rules for Morning Pulse & Research Audio.
 *
 * Business Rule:
 * - Paid Pro subscribers get unlimited full-length audio playback.
 * - New free users receive 3 full days (72 hours) of full-length Morning Pulse audio
 *   from their first listening session.
 * - After the 3-day free window expires, non-Pro users can still play a 30-second
 *   preview of any Morning Pulse or "Why I Picked This" audio note; at 30.0s,
 *   playback pauses cleanly and triggers the Upgrade Sheet.
 */

export const FREE_AUDIO_TRIAL_DAYS = 3;
export const FREE_AUDIO_TRIAL_MS = FREE_AUDIO_TRIAL_DAYS * 24 * 60 * 60 * 1000;
export const PREVIEW_CUTOFF_SECONDS = 30;
export const TRIAL_START_STORAGE_KEY = 'tidi_audio_trial_started_at';

/**
 * Determine a user's current audio entitlement state.
 */
export function evaluateAudioAccess({
  isPro = false,
  trialStartedAt = null,
  now = Date.now(),
  trackRequiresPro = true,
  previewLimitSeconds = PREVIEW_CUTOFF_SECONDS,
} = {}) {
  if (isPro) {
    return {
      mode: 'pro_full',
      hasFullAccess: true,
      cutoffSeconds: null,
      trialDaysRemaining: 0,
      trialHoursRemaining: 0,
    };
  }

  if (!trackRequiresPro) {
    return {
      mode: 'free_full',
      hasFullAccess: true,
      cutoffSeconds: null,
      trialDaysRemaining: 0,
      trialHoursRemaining: 0,
    };
  }

  const startTs = trialStartedAt ? Number(trialStartedAt) : now;
  const elapsedMs = Math.max(0, now - startTs);
  const remainingMs = Math.max(0, FREE_AUDIO_TRIAL_MS - elapsedMs);

  if (remainingMs > 0) {
    const trialHoursRemaining = Math.ceil(remainingMs / (60 * 60 * 1000));
    const trialDaysRemaining = Math.ceil(remainingMs / (24 * 60 * 60 * 1000));
    return {
      mode: 'trial_full',
      hasFullAccess: true,
      cutoffSeconds: null,
      trialDaysRemaining,
      trialHoursRemaining,
    };
  }

  return {
    mode: 'preview_cutoff',
    hasFullAccess: false,
    cutoffSeconds: previewLimitSeconds,
    trialDaysRemaining: 0,
    trialHoursRemaining: 0,
  };
}

/**
 * Check whether playback at `currentTimeSeconds` has hit the preview cutoff.
 */
export function shouldTriggerAudioCutoff(currentTimeSeconds, accessState) {
  if (!accessState || accessState.hasFullAccess) return false;
  if (typeof accessState.cutoffSeconds !== 'number') return false;
  return Number(currentTimeSeconds) >= accessState.cutoffSeconds;
}

/**
 * Clamp a seek target so expired free users cannot scrub past the 30-second gate.
 */
export function clampSeekTime(requestedSeconds, durationSeconds, accessState) {
  const safeDuration = Math.max(0, Number(durationSeconds) || 0);
  const bounded = Math.min(Math.max(0, Number(requestedSeconds) || 0), safeDuration);
  if (!accessState || accessState.hasFullAccess || typeof accessState.cutoffSeconds !== 'number') {
    return { time: bounded, hitCutoff: false };
  }
  if (bounded >= accessState.cutoffSeconds) {
    return { time: accessState.cutoffSeconds, hitCutoff: true };
  }
  return { time: bounded, hitCutoff: false };
}

/**
 * Format seconds as mm:ss.
 */
export function formatDuration(seconds) {
  const total = Math.max(0, Math.floor(Number(seconds) || 0));
  const mins = Math.floor(total / 60);
  const secs = total % 60;
  return `${mins}:${secs.toString().padStart(2, '0')}`;
}
