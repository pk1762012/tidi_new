import React from 'react';
import { Shield } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { useAudioPlayer } from '../context/AudioContext';

export default function ConsentBar() {
  const { consentStatus, handleConsentDecision } = useApp();
  const { t } = useLanguage();
  const { currentTrack } = useAudioPlayer();

  if (consentStatus !== 'pending') return null;

  return (
    <aside
      aria-label="Cookie and attribution consent"
      className={`fixed left-4 z-40 max-w-sm rounded-2xl border border-slate-200 bg-white/95 p-4 shadow-elevated backdrop-blur-md transition-all ${
        currentTrack ? 'bottom-24 sm:bottom-20' : 'bottom-4'
      }`}
    >
      <div className="flex items-start gap-3">
        <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg bg-navy-900 text-trust-500">
          <Shield className="h-4 w-4" />
        </div>
        <div className="space-y-2">
          <p className="text-xs font-bold text-navy-900">{t.consent.title}</p>
          <p className="text-[11px] leading-relaxed text-slate-600">{t.consent.body}</p>
          <div className="flex items-center gap-2 pt-1">
            <button
              type="button"
              onClick={() => handleConsentDecision('accepted')}
              className="rounded-lg bg-navy-900 px-3 py-1.5 text-xs font-bold text-white hover:bg-navy-800"
            >
              {t.consent.accept}
            </button>
            <button
              type="button"
              onClick={() => handleConsentDecision('declined')}
              className="rounded-lg border border-slate-200 bg-white px-3 py-1.5 text-xs font-semibold text-slate-600 hover:bg-slate-50"
            >
              {t.consent.decline}
            </button>
          </div>
        </div>
      </div>
    </aside>
  );
}
