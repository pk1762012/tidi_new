import React from 'react';
import { Crown, Lock, Pause, Play, RotateCcw, Volume2, X } from 'lucide-react';
import { useAudioPlayer } from '../context/AudioContext';
import { useLanguage } from '../context/LanguageContext';
import { useApp } from '../context/AppContext';
import { formatDuration } from '../lib/audioCutoff';

export default function AudioPlayerBar() {
  const {
    currentTrack,
    isPlaying,
    currentTime,
    duration,
    playbackRate,
    accessState,
    cutoffHit,
    togglePlayPause,
    seek,
    cycleSpeed,
    closePlayer,
  } = useAudioPlayer();
  const { t } = useLanguage();
  const { openUpgradeModal } = useApp();

  if (!currentTrack) return null;

  const totalDuration = Math.max(1, duration || currentTrack.durationSeconds || 60);
  const progressPct = Math.min(100, (currentTime / totalDuration) * 100);
  const cutoffPct =
    !accessState.hasFullAccess && accessState.cutoffSeconds
      ? Math.min(100, (accessState.cutoffSeconds / totalDuration) * 100)
      : null;

  return (
    <div
      role="region"
      aria-label="Persistent audio player"
      className="fixed bottom-0 inset-x-0 z-50 border-t border-white/10 glass-navy text-white shadow-dock"
    >
      <div className="mx-auto max-w-7xl px-4 py-3 sm:px-6 lg:px-8">
        {cutoffHit && (
          <div className="mb-2.5 flex flex-wrap items-center justify-between gap-2 rounded-xl border border-gold-400/40 bg-gold-500/15 px-3.5 py-2 text-xs">
            <div className="flex items-center gap-2 text-amber-100">
              <Lock className="h-3.5 w-3.5 text-gold-400 shrink-0" />
              <span className="font-bold">{t.audio.cutoffTitle}:</span>
              <span className="hidden sm:inline text-slate-200">{t.audio.cutoffDesc}</span>
            </div>
            <button
              type="button"
              onClick={() => openUpgradeModal('YTKANNADA', 'audio_player_cutoff_banner')}
              className="inline-flex items-center gap-1.5 rounded-lg bg-gold-400 px-3 py-1 font-bold text-navy-950 hover:bg-amber-300"
            >
              <Crown className="h-3.5 w-3.5" />
              <span>{t.audio.unlockNow}</span>
            </button>
          </div>
        )}

        <div className="flex flex-col gap-2.5 sm:flex-row sm:items-center sm:gap-5">
          {/* Play controls + Title */}
          <div className="flex items-center gap-3 min-w-0 sm:w-80">
            <button
              type="button"
              onClick={togglePlayPause}
              aria-label={isPlaying ? 'Pause audio' : 'Play audio'}
              className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-trust-500 text-navy-950 shadow-sm transition hover:bg-emerald-400"
            >
              {isPlaying ? (
                <Pause className="h-4 w-4 fill-current" />
              ) : (
                <Play className="h-4 w-4 fill-current ml-0.5" />
              )}
            </button>

            <button
              type="button"
              onClick={() => seek(Math.max(0, currentTime - 10))}
              aria-label="Rewind 10 seconds"
              className="hidden sm:flex h-8 w-8 shrink-0 items-center justify-center rounded-lg border border-white/15 bg-white/5 text-slate-300 hover:bg-white/10"
              title="-10s"
            >
              <RotateCcw className="h-3.5 w-3.5" />
            </button>

            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-bold text-white">{currentTrack.title}</p>
              <p className="flex items-center gap-1.5 truncate text-xs text-slate-400">
                <Volume2 className="h-3 w-3 text-trust-500 shrink-0" />
                <span>{currentTrack.speaker || 'Manoj Kumar, SEBI RA'}</span>
                {cutoffPct !== null && (
                  <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-300">
                    30s Preview
                  </span>
                )}
              </p>
            </div>
          </div>

          {/* Scrubber */}
          <div className="flex flex-1 items-center gap-3">
            <span className="w-10 text-right font-mono text-xs text-slate-300 tabular-nums">
              {formatDuration(currentTime)}
            </span>

            <div className="relative flex-1 flex items-center">
              <input
                type="range"
                min={0}
                max={totalDuration}
                step={0.5}
                value={currentTime}
                onChange={(e) => seek(Number(e.target.value))}
                aria-label="Audio progress"
                className="relative z-10 h-1.5 w-full cursor-pointer appearance-none rounded-full bg-slate-700 accent-emerald-400"
              />
              {/* Visual 30s lock marker */}
              {cutoffPct !== null && (
                <div
                  title="30-second free preview limit"
                  style={{ left: `${cutoffPct}%` }}
                  className="pointer-events-none absolute top-1/2 -translate-y-1/2 h-3.5 w-0.5 bg-amber-400"
                />
              )}
              <div
                style={{ width: `${progressPct}%` }}
                className="pointer-events-none absolute left-0 top-1/2 -translate-y-1/2 h-1.5 rounded-full bg-trust-500/60"
              />
            </div>

            <span className="w-10 font-mono text-xs text-slate-400 tabular-nums">
              {formatDuration(totalDuration)}
            </span>
          </div>

          {/* Speed & Close */}
          <div className="flex items-center justify-end gap-2">
            <button
              type="button"
              onClick={cycleSpeed}
              className="rounded-lg border border-white/15 bg-white/5 px-2.5 py-1 font-mono text-xs font-bold text-slate-200 hover:bg-white/15"
              title="Playback speed"
            >
              {playbackRate}x
            </button>
            <button
              type="button"
              onClick={closePlayer}
              aria-label="Close audio player"
              className="flex h-8 w-8 items-center justify-center rounded-lg border border-white/15 bg-white/5 text-slate-400 hover:bg-white/15 hover:text-white"
            >
              <X className="h-4 w-4" />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
