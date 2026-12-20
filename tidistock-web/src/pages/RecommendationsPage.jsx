import React, { useMemo, useState } from 'react';
import {
  Calendar,
  CandlestickChart,
  Crown,
  LineChart,
  Lock,
  RefreshCw,
  ShieldCheck,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { isRecommendationLocked } from '../lib/api';

const STATUS_FILTERS = [
  { key: 'ALL', label: 'All Calls' },
  { key: 'LIVE', label: 'Live' },
  { key: 'CLOSED', label: 'Closed' },
];

function isLiveStatus(status) {
  return String(status || '').toUpperCase() === 'LIVE';
}

function formatStatusLabel(status) {
  const s = String(status || '').toUpperCase();
  if (s === 'LIVE') return 'LIVE';
  if (s === 'BOOKED_PROFIT') return 'BOOKED PROFIT';
  if (s === 'BOOKED_LOSS') return 'BOOKED LOSS';
  if (s === 'CLOSED') return 'CLOSED';
  return s || 'CLOSED';
}

function statusBadgeClass(status) {
  const s = String(status || '').toUpperCase();
  if (s === 'LIVE') return 'bg-emerald-100 text-emerald-800 border-emerald-200';
  if (s === 'BOOKED_PROFIT') return 'bg-blue-100 text-blue-800 border-blue-200';
  if (s === 'BOOKED_LOSS') return 'bg-amber-100 text-amber-800 border-amber-200';
  return 'bg-slate-100 text-slate-700 border-slate-200';
}

function formatTypeLabel(type) {
  return String(type || 'LONG_TERM')
    .replace(/_/g, ' ')
    .trim();
}

function formatDate(raw) {
  if (!raw) return '—';
  const str = String(raw);
  const iso = str.slice(0, 10);
  if (/^\d{4}-\d{2}-\d{2}$/.test(iso)) return iso;
  const d = new Date(str);
  return Number.isNaN(d.getTime()) ? str : d.toISOString().slice(0, 10);
}

function formatInr(val) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `₹${Number(val).toLocaleString('en-IN', {
    maximumFractionDigits: 2,
    minimumFractionDigits: 0,
  })}`;
}

