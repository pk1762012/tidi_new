import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ArrowRight, ChevronLeft, ChevronRight, Sparkles } from 'lucide-react';
import { useLanguage } from '../context/LanguageContext';
import { useApp } from '../context/AppContext';

const ACCENT_STYLES = {
  emerald: 'from-navy-950 via-navy-900 to-emerald-950 border-trust-500/30',
  navy: 'from-navy-950 via-navy-800 to-slate-900 border-slate-700/80',
  gold: 'from-navy-950 via-navy-900 to-amber-950/90 border-gold-500/35',
};

export default function BannerCarousel({ banners = [] }) {
  const { L } = useLanguage();
  const { openUpgradeModal } = useApp();
  const navigate = useNavigate();
  const [index, setIndex] = useState(0);
  const [paused, setPaused] = useState(false);

  const count = banners.length;

  useEffect(() => {
    if (count <= 1 || paused) return undefined;
    const id = setInterval(() => {
      setIndex((prev) => (prev + 1) % count);
    }, 6500);
    return () => clearInterval(id);
  }, [count, paused]);

  if (count === 0) return null;

  const active = banners[index % count];
  const gradientClass = ACCENT_STYLES[active.accent] || ACCENT_STYLES.navy;

  const handleAction = () => {
    if (active.actionType === 'checkout') {
      openUpgradeModal(active.couponCode || '', `banner:${active.id}`);
      return;
    }
    if (active.actionType === 'url' && active.actionTarget) {
      window.open(active.actionTarget, '_blank', 'noopener,noreferrer');
      return;
    }
    if (active.actionTarget) {
      navigate(active.actionTarget);
    }
  };

  return (
    <section
      onMouseEnter={() => setPaused(true)}
      onMouseLeave={() => setPaused(false)}
      aria-label="Featured announcements"
      className={`relative overflow-hidden rounded-3xl border bg-gradient-to-br p-6 sm:p-8 lg:p-10 text-white shadow-elevated transition-all ${gradientClass}`}
    >
      {/* Decorative grid overlay */}
      <div
        className="pointer-events-none absolute inset-0 opacity-15"
        style={{
          backgroundImage:
            'radial-gradient(circle at 1px 1px, rgba(255,255,255,0.28) 1px, transparent 0)',
          backgroundSize: '26px 26px',
        }}
      />

      <div className="relative z-10 flex flex-col justify-between gap-6 lg:flex-row lg:items-end">
        <div className="max-w-3xl space-y-3">
          <div className="inline-flex items-center gap-2 rounded-full border border-white/15 bg-white/10 px-3 py-1 text-xs font-bold tracking-wide text-trust-100 backdrop-blur-sm">
            <Sparkles className="h-3.5 w-3.5 text-gold-400" />
            <span>{L(active.tag)}</span>
            <span className="text-white/40">•</span>
            <span className="font-mono text-[11px] text-white/75">
              {index + 1}/{count}
            </span>
          </div>

          <h1 className="text-2xl sm:text-3xl lg:text-4xl font-extrabold tracking-tight leading-tight text-white">
            {L(active.title)}
          </h1>

          <p className="max-w-2xl text-sm sm:text-base leading-relaxed text-slate-300">
            {L(active.subtitle)}
          </p>

          <div className="pt-2 flex flex-wrap items-center gap-3">
            <button
              type="button"
              onClick={handleAction}
              className="inline-flex items-center gap-2 rounded-xl bg-trust-500 px-5 py-3 text-sm font-bold text-navy-950 shadow-md transition hover:bg-trust-400 hover:bg-emerald-400"
            >
              <span>{L(active.ctaLabel)}</span>
              <ArrowRight className="h-4 w-4" />
            </button>

            {active.couponCode && (
              <span className="inline-flex items-center rounded-xl border border-gold-400/40 bg-gold-500/10 px-3.5 py-2.5 font-mono text-xs font-bold text-gold-300 text-amber-200">
                CODE: {active.couponCode}
              </span>
            )}
          </div>
        </div>

        {/* Carousel controls */}
        {count > 1 && (
          <div className="flex items-center justify-between lg:flex-col lg:items-end gap-4">
            <div className="flex items-center gap-1.5">
              {banners.map((b, i) => (
                <button
                  key={b.id}
                  type="button"
                  aria-label={`Banner ${i + 1}`}
                  onClick={() => setIndex(i)}
                  className={`h-2 rounded-full transition-all ${
                    i === index ? 'w-8 bg-trust-500' : 'w-2 bg-white/30 hover:bg-white/50'
                  }`}
                />
              ))}
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                aria-label="Previous banner"
                onClick={() => setIndex((prev) => (prev - 1 + count) % count)}
                className="flex h-9 w-9 items-center justify-center rounded-xl border border-white/15 bg-white/10 text-white hover:bg-white/20"
              >
                <ChevronLeft className="h-4 w-4" />
              </button>
              <button
                type="button"
                aria-label="Next banner"
                onClick={() => setIndex((prev) => (prev + 1) % count)}
                className="flex h-9 w-9 items-center justify-center rounded-xl border border-white/15 bg-white/10 text-white hover:bg-white/20"
              >
                <ChevronRight className="h-4 w-4" />
              </button>
            </div>
          </div>
        )}
      </div>
    </section>
  );
}
