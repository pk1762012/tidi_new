import React, { useMemo, useState } from 'react';
import {
  AlertTriangle,
  Calendar,
  CandlestickChart,
  Crown,
  Headphones,
  LineChart,
  Lock,
  Pause,
  Play,
  ShieldCheck,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { useAudioPlayer } from '../context/AudioContext';
import { parseInrPrice } from '../lib/stockChartMath';

const STATUS_KEYS = ['ALL', 'ACTIVE', 'HOLD', 'TARGET_HIT', 'CLOSED'];

const STATUS_BADGES = {
  ACTIVE: 'bg-emerald-100 text-emerald-800 border-emerald-200',
  HOLD: 'bg-amber-100 text-amber-800 border-amber-200',
  TARGET_HIT: 'bg-blue-100 text-blue-800 border-blue-200',
  CLOSED: 'bg-slate-100 text-slate-700 border-slate-200',
};

export default function RecommendationsPage() {
  const { recommendations, isPro, openUpgradeModal, openStockChart } = useApp();
  const { L, t } = useLanguage();
  const { currentTrack, isPlaying, playTrack } = useAudioPlayer();
  const [statusFilter, setStatusFilter] = useState('ALL');

  const filtered = useMemo(() => {
    if (statusFilter === 'ALL') return recommendations;
    return recommendations.filter((r) => r.status === statusFilter);
  }, [recommendations, statusFilter]);

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
          <LineChart className="h-3.5 w-3.5" />
          <span>Documented Research Log · Active &amp; Closed Calls</span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {t.recommendations.title}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">{t.recommendations.subtitle}</p>
      </div>

      {/* Status Filter Pills */}
      <div className="flex flex-wrap items-center gap-2">
        {STATUS_KEYS.map((key) => {
          const count =
            key === 'ALL'
              ? recommendations.length
              : recommendations.filter((r) => r.status === key).length;
          const active = statusFilter === key;
          return (
            <button
              key={key}
              type="button"
              onClick={() => setStatusFilter(key)}
              className={`inline-flex items-center gap-2 rounded-xl border px-4 py-2 text-xs sm:text-sm font-bold transition ${
                active
                  ? 'border-navy-900 bg-navy-900 text-white shadow-sm'
                  : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
              }`}
            >
              <span>{t.recommendations.filters[key]}</span>
              <span
                className={`rounded-full px-2 py-0.5 font-mono text-[11px] ${
                  active ? 'bg-white/15 text-white' : 'bg-slate-100 text-slate-600'
                }`}
              >
                {count}
              </span>
            </button>
          );
        })}
      </div>

      {/* Recommendations List */}
      <div className="space-y-5">
        {filtered.map((rec) => {
          const locked = rec.isPro && !isPro;
          const isThisPlaying = currentTrack?.id === rec.audioRationale?.id && isPlaying;

          return (
            <article key={rec.id} className="surface-card overflow-hidden">
              <div className="p-5 sm:p-6 space-y-5">
                {/* Top Row */}
                <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
                  <div className="space-y-1.5">
                    <div className="flex flex-wrap items-center gap-2">
                      <span
                        className={`inline-flex items-center rounded-full border px-2.5 py-0.5 text-[11px] font-bold uppercase ${
                          STATUS_BADGES[rec.status] || STATUS_BADGES.CLOSED
                        }`}
                      >
                        {t.recommendations.filters[rec.status] || rec.status}
                      </span>
                      <span className="text-xs font-semibold text-slate-500">{L(rec.sector)}</span>
                      <span className="text-xs text-slate-400">· Published {rec.publishedAt}</span>
                    </div>

                    <div className="flex flex-wrap items-center gap-2.5 pt-1">
                      {locked ? (
                        <>
                          <span
                            aria-hidden="true"
                            className="blur-teaser font-mono text-2xl font-extrabold text-navy-900"
                          >
                            {rec.symbol}
                          </span>
                          <span className="inline-flex items-center gap-1 rounded-lg bg-navy-900 px-2.5 py-1 text-xs font-bold text-gold-400">
                            <Lock className="h-3.5 w-3.5" />
                            <span>{t.recommendations.lockedTicker}</span>
                          </span>
                        </>
                      ) : (
                        <>
                          <h2 className="font-mono text-2xl font-extrabold text-navy-900">
                            {rec.symbol}
                          </h2>
                          <span className="text-base font-semibold text-slate-600">
                            {rec.companyName}
                          </span>
                          <button
                            type="button"
                            onClick={() =>
                              openStockChart({
                                symbol: rec.symbol,
                                exchange: rec.exchange || 'NSE',
                                lastPrice: parseInrPrice(rec.cmp),
                              })
                            }
                            aria-label={`View chart for ${rec.symbol}`}
                            title={`View ${rec.symbol} chart & fundamentals`}
                            className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-slate-50 px-2.5 py-1 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                          >
                            <CandlestickChart className="h-4 w-4 text-trust-600" />
                            <span>Chart</span>
                          </button>
                        </>
                      )}
                    </div>
                  </div>

                  {/* Price & Horizon Strip */}
                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 rounded-2xl border border-slate-200 bg-slate-50 p-3.5 text-xs">
                    <div>
                      <p className="text-[10px] font-bold uppercase text-slate-400">
                        {t.recommendations.entryRange}
                      </p>
                      <p
                        className={`mt-0.5 font-mono font-bold text-navy-900 tabular-nums ${
                          locked ? 'blur-teaser' : ''
                        }`}
                      >
                        {rec.entryRange}
                      </p>
                    </div>
                    <div>
                      <p className="text-[10px] font-bold uppercase text-slate-400">Ref CMP</p>
                      <p
                        className={`mt-0.5 font-mono font-bold text-slate-700 tabular-nums ${
                          locked ? 'blur-teaser' : ''
                        }`}
                      >
                        {rec.cmp}
                      </p>
                    </div>
                    <div>
                      <p className="text-[10px] font-bold uppercase text-slate-400">
                        {t.recommendations.target} ({t.recommendations.upsideNote})
                      </p>
                      <p
                        className={`mt-0.5 font-mono font-bold text-trust-700 tabular-nums ${
                          locked ? 'blur-teaser' : ''
                        }`}
                      >
                        {rec.target}
                      </p>
                    </div>
                    <div>
                      <p className="text-[10px] font-bold uppercase text-slate-400">
                        {t.recommendations.horizon}
                      </p>
                      <p className="mt-0.5 font-bold text-navy-900">{L(rec.horizon)}</p>
                    </div>
                  </div>
                </div>

                {/* Thesis & Risks Grid */}
                <div className="grid grid-cols-1 gap-4 lg:grid-cols-12">
                  <div className="lg:col-span-7 space-y-2">
                    <p className="text-xs font-extrabold uppercase tracking-wider text-navy-900">
                      Investment Thesis
                    </p>
                    <p className="text-sm leading-relaxed text-slate-700">
                      {locked ? L(rec.teaserThesis) : L(rec.fullThesis)}
                    </p>

                    {/* Dated updates timeline */}
                    {rec.updates?.length > 0 && (
                      <div className="pt-2 space-y-1.5">
                        <p className="text-[11px] font-bold uppercase tracking-wider text-slate-400 flex items-center gap-1">
                          <Calendar className="h-3 w-3" />
                          <span>Dated Research Updates</span>
                        </p>
                        {rec.updates.map((upd, idx) => (
                          <div
                            key={idx}
                            className="rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-xs text-slate-700"
                          >
                            <span className="font-mono font-bold text-navy-900 mr-2">
                              {upd.date}:
                            </span>
                            <span>{L(upd.note)}</span>
                          </div>
                        ))}
                      </div>
                    )}
                  </div>

                  {/* Downside Risks */}
                  <div className="lg:col-span-5 rounded-2xl border border-red-200/80 bg-red-50/60 p-4 space-y-2">
                    <p className="flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-red-700">
                      <AlertTriangle className="h-3.5 w-3.5" />
                      <span>Key Downside Risks</span>
                    </p>
                    <ul className="space-y-1.5 text-xs leading-relaxed text-red-950">
                      {(rec.risks || []).map((risk, idx) => (
                        <li key={idx} className="flex items-start gap-2">
                          <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-red-500" />
                          <span>{L(risk)}</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                </div>

                {/* Action Footer: 60s Voice Rationale + Pro Unlock */}
                <div className="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-4">
                  {rec.audioRationale && (
                    <button
                      type="button"
                      onClick={() =>
                        playTrack({
                          id: rec.audioRationale.id,
                          title: L(rec.audioRationale.title),
                          speaker: rec.audioRationale.speaker,
                          durationSeconds: rec.audioRationale.durationSeconds || 60,
                          audioUrl: null,
                          requiresPro: rec.isPro,
                        })
                      }
                      className="inline-flex items-center gap-2 rounded-xl bg-navy-900 px-4 py-2.5 text-xs sm:text-sm font-bold text-white hover:bg-navy-800"
                    >
                      {isThisPlaying ? (
                        <Pause className="h-4 w-4 fill-current text-trust-500" />
                      ) : (
                        <Play className="h-4 w-4 fill-current text-trust-500" />
                      )}
                      <Headphones className="h-4 w-4 text-emerald-400" />
                      <span>{L(rec.audioRationale.title)}</span>
                    </button>
                  )}

                  {locked ? (
                    <button
                      type="button"
                      onClick={() => openUpgradeModal('YTKANNADA', `rec_unlock:${rec.id}`)}
                      className="inline-flex items-center gap-2 rounded-xl bg-trust-600 px-4 py-2.5 text-xs sm:text-sm font-bold text-white hover:bg-trust-700"
                    >
                      <Crown className="h-4 w-4 text-gold-400" />
                      <span>Unlock Symbol, Entry Zone &amp; Target</span>
                    </button>
                  ) : (
                    <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-slate-500">
                      <ShieldCheck className="h-4 w-4 text-trust-600" />
                      <span>SEBI RA Documented Call · No Assured Returns</span>
                    </span>
                  )}
                </div>
              </div>
            </article>
          );
        })}
      </div>
    </div>
  );
}