export default function RecommendationsPage() {
  const {
    recommendations,
    recommendationsMeta,
    unavailable,
    isLoading,
    refreshData,
    openUpgradeModal,
    openStockChart,
  } = useApp();
  const { t } = useLanguage();
  const [statusFilter, setStatusFilter] = useState('ALL');

  const filtered = useMemo(() => {
    if (statusFilter === 'ALL') return recommendations;
    if (statusFilter === 'LIVE') return recommendations.filter((r) => isLiveStatus(r.status));
    return recommendations.filter((r) => !isLiveStatus(r.status));
  }, [recommendations, statusFilter]);

  const counts = useMemo(
    () => ({
      ALL: recommendationsMeta?.total ?? recommendations.length,
      LIVE:
        recommendationsMeta?.liveCount ??
        recommendations.filter((r) => isLiveStatus(r.status)).length,
      CLOSED:
        recommendationsMeta?.closedCount ??
        recommendations.filter((r) => !isLiveStatus(r.status)).length,
    }),
    [recommendations, recommendationsMeta],
  );

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
          <LineChart className="h-3.5 w-3.5" />
          <span>
            Documented Research Log · {counts.LIVE} Live · {counts.CLOSED} Closed
          </span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {t.recommendations.title}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">{t.recommendations.subtitle}</p>
      </div>

      {/* Loading / Unavailable / Empty */}
      {isLoading && recommendations.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-3">
          <div className="mx-auto h-8 w-8 animate-spin rounded-full border-2 border-slate-200 border-t-navy-900" />
          <p className="text-sm font-semibold text-slate-600">Loading Research Calls…</p>
        </div>
      ) : recommendations.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-4">
          <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-slate-100 text-slate-600">
            <LineChart className="h-6 w-6" />
          </div>
          <div className="space-y-1">
            <h2 className="text-lg font-extrabold text-navy-900">
              {unavailable?.recommendations
                ? 'Research Recommendations Temporarily Unavailable'
                : 'No Research Calls Found'}
            </h2>
            <p className="mx-auto max-w-md text-xs sm:text-sm text-slate-600">
              Unable to load live research calls from the TIDI backend right now. Please try again.
            </p>
          </div>
          <button
            type="button"
            onClick={refreshData}
            className="inline-flex items-center gap-2 rounded-xl bg-navy-900 px-4 py-2.5 text-xs font-bold text-white hover:bg-navy-800"
          >
            <RefreshCw className="h-3.5 w-3.5" />
            <span>Retry</span>
          </button>
        </div>
      ) : (
        <>
          {/* Status Filter Pills */}
          <div className="flex flex-wrap items-center gap-2">
            {STATUS_FILTERS.map(({ key, label }) => {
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
                  <span>{label}</span>
                  <span
                    className={`rounded-full px-2 py-0.5 font-mono text-[11px] ${
                      active ? 'bg-white/15 text-white' : 'bg-slate-100 text-slate-600'
                    }`}
                  >
                    {counts[key]}
                  </span>
                </button>
              );
            })}
          </div>

          {/* Recommendations List */}
          <div className="space-y-4">
            {filtered.length === 0 ? (
              <div className="surface-card p-8 text-center text-sm text-slate-500">
                No research calls in this filter.
              </div>
            ) : (
              filtered.map((rec) => {
                const locked = isRecommendationLocked(rec);

                return (
                  <article key={rec.id} className="surface-card overflow-hidden">
                    <div className="p-5 sm:p-6 space-y-4">
                      <div className="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
                        <div className="space-y-2">
                          {/* Status + Horizon/Type + Start Date */}
                          <div className="flex flex-wrap items-center gap-2">
                            <span
                              className={`inline-flex items-center rounded-full border px-2.5 py-0.5 text-[11px] font-bold uppercase ${statusBadgeClass(
                                rec.status,
                              )}`}
                            >
                              {formatStatusLabel(rec.status)}
                            </span>
                            <span className="rounded-full bg-slate-100 px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide text-slate-700">
                              {formatTypeLabel(rec.type)}
                            </span>
                            <span className="inline-flex items-center gap-1 text-xs text-slate-500">
                              <Calendar className="h-3.5 w-3.5 text-slate-400" />
                              <span>Start: {formatDate(rec.startDate)}</span>
                            </span>
                            {rec.closedDate && (
                              <span className="text-xs text-slate-500">
                                · Closed: {formatDate(rec.closedDate)}
                              </span>
                            )}
                          </div>

                          {/* Locked vs Unlocked Identity */}
                          {locked ? (
                            <div
                              data-testid="recommendation-locked-row"
                              className="flex flex-wrap items-center gap-2.5 pt-1"
                            >
                              <span
                                aria-hidden="true"
                                className="inline-flex items-center rounded-lg bg-slate-200/80 px-3 py-1 font-mono text-sm font-bold text-slate-600 blur-[3px] select-none"
                              >
                                Pro Research Pick · Locked
                              </span>
                              <span className="inline-flex items-center gap-1.5 rounded-lg bg-navy-900 px-3 py-1 text-xs font-bold text-gold-400">
                                <Lock className="h-3.5 w-3.5" />
                                <span>Pro Research Pick · Locked</span>
                              </span>
                            </div>
                          ) : (
                            <div className="flex flex-wrap items-center gap-2.5 pt-1">
                              <h2 className="font-mono text-2xl font-extrabold text-navy-900">
                                {rec.stockSymbol}
                              </h2>
                              {rec.stockName && rec.stockName !== rec.stockSymbol && (
                                <span className="text-base font-semibold text-slate-600">
                                  {rec.stockName}
                                </span>
                              )}
                              <button
                                type="button"
                                onClick={() =>
                                  openStockChart({
                                    symbol: rec.stockSymbol,
                                    exchange: rec.exchange || 'NSE',
                                    lastPrice: rec.bookedPrice ?? rec.triggerPrice ?? undefined,
                                  })
                                }
                                aria-label={`View chart for ${rec.stockSymbol}`}
                                title={`View ${rec.stockSymbol} chart & fundamentals`}
                                className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-slate-50 px-2.5 py-1 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                              >
                                <CandlestickChart className="h-4 w-4 text-trust-600" />
                                <span>Chart</span>
                              </button>
                            </div>
                          )}
                        </div>

                        {/* Right Side: Lock CTA for locked rows, real price levels for unlocked rows */}
                        {locked ? (
                          <div className="flex items-center">
                            <button
                              type="button"
                              onClick={() => openUpgradeModal('YTKANNADA', `rec_unlock:${rec.id}`)}
                              className="inline-flex items-center gap-2 rounded-xl bg-trust-600 px-4 py-2.5 text-xs sm:text-sm font-bold text-white shadow-sm hover:bg-trust-700"
                            >
                              <Crown className="h-4 w-4 text-gold-400" />
                              <span>Subscribe to Unlock</span>
                            </button>
                          </div>
                        ) : (
                          <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 rounded-2xl border border-slate-200 bg-slate-50 p-3.5 text-xs">
                            <div>
                              <p className="text-[10px] font-bold uppercase text-slate-400">
                                Trigger Price
                              </p>
                              <p className="mt-0.5 font-mono font-bold text-navy-900 tabular-nums">
                                {formatInr(rec.triggerPrice)}
                              </p>
                            </div>
                            <div>
                              <p className="text-[10px] font-bold uppercase text-slate-400">
                                Target Price
                              </p>
                              <p className="mt-0.5 font-mono font-bold text-trust-700 tabular-nums">
                                {formatInr(rec.targetPrice)}
                              </p>
                            </div>
                            <div>
                              <p className="text-[10px] font-bold uppercase text-slate-400">
                                Stop Loss
                              </p>
                              <p className="mt-0.5 font-mono font-bold text-red-700 tabular-nums">
                                {formatInr(rec.stopLoss)}
                              </p>
                            </div>
                            <div>
                              <p className="text-[10px] font-bold uppercase text-slate-400">
                                Booked Price
                              </p>
                              <p className="mt-0.5 font-mono font-bold text-slate-700 tabular-nums">
                                {formatInr(rec.bookedPrice)}
                              </p>
                            </div>
                          </div>
                        )}
                      </div>

                      {!locked && (
                        <div className="flex items-center justify-between border-t border-slate-100 pt-3">
                          <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-slate-500">
                            <ShieldCheck className="h-4 w-4 text-trust-600" />
                            <span>SEBI RA Documented Call · No Assured Returns</span>
                          </span>
                        </div>
                      )}
                    </div>
                  </article>
                );
              })
            )}
          </div>
        </>
      )}
    </div>
  );
}
