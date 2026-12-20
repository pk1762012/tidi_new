import React, { useState } from 'react';
import { Clock, Headphones, Lock, Pause, Play, Radio, Volume2 } from 'lucide-react';
import { useLanguage } from '../context/LanguageContext';
import { useAudioPlayer } from '../context/AudioContext';
import { useApp } from '../context/AppContext';
import { formatDuration } from '../lib/audioCutoff';

export default function MorningPulseCard({ briefing }) {
  const { lang, t } = useLanguage();
  const { isPro, isPreviewMode } = useApp();
  const {
    currentTrack,
    isPlaying,
    accessState,
    playTrack,
    togglePreviewTrialExpired,
  } = useAudioPlayer();

  // Independent audio language switch defaulting to Kannada/English based on site language
  const [audioLang, setAudioLang] = useState(lang === 'kn' ? 'kn' : 'en');

  const trackData = briefing?.tracks?.[audioLang] || briefing?.tracks?.kn || briefing?.tracks?.en;
  if (!trackData) return null;

  const isThisTrackActive = currentTrack?.id === trackData.id;
  const isThisTrackPlaying = isThisTrackActive && isPlaying;

  const handlePlay = () => {
    playTrack({
      id: trackData.id,
      title: trackData.title,
      subtitle: trackData.subtitle,
      speaker: briefing.speaker,
      durationSeconds: trackData.durationSeconds || briefing.durationSeconds || 180,
      audioUrl: trackData.audioUrl || null,
      language: audioLang,
      requiresPro: true,
    });
  };

  return (
    <div className="relative overflow-hidden rounded-3xl border border-slate-200 bg-white p-6 sm:p-7 shadow-card">
      <div className="flex flex-col gap-6 lg:flex-row lg:items-start lg:justify-between">
        {/* Left: Title + Audio Switch + Transcript Highlights */}
        <div className="flex-1 space-y-4">
          <div className="flex flex-wrap items-center gap-2">
            <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-white">
              <Radio className="h-3.5 w-3.5 text-trust-500 animate-pulse" />
              <span>{briefing.displayTime || '8:30 AM IST'}</span>
            </span>

            {isPro ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-trust-50 px-2.5 py-1 text-xs font-bold text-trust-700 border border-trust-500/20">
                {t.audio.proFullBadge}
              </span>
            ) : accessState.hasFullAccess ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-emerald-50 px-2.5 py-1 text-xs font-bold text-emerald-800 border border-emerald-200">
                {t.audio.trialBadge} · {accessState.trialDaysRemaining}d left
              </span>
            ) : (
              <span className="inline-flex items-center gap-1 rounded-full bg-amber-50 px-2.5 py-1 text-xs font-bold text-amber-800 border border-amber-200">
                <Lock className="h-3 w-3" />
                {t.audio.previewBadge}
              </span>
            )}

            {/* Kannada / English Voice Note Toggle */}
            <div className="ml-auto inline-flex items-center rounded-lg border border-slate-200 bg-slate-100 p-0.5 text-xs font-bold">
              <button
                type="button"
                onClick={() => setAudioLang('kn')}
                className={`rounded-md px-2.5 py-1 font-kannada transition ${
                  audioLang === 'kn' ? 'bg-white text-navy-900 shadow-sm' : 'text-slate-600'
                }`}
              >
                ಕನ್ನಡ Audio
              </button>
              <button
                type="button"
                onClick={() => setAudioLang('en')}
                className={`rounded-md px-2.5 py-1 transition ${
                  audioLang === 'en' ? 'bg-white text-navy-900 shadow-sm' : 'text-slate-600'
                }`}
              >
                English Audio
              </button>
            </div>
          </div>

          <div>
            <h3 className="text-xl sm:text-2xl font-extrabold tracking-tight text-navy-900">
              {trackData.title}
            </h3>
            <p className="mt-1 flex flex-wrap items-center gap-2 text-xs sm:text-sm font-medium text-slate-500">
              <Headphones className="h-4 w-4 text-trust-600" />
              <span>{trackData.subtitle}</span>
            </p>
          </div>

          <ul className="space-y-2">
            {(trackData.highlights || []).map((pt, i) => (
              <li key={i} className="flex items-start gap-2.5 text-sm text-slate-700">
                <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-trust-500" />
                <span>{pt}</span>
              </li>
            ))}
          </ul>

          {trackData.transcriptPreview && (
            <p className="rounded-xl border border-slate-200/80 bg-slate-50 p-3.5 text-xs sm:text-sm italic leading-relaxed text-slate-600">
              “{trackData.transcriptPreview}”
            </p>
          )}
        </div>

        {/* Right: Audio Play Console */}
        <div className="w-full lg:w-72 shrink-0 rounded-2xl bg-navy-900 p-5 text-white shadow-md">
          <div className="flex items-center justify-between text-xs text-slate-300">
            <span className="inline-flex items-center gap-1.5 font-semibold text-trust-400 text-emerald-400">
              <Volume2 className="h-3.5 w-3.5" />
              {audioLang === 'kn' ? 'ಕನ್ನಡ ವಾಯ್ಸ್ ನೋಟ್' : 'English Voice Note'}
            </span>
            <span className="inline-flex items-center gap-1 font-mono">
              <Clock className="h-3 w-3" />
              {formatDuration(trackData.durationSeconds || 185)}
            </span>
          </div>

          {/* Equalizer visual bars */}
          <div className="my-5 flex h-12 items-end justify-center gap-1.5">
            {[28, 52, 85, 42, 95, 64, 78, 46, 88, 58, 36, 72].map((h, idx) => (
              <div
                key={idx}
                className={`w-1.5 rounded-full transition-all duration-300 ${
                  isThisTrackPlaying ? 'bg-trust-500 animate-pulse' : 'bg-slate-600'
                }`}
                style={{
                  height: `${isThisTrackPlaying ? Math.max(24, (h + ((idx * 17) % 30)) % 100) : Math.round(h * 0.55)}%`,
                }}
              />
            ))}
          </div>

          <button
            type="button"
            onClick={handlePlay}
            className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-500 px-4 py-3 text-sm font-bold text-navy-950 shadow-sm transition hover:bg-emerald-400"
          >
            {isThisTrackPlaying ? (
              <>
                <Pause className="h-4 w-4 fill-current" />
                <span>{audioLang === 'kn' ? 'ವಿರಾಮಗೊಳಿಸಿ' : 'Pause Briefing'}</span>
              </>
            ) : (
              <>
                <Play className="h-4 w-4 fill-current" />
                <span>{audioLang === 'kn' ? 'ಈಗಲೇ ಕೇಳಿ (Play)' : 'Play Morning Pulse'}</span>
              </>
            )}
          </button>

          <p className="mt-3 text-center text-[11px] leading-snug text-slate-400">
            {isPro
              ? 'Full Pro audio · Lock-screen Media Session enabled'
              : accessState.hasFullAccess
                ? '3-day free full trial active · Switches to 30s preview after Day 3'
                : 'Trial ended · 30s preview plays before Pro unlock prompt'}
          </p>

          {!isPro && isPreviewMode && (
            <button
              type="button"
              onClick={togglePreviewTrialExpired}
              className="mt-3 w-full rounded-lg border border-white/15 bg-white/5 px-2.5 py-1.5 text-[11px] font-semibold text-slate-300 hover:bg-white/10"
            >
              {accessState.hasFullAccess
                ? 'QA Preview: Test 30s Cutoff Mode'
                : 'QA Preview: Restore 3-Day Free Trial'}
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
