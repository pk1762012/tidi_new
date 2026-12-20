import React from 'react';
import { Link } from 'react-router-dom';
import { ArrowRight, CheckCircle2, Clock, LineChart, PlayCircle } from 'lucide-react';
import { useLanguage } from '../context/LanguageContext';
import { PREVIEW_APP_CONFIG } from '../data/previewData';

export default function ChartOfTheDayCard({ chartData }) {
  const { L, lang } = useLanguage();
  const chart = chartData || PREVIEW_APP_CONFIG.chartOfTheDay;

  if (!chart) return null;

  const takeaways = Array.isArray(chart.keyTakeaways) ? chart.keyTakeaways : [];
  const ctaRoute = chart.ctaRoute || '/academy#course-video';

  return (
    <section
      data-testid="chart-of-the-day-card"
      className="flex flex-col justify-between overflow-hidden rounded-2xl border border-slate-800 bg-gradient-to-br from-navy-950 via-navy-900 to-navy-800 text-white shadow-card"
    >
      <div className="p-5 sm:p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="inline-flex items-center gap-1.5 rounded-full bg-gold-500/20 border border-gold-400/30 px-2.5 py-0.5 text-[11px] font-bold text-amber-200">
            <LineChart className="h-3.5 w-3.5 text-gold-400" />
            <span>{L(chart.badge) || '4:00 PM Chart of the Day'}</span>
          </span>
          <span className="inline-flex items-center gap-1 font-mono text-[11px] text-slate-300">
            <Clock className="h-3.5 w-3.5 text-emerald-400" />
            <span>{chart.publishTime || '4:00 PM IST'}</span>
          </span>
        </div>

        <h3 className="text-lg sm:text-xl font-extrabold leading-snug text-white">
          {L(chart.concept)}
        </h3>

        {/* Compact Educational Concept Diagram (200-DMA + Consolidation + Volume Breakout) */}
        <div className="rounded-xl border border-white/10 bg-navy-950/70 p-3">
          <svg
            viewBox="0 0 320 92"
            role="img"
            aria-label="Educational chart illustration showing 200-DMA support, base consolidation, and volume-backed breakout"
            className="h-24 w-full"
          >
            {/* Grid lines */}
            <line x1="0" y1="26" x2="320" y2="26" stroke="rgba(148,163,184,0.18)" strokeDasharray="3 3" />
            <line x1="0" y1="54" x2="320" y2="54" stroke="rgba(148,163,184,0.18)" strokeDasharray="3 3" />
            {/* Resistance line */}
            <line x1="80" y1="34" x2="235" y2="34" stroke="#f59e0b" strokeWidth="1.5" strokeDasharray="4 3" />
            {/* Rising 200-DMA curve */}
            <path
              d="M 10 74 Q 110 64, 210 52 T 310 38"
              fill="none"
              stroke="#38bdf8"
              strokeWidth="1.75"
              opacity="0.85"
            />
            {/* Price consolidation & breakout line */}
            <polyline
              points="12,66 42,56 76,42 104,48 134,37 166,46 196,38 224,36 246,20 278,15 308,11"
              fill="none"
              stroke="#34d399"
              strokeWidth="2.5"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
            {/* Volume bars at bottom */}
            {[18, 40, 68, 96, 124, 152, 180, 208, 240, 268, 296].map((x, i) => {
              const isBreakout = i === 8;
              const h = isBreakout ? 24 : i > 8 ? 16 : 9 + (i % 3) * 3;
              return (
                <rect
                  key={x}
                  x={x}
                  y={90 - h}
                  width="12"
                  height={h}
                  rx="2"
                  fill={isBreakout ? '#10b981' : 'rgba(148,163,184,0.32)'}
                />
              );
            })}
            <text x="84" y="29" fill="#fbbf24" fontSize="8" fontWeight="700">
              BASE RESISTANCE
            </text>
            <text x="234" y="13" fill="#6ee7b7" fontSize="8" fontWeight="700">
              1.8× VOL BREAKOUT
            </text>
            <text x="14" y="84" fill="#7dd3fc" fontSize="8" fontWeight="600">
              200-DMA
            </text>
          </svg>
        </div>

        <p className="text-xs sm:text-sm leading-relaxed text-slate-300">{L(chart.summary)}</p>

        {takeaways.length > 0 && (
          <ul className="space-y-1.5 text-xs text-slate-200">
            {takeaways.map((item, idx) => (
              <li key={idx} className="flex items-start gap-2">
                <CheckCircle2 className="mt-0.5 h-3.5 w-3.5 shrink-0 text-emerald-400" />
                <span>{L(item)}</span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="border-t border-white/10 bg-white/5 px-5 py-3.5 flex flex-wrap items-center justify-between gap-3">
        <span className="text-[10px] font-semibold uppercase tracking-wider text-slate-400">
          {lang === 'kn' ? 'ಶೈಕ್ಷಣಿಕ ಚಾರ್ಟ್ ಪಾಠ' : 'Educational Concept Only'}
        </span>
        <Link
          to={ctaRoute}
          className="inline-flex items-center gap-1.5 rounded-xl bg-trust-500 px-3.5 py-2 text-xs font-extrabold text-navy-950 transition hover:bg-emerald-400"
        >
          <PlayCircle className="h-3.5 w-3.5" />
          <span>{L(chart.ctaLabel) || 'Watch Financial Planning Course (PiP Video)'}</span>
          <ArrowRight className="h-3.5 w-3.5" />
        </Link>
      </div>
    </section>
  );
}
