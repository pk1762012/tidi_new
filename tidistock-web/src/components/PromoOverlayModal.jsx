import React from 'react';
import { ArrowRight, Sparkles, Tag, X } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';

export default function PromoOverlayModal() {
  const { activePromo, dismissPromo, openUpgradeModal } = useApp();
  const { L } = useLanguage();

  if (!activePromo) return null;

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Special offer"
      className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-navy-950/60 p-0 sm:p-4 backdrop-blur-sm"
    >
      <div className="w-full sm:max-w-lg rounded-t-3xl sm:rounded-3xl border border-white/15 bg-gradient-to-br from-navy-950 via-navy-900 to-navy-800 p-6 sm:p-7 text-white shadow-2xl">
        <div className="flex items-start justify-between gap-4">
          <span className="inline-flex items-center gap-1.5 rounded-full border border-gold-400/40 bg-gold-500/15 px-3 py-1 text-xs font-bold text-amber-200">
            <Sparkles className="h-3.5 w-3.5 text-gold-400" />
            <span>{L(activePromo.badge)}</span>
          </span>
          <button
            type="button"
            onClick={() => dismissPromo(false)}
            aria-label="Close offer"
            className="rounded-lg p-1.5 text-slate-400 hover:bg-white/10 hover:text-white"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <h3 className="mt-4 text-xl sm:text-2xl font-extrabold tracking-tight leading-snug text-white">
          {L(activePromo.title)}
        </h3>
        <p className="mt-2 text-sm leading-relaxed text-slate-300">
          {L(activePromo.subtitle)}
        </p>

        {activePromo.couponCode && (
          <div className="mt-4 flex items-center justify-between rounded-xl border border-dashed border-gold-400/50 bg-white/5 px-4 py-3">
            <div className="flex items-center gap-2 text-xs text-slate-300">
              <Tag className="h-4 w-4 text-gold-400" />
              <span>Coupon Code</span>
            </div>
            <span className="font-mono text-base font-extrabold tracking-widest text-gold-400">
              {activePromo.couponCode}
            </span>
          </div>
        )}

        <div className="mt-6 flex flex-col sm:flex-row items-center gap-3">
          <button
            type="button"
            onClick={() => openUpgradeModal(activePromo.couponCode || '', `promo:${activePromo.id}`)}
            className="flex w-full sm:flex-1 items-center justify-center gap-2 rounded-xl bg-trust-500 px-5 py-3 text-sm font-bold text-navy-950 shadow-md hover:bg-emerald-400"
          >
            <span>{L(activePromo.ctaLabel)}</span>
            <ArrowRight className="h-4 w-4" />
          </button>
          <button
            type="button"
            onClick={() => dismissPromo(true)}
            className="w-full sm:w-auto rounded-xl border border-white/15 px-4 py-3 text-xs font-semibold text-slate-300 hover:bg-white/10"
          >
            Don’t show again
          </button>
        </div>
      </div>
    </div>
  );
}
