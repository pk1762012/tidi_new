import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import {
  TRIAL_START_STORAGE_KEY,
  clampSeekTime,
  evaluateAudioAccess,
  shouldTriggerAudioCutoff,
} from '../lib/audioCutoff';

const AudioContext = createContext(null);
const SPEED_OPTIONS = [1, 1.25, 1.5, 2];

function readOrInitTrialStart() {
  try {
    const existing = window.localStorage.getItem(TRIAL_START_STORAGE_KEY);
    if (existing && !Number.isNaN(Number(existing))) {
      return Number(existing);
    }
    const now = Date.now();
    window.localStorage.setItem(TRIAL_START_STORAGE_KEY, String(now));
    return now;
  } catch {
    return Date.now();
  }
}

export function AudioProvider({ children, isPro = false, onCutoffUpgrade }) {
  const audioRef = useRef(null);
  const simTimerRef = useRef(null);
  const cutoffFiredRef = useRef(false);

  const [trialStartedAt, setTrialStartedAt] = useState(() => readOrInitTrialStart());
  const [currentTrack, setCurrentTrack] = useState(null);
  const [isPlaying, setIsPlaying] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const [playbackRate, setPlaybackRate] = useState(1);
  const [cutoffHit, setCutoffHit] = useState(false);

  const accessState = useMemo(
    () =>
      evaluateAudioAccess({
        isPro,
        trialStartedAt,
        trackRequiresPro: currentTrack?.requiresPro !== false,
      }),
    [isPro, trialStartedAt, currentTrack],
  );

  const stopSimulation = useCallback(() => {
    if (simTimerRef.current) {
      clearInterval(simTimerRef.current);
      simTimerRef.current = null;
    }
  }, []);

  const triggerCutoff = useCallback(() => {
    stopSimulation();
    if (audioRef.current) {
      audioRef.current.pause();
    }
    setIsPlaying(false);
    setCutoffHit(true);
    if (!cutoffFiredRef.current) {
      cutoffFiredRef.current = true;
      if (onCutoffUpgrade) {
        onCutoffUpgrade('YTKANNADA', 'audio_preview_cutoff');
      }
    }
  }, [onCutoffUpgrade, stopSimulation]);

  // Clear cutoff flag if user upgrades to Pro mid-session
  useEffect(() => {
    if (isPro && cutoffHit) {
      setCutoffHit(false);
      cutoffFiredRef.current = false;
    }
  }, [isPro, cutoffHit]);

  const pause = useCallback(() => {
    stopSimulation();
    if (audioRef.current) {
      audioRef.current.pause();
    }
    setIsPlaying(false);
  }, [stopSimulation]);

  const startPlaybackClock = useCallback(
    (track, rate) => {
      stopSimulation();
      const targetDuration = track.durationSeconds || 60;

      if (track.audioUrl && audioRef.current) {
        audioRef.current.playbackRate = rate;
        audioRef.current.play().catch(() => {
          // Fallback to smooth timer if browser blocks or offline URL fails
          simTimerRef.current = setInterval(() => {
            setCurrentTime((prev) => {
              const next = prev + 0.25 * rate;
              if (next >= targetDuration) {
                stopSimulation();
                setIsPlaying(false);
                return targetDuration;
              }
              return next;
            });
          }, 250);
        });
      } else {
        simTimerRef.current = setInterval(() => {
          setCurrentTime((prev) => {
            const next = prev + 0.25 * rate;
            if (next >= targetDuration) {
              stopSimulation();
              setIsPlaying(false);
              return targetDuration;
            }
            return next;
          });
        }, 250);
      }
    },
    [stopSimulation],
  );

  // Enforce 30-second preview cutoff whenever currentTime ticks
  useEffect(() => {
    if (!currentTrack || !isPlaying) return;
    if (shouldTriggerAudioCutoff(currentTime, accessState)) {
      setCurrentTime(accessState.cutoffSeconds);
      triggerCutoff();
    }
  }, [currentTime, isPlaying, accessState, currentTrack, triggerCutoff]);

  const playTrack = useCallback(
    (track) => {
      if (!track) return;
      cutoffFiredRef.current = false;
      setCutoffHit(false);

      const sameTrack = currentTrack?.id === track.id;
      const trackDuration = track.durationSeconds || 60;

      if (sameTrack) {
        if (isPlaying) {
          pause();
          return;
        }
        const nextAccess = evaluateAudioAccess({
          isPro,
          trialStartedAt,
          trackRequiresPro: track.requiresPro !== false,
        });
        if (shouldTriggerAudioCutoff(currentTime, nextAccess)) {
          triggerCutoff();
          return;
        }
        setIsPlaying(true);
        startPlaybackClock(track, playbackRate);
        return;
      }

      stopSimulation();
      setCurrentTrack(track);
      setDuration(trackDuration);
      setCurrentTime(0);
      setIsPlaying(true);

      if (audioRef.current) {
        if (track.audioUrl) {
          audioRef.current.src = track.audioUrl;
          audioRef.current.currentTime = 0;
        } else {
          audioRef.current.removeAttribute('src');
        }
      }

      startPlaybackClock(track, playbackRate);
    },
    [currentTrack, isPlaying, pause, isPro, trialStartedAt, currentTime, triggerCutoff, startPlaybackClock, playbackRate, stopSimulation],
  );

  const togglePlayPause = useCallback(() => {
    if (!currentTrack) return;
    if (isPlaying) {
      pause();
      return;
    }
    if (shouldTriggerAudioCutoff(currentTime, accessState)) {
      triggerCutoff();
      return;
    }
    setIsPlaying(true);
    startPlaybackClock(currentTrack, playbackRate);
  }, [currentTrack, isPlaying, pause, currentTime, accessState, triggerCutoff, startPlaybackClock, playbackRate]);

  const seek = useCallback(
    (requestedSeconds) => {
      if (!currentTrack) return;
      const { time, hitCutoff } = clampSeekTime(requestedSeconds, duration || currentTrack.durationSeconds || 60, accessState);
      setCurrentTime(time);
      if (audioRef.current && currentTrack.audioUrl) {
        try {
          audioRef.current.currentTime = time;
        } catch {
          // ignore
        }
      }
      if (hitCutoff) {
        triggerCutoff();
      }
    },
    [currentTrack, duration, accessState, triggerCutoff],
  );

  const cycleSpeed = useCallback(() => {
    setPlaybackRate((prev) => {
      const idx = SPEED_OPTIONS.indexOf(prev);
      const next = SPEED_OPTIONS[(idx + 1) % SPEED_OPTIONS.length];
      if (audioRef.current) {
        audioRef.current.playbackRate = next;
      }
      if (isPlaying && currentTrack) {
        startPlaybackClock(currentTrack, next);
      }
      return next;
    });
  }, [isPlaying, currentTrack, startPlaybackClock]);

  const closePlayer = useCallback(() => {
    pause();
    setCurrentTrack(null);
    setCurrentTime(0);
    setCutoffHit(false);
  }, [pause]);

  /**
   * Toggle trial window between active 3-day trial and expired state (useful for
   * previewing the 30-second gate without waiting 72 hours).
   */
  const togglePreviewTrialExpired = useCallback(() => {
    const expiredTs = Date.now() - 4 * 24 * 60 * 60 * 1000;
    const freshTs = Date.now();
    const isCurrentlyExpired = !evaluateAudioAccess({ isPro: false, trialStartedAt }).hasFullAccess;
    const nextTs = isCurrentlyExpired ? freshTs : expiredTs;
    try {
      window.localStorage.setItem(TRIAL_START_STORAGE_KEY, String(nextTs));
    } catch {
      // ignore
    }
    cutoffFiredRef.current = false;
    setCutoffHit(false);
    setTrialStartedAt(nextTs);
  }, [trialStartedAt]);

  // Wire Media Session API for lock-screen / hardware media controls
  useEffect(() => {
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator) || !currentTrack) return;
    try {
      if (typeof window !== 'undefined' && 'MediaMetadata' in window) {
        navigator.mediaSession.metadata = new window.MediaMetadata({
          title: currentTrack.title || 'TIDI Morning Pulse',
          artist: currentTrack.speaker || 'Manoj Kumar · TIDI Wealth',
          album: 'TIDI Wealth Research Audio',
        });
      }
      navigator.mediaSession.playbackState = isPlaying ? 'playing' : 'paused';
      navigator.mediaSession.setActionHandler('play', () => togglePlayPause());
      navigator.mediaSession.setActionHandler('pause', () => pause());
      navigator.mediaSession.setActionHandler('seekbackward', () => seek(currentTime - 10));
      navigator.mediaSession.setActionHandler('seekforward', () => seek(currentTime + 10));
      navigator.mediaSession.setActionHandler('seekto', (details) => {
        if (typeof details?.seekTime === 'number') {
          seek(details.seekTime);
        }
      });
    } catch {
      // MediaSession optional in headless/older browsers
    }
  }, [currentTrack, isPlaying, togglePlayPause, pause, seek, currentTime]);

  useEffect(() => () => stopSimulation(), [stopSimulation]);

  const value = useMemo(
    () => ({
      currentTrack,
      isPlaying,
      currentTime,
      duration,
      playbackRate,
      accessState,
      cutoffHit,
      playTrack,
      togglePlayPause,
      pause,
      seek,
      cycleSpeed,
      closePlayer,
      togglePreviewTrialExpired,
    }),
    [
      currentTrack,
      isPlaying,
      currentTime,
      duration,
      playbackRate,
      accessState,
      cutoffHit,
      playTrack,
      togglePlayPause,
      pause,
      seek,
      cycleSpeed,
      closePlayer,
      togglePreviewTrialExpired,
    ],
  );

  return (
    <AudioContext.Provider value={value}>
      <audio
        ref={audioRef}
        preload="none"
        onTimeUpdate={(e) => {
          if (currentTrack?.audioUrl) {
            setCurrentTime(e.currentTarget.currentTime);
          }
        }}
        onLoadedMetadata={(e) => {
          if (e.currentTarget.duration && Number.isFinite(e.currentTarget.duration)) {
            setDuration(e.currentTarget.duration);
          }
        }}
        onEnded={() => setIsPlaying(false)}
      />
      {children}
    </AudioContext.Provider>
  );
}

export function useAudioPlayer() {
  const ctx = useContext(AudioContext);
  if (!ctx) throw new Error('useAudioPlayer must be used within AudioProvider');
  return ctx;
}
