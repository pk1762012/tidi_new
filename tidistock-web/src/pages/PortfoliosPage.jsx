import React, { useEffect, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  AlertCircle,
  Calendar,
  CandlestickChart,
  Crown,
  IndianRupee,
  Lock,
  PieChart,
  RefreshCw,
  ShieldCheck,
  Target,
  Wallet,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { isPortfolioUnlocked } from '../lib/api';
import { chartableStocks } from '../lib/stockChartMath';

function formatPlanOption(opt, idx) {
  if (typeof opt === 'number' && Number.isFinite(opt)) {
    return {
      key: `opt-${idx}`,
      label: `Plan ${idx + 1}`,
      priceText: `₹${Math.round(opt).toLocaleString('en-IN')}`,
    };
  }
  if (typeof opt === 'string') {
    return { key: `opt-${idx}`, label: opt, priceText: null };
  }
  if (!opt || typeof opt !== 'object') return null;

  const rawPrice = opt.amount ?? opt.price ?? opt.amountInr ?? opt.value;
  const priceNum = rawPrice !== null && rawPrice !== undefined && rawPrice !== '' ? Number(rawPrice) : null;
  const priceText =
    priceNum !== null && Number.isFinite(priceNum)
      ? `₹${Math.round(priceNum).toLocaleString('en-IN')}`
      : typeof rawPrice === 'string' && rawPrice.trim()
        ? rawPrice.trim()
        : null;

  const durationLabel =
    opt.label ||
    opt.name ||
    opt.title ||
    opt.period ||
    (opt.months ? `${opt.months} Month${Number(opt.months) === 1 ? '' : 's'}` : null) ||
    (opt.duration ? `${opt.duration}` : null) ||
    `Option ${idx + 1}`;

  return {
    key: opt.id || opt._id || `opt-${idx}`,
    label: String(durationLabel),
    priceText,
  };
}

function getUnlockedConstituentStocks(portfolio) {
  if (!isPortfolioUnlocked(portfolio)) return [];
  return chartableStocks(
    portfolio.constituents.map((c) => ({
      symbol: c.symbol,
      exchange: c.exchange || 'NSE',
      lastPrice: c.price ?? undefined,
    })),
  );
}

export default function PortfoliosPage() {
  const {
    modelPortfolios,
    unavailable,
    isLoading,
    refreshData,
    openUpgradeModal,
    openStockChart,
  } = useApp();
  const { t } = useLanguage();
  const [searchParams, setSearchParams] = useSearchParams();

  const paramSelected = searchParams.get('selected');
  const [selectedSlug, setSelectedSlug] = useState(paramSelected || '');

  useEffect(() => {
    if (paramSelected) {
      setSelectedSlug(paramSelected);
    } else if (!selectedSlug && modelPortfolios.length > 0) {
      setSelectedSlug(modelPortfolios[0].slug);
    }
  }, [paramSelected, modelPortfolios, selectedSlug]);

  const activePortfolio =
    modelPortfolios.find((mp) => mp.slug === selectedSlug || mp.id === selectedSlug) ||
    modelPortfolios[0] ||
    null;

  const handleSelect = (slug) => {
    setSelectedSlug(slug);
    setSearchParams({ selected: slug });
  };

  const activeUnlocked = isPortfolioUnlocked(activePortfolio);
  const activePortfolioStocks = getUnlockedConstituentStocks(activePortfolio);
  const activePlanOptions = (activePortfolio?.onetimeOptions || [])
    .map(formatPlanOption)
    .filter(Boolean);

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
          <PieChart className="h-3.5 w-3.5" />
          <span>
            {modelPortfolios.length > 0
              ? `${modelPortfolios.length} SEBI RA Model Portfolios`
              : 'SEBI RA Model Portfolios'}
          </span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {t.portfolios.title}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">{t.portfolios.subtitle}</p>
      </div>

      {/* Mandatory Model Returns vs Actual Investor Returns Disclaimer */}
      <div className="rounded-2xl border border-slate-300 bg-slate-100/90 p-4 flex items-start gap-3">
        <AlertCircle className="h-5 w-5 shrink-0 text-navy-800 mt-0.5" />
        <div className="text-xs sm:text-sm text-slate-700">
          <p className="font-extrabold text-navy-900">{t.portfolios.disclaimerTitle}</p>
          <p className="mt-0.5 leading-relaxed">{t.portfolios.disclaimerBody}</p>
        </div>
      </div>

      {/* Loading / Unavailable / Empty State */}
      {isLoading && modelPortfolios.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-3">
          <div className="mx-auto h-8 w-8 animate-spin rounded-full border-2 border-slate-200 border-t-navy-900" />
          <p className="text-sm font-semibold text-slate-600">Loading live Model Portfolios…</p>
        </div>
      ) : modelPortfolios.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-4">
          <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-slate-100 text-slate-600">
            <PieChart className="h-6 w-6" />
          </div>
          <div className="space-y-1">
            <h2 className="text-lg font-extrabold text-navy-900">
              {unavailable?.portfolios
                ? 'Model Portfolios Temporarily Unavailable'
                : 'No Model Portfolios Available Right Now'}
            </h2>
            <p className="mx-auto max-w-md text-xs sm:text-sm text-slate-600">
              Unable to reach the live TIDI Model Portfolio service right now. Please retry in a
              moment.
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
          {/* Portfolio Selector Strip */}
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
            {modelPortfolios.map((mp) => {
              const active = mp.slug === activePortfolio?.slug;
              const unlocked = isPortfolioUnlocked(mp);
              const mpStocks = getUnlockedConstituentStocks(mp);

              return (
                <div
                  key={mp.id}
                  className={`rounded-2xl border p-4 text-left transition-all ${
                    active
                      ? 'border-navy-900 bg-navy-900 text-white shadow-elevated'
                      : 'border-slate-200 bg-white text-navy-900 hover:border-slate-300'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2 text-[11px]">
                    <span
                      className={
                        active ? 'text-emerald-400 font-bold truncate' : 'text-trust-700 font-bold truncate'
                      }
                    >
                      {mp.riskProfile}
                    </span>
                    <div className="flex items-center gap-1.5 shrink-0">
                      {unlocked ? (
                        <>
                          <span className="rounded bg-emerald-500/20 px-1.5 py-0.5 font-bold text-emerald-500">
                            SUBSCRIBED
                          </span>
                          {mpStocks.length > 0 && (
                            <button
                              type="button"
                              onClick={() =>
                                openStockChart({ stocks: mpStocks, title: mp.name })
                              }
                              aria-label={`View stock charts for ${mp.name}`}
                              title={`View constituent charts (${mpStocks.length})`}
                              className={`inline-flex items-center justify-center rounded-lg p-1 transition ${
                                active
                                  ? 'bg-white/10 text-emerald-300 hover:bg-white/20'
                                  : 'border border-slate-200 bg-slate-50 text-trust-600 hover:border-trust-500 hover:bg-trust-50'
                              }`}
                            >
                              <CandlestickChart className="h-3.5 w-3.5" />
                            </button>
                          )}
                        </>
                      ) : (
                        <span
                          className={`inline-flex items-center gap-1 rounded px-1.5 py-0.5 font-bold ${
                            active
                              ? 'bg-gold-500/20 text-gold-400'
                              : 'bg-slate-100 text-slate-700'
                          }`}
                        >
                          <Lock className="h-2.5 w-2.5" />
                          <span>LOCKED</span>
                        </span>
                      )}
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => handleSelect(mp.slug)}
                    className="mt-2 block w-full text-left"
                  >
                    <h2 className="text-base font-extrabold">{mp.name}</h2>
                    <p
                      className={`mt-1 text-xs ${
                        active ? 'text-slate-300' : 'text-slate-500'
                      }`}
                    >
                      {mp.rebalanceFrequency}
                      {mp.minInvestmentDisplay ? ` · Min ${mp.minInvestmentDisplay}` : ''}
                    </p>
                  </button>
                </div>
              );
            })}
          </div>

          {/* Active Portfolio Specification */}
          {activePortfolio && (
            <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
              {/* Left: Mandate & Constituents (8 cols) */}
              <div className="lg:col-span-8 space-y-6">
                <div className="surface-card p-6 space-y-5">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <span className="text-xs font-bold uppercase tracking-wider text-trust-700">
                        {activePortfolio.category} · Risk: {activePortfolio.riskProfile}
                      </span>
                      <h2 className="mt-1 text-2xl font-extrabold text-navy-900">
                        {activePortfolio.name}
                      </h2>
                    </div>
                    <div className="flex flex-wrap items-center gap-2">
                      {/* View Charts button ONLY for subscribed & unlocked portfolios with real constituents */}
                      {activeUnlocked && activePortfolioStocks.length > 0 && (
                        <button
                          type="button"
                          onClick={() =>
                            openStockChart({
                              stocks: activePortfolioStocks,
                              title: activePortfolio.name,
                            })
                          }
                          aria-label={`View constituent charts for ${activePortfolio.name}`}
                          title={`Open multi-stock chart (${activePortfolioStocks.length} stocks)`}
                          className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                        >
                          <CandlestickChart className="h-4 w-4 text-trust-600" />
                          <span>View Charts</span>
                        </button>
                      )}
                      <span className="rounded-xl bg-slate-100 px-3 py-1.5 text-xs font-bold text-slate-700">
                        Rebalance: {activePortfolio.rebalanceFrequency}
                      </span>
                    </div>
                  </div>

                  {activePortfolio.description && (
                    <div className="rounded-xl border border-slate-200 bg-slate-50 p-4 text-xs sm:text-sm">
                      <p className="flex items-center gap-1.5 text-xs font-bold text-slate-500">
                        <Target className="h-3.5 w-3.5 text-trust-600" />
                        <span>{t.portfolios.objective}</span>
                      </p>
                      <p className="mt-1.5 text-slate-800 leading-relaxed">
                        {activePortfolio.description}
                      </p>
                    </div>
                  )}

                  <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 text-center">
                    <div className="rounded-xl border border-slate-200 p-3">
                      <p className="text-[11px] font-semibold text-slate-500">Risk Profile</p>
                      <p className="mt-1 font-bold text-navy-900">{activePortfolio.riskProfile}</p>
                    </div>
                    <div className="rounded-xl border border-slate-200 p-3">
                      <p className="text-[11px] font-semibold text-slate-500">Rebalance Frequency</p>
                      <p className="mt-1 font-bold text-navy-900">
                        {activePortfolio.rebalanceFrequency}
                      </p>
                    </div>
                    <div className="rounded-xl border border-slate-200 p-3">
                      <p className="text-[11px] font-semibold text-slate-500">
                        {t.portfolios.capital}
                      </p>
                      <p className="mt-1 font-mono font-bold text-navy-900">
                        {activePortfolio.minInvestmentDisplay || '—'}
                      </p>
                    </div>
                  </div>

                  {/* Constituents Section: Strict Paywall Enforcement */}
                  <div>
                    <div className="flex items-center justify-between mb-3">
                      <h3 className="text-sm font-extrabold uppercase tracking-wider text-navy-900 flex items-center gap-2">
                        <Wallet className="h-4 w-4 text-trust-600" />
                        <span>{t.portfolios.holdingsTable}</span>
                      </h3>
                    </div>

                    {activeUnlocked ? (
                      <div className="overflow-x-auto rounded-xl border border-slate-200">
                        <table className="w-full text-left text-xs sm:text-sm">
                          <thead className="bg-slate-50 text-[11px] uppercase tracking-wider text-slate-500 border-b border-slate-200">
                            <tr>
                              <th className="px-4 py-3 font-bold">Stock</th>
                              <th className="px-4 py-3 font-bold">Sector</th>
                              <th className="px-4 py-3 font-bold text-right">Target Weight</th>
                              <th className="px-4 py-3 font-bold text-right">Status</th>
                            </tr>
                          </thead>
                          <tbody className="divide-y divide-slate-100">
                            {activePortfolio.constituents.map((c) => (
                              <tr key={c.symbol} className="hover:bg-slate-50/60">
                                <td className="px-4 py-3">
                                  <div className="flex items-center justify-between gap-2">
                                    <div>
                                      <p className="font-mono font-bold text-navy-900">
                                        {c.symbol}
                                      </p>
                                      {c.name && c.name !== c.symbol && (
                                        <p className="text-xs text-slate-500">{c.name}</p>
                                      )}
                                    </div>
                                    <button
                                      type="button"
                                      onClick={() =>
                                        openStockChart({
                                          symbol: c.symbol,
                                          exchange: c.exchange || 'NSE',
                                          lastPrice: c.price ?? undefined,
                                        })
                                      }
                                      aria-label={`View chart for ${c.symbol}`}
                                      title={`View ${c.symbol} chart & fundamentals`}
                                      className="inline-flex shrink-0 items-center justify-center rounded-lg border border-slate-200 bg-white p-1.5 text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                    >
                                      <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                    </button>
                                  </div>
                                </td>
                                <td className="px-4 py-3 text-slate-600">{c.sector || '—'}</td>
                                <td className="px-4 py-3 text-right font-mono font-bold text-navy-900 tabular-nums">
                                  {c.weightPct !== null ? `${c.weightPct.toFixed(1)}%` : '—'}
                                </td>
                                <td className="px-4 py-3 text-right">
                                  <span className="inline-block rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-bold uppercase text-slate-700">
                                    {c.action || 'CORE'}
                                  </span>
                                </td>
                              </tr>
                            ))}
                          </tbody>
                        </table>
                      </div>
                    ) : (
                      <div
                        data-testid="portfolio-locked-panel"
                        className="rounded-2xl border border-dashed border-slate-300 bg-slate-50/90 p-6 sm:p-8 text-center space-y-4"
                      >
                        <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-navy-900 text-gold-400 shadow-sm">
                          <Lock className="h-5 w-5" />
                        </div>
                        <div className="space-y-1.5">
                          <h4 className="text-base sm:text-lg font-extrabold text-navy-900">
                            Constituents Locked for Non-Subscribers
                          </h4>
                          <p className="mx-auto max-w-md text-xs sm:text-sm text-slate-600">
                            Subscribe to unlock portfolio stocks, target weights &amp; charts.
                          </p>
                        </div>
                        <button
                          type="button"
                          onClick={() =>
                            openUpgradeModal('YTKANNADA', `portfolio:${activePortfolio.slug}`)
                          }
                          className="inline-flex items-center gap-2 rounded-xl bg-trust-600 px-5 py-2.5 text-xs sm:text-sm font-bold text-white shadow-sm hover:bg-trust-700"
                        >
                          <Crown className="h-4 w-4 text-gold-400" />
                          <span>Subscribe / Sign In to Unlock</span>
                        </button>
                      </div>
                    )}
                  </div>
                </div>
              </div>

              {/* Right: Plan Pricing Options & Compliance Context (4 cols) */}
              <div className="lg:col-span-4 space-y-6">
                <div className="rounded-2xl border border-navy-700 bg-navy-900 p-6 text-white shadow-card space-y-4">
                  <div className="flex items-center justify-between gap-2">
                    <h3 className="text-sm font-extrabold uppercase tracking-wider text-emerald-400">
                      Subscription Plans
                    </h3>
                    <span className="inline-flex items-center gap-1 rounded-full bg-white/10 px-2.5 py-0.5 text-[10px] font-bold text-slate-200">
                      {activeUnlocked ? 'ACTIVE' : 'LOCKED'}
                    </span>
                  </div>

                  {activePlanOptions.length > 0 ? (
                    <div className="space-y-2.5">
                      {activePlanOptions.map((opt) => (
                        <div
                          key={opt.key}
                          className="flex items-center justify-between rounded-xl border border-white/10 bg-white/5 px-3.5 py-3"
                        >
                          <span className="text-xs font-semibold text-slate-200">{opt.label}</span>
                          {opt.priceText && (
                            <span className="inline-flex items-center gap-0.5 font-mono text-sm font-extrabold text-emerald-400 tabular-nums">
                              {opt.priceText}
                            </span>
                          )}
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="text-xs leading-relaxed text-slate-300">
                      Subscribe via TIDI Wealth Pro or the TidiStock mobile app to unlock live
                      rebalance alerts, exact stock weights, and multi-stock charts.
                    </p>
                  )}

                  {!activeUnlocked && (
                    <button
                      type="button"
                      onClick={() =>
                        openUpgradeModal('YTKANNADA', `portfolio_plan:${activePortfolio.slug}`)
                      }
                      className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-500 px-4 py-3 text-xs sm:text-sm font-extrabold text-navy-950 transition hover:bg-emerald-400"
                    >
                      <IndianRupee className="h-4 w-4" />
                      <span>Unlock {activePortfolio.name}</span>
                    </button>
                  )}

                  <p className="text-[11px] leading-relaxed text-slate-400 flex items-start gap-1.5">
                    <ShieldCheck className="h-3.5 w-3.5 shrink-0 text-slate-400 mt-0.5" />
                    <span>
                      SEBI Registered Research Analyst model portfolios. Past performance does not
                      assure future returns.
                    </span>
                  </p>
                </div>

                {activeUnlocked && activePortfolio.rebalanceLog?.length > 0 && (
                  <div className="surface-card p-6 space-y-4">
                    <h3 className="text-sm font-extrabold uppercase tracking-wider text-navy-900 flex items-center gap-2">
                      <Calendar className="h-4 w-4 text-trust-600" />
                      <span>{t.portfolios.rebalanceLog}</span>
                    </h3>
                    <div className="space-y-4">
                      {activePortfolio.rebalanceLog.map((entry, idx) => (
                        <div
                          key={idx}
                          className="relative border-l-2 border-trust-500 pl-4 space-y-1"
                        >
                          {entry.date && (
                            <span className="inline-block rounded bg-slate-100 px-2 py-0.5 font-mono text-[11px] font-bold text-navy-900">
                              {entry.date}
                            </span>
                          )}
                          <p className="text-sm font-bold text-navy-900">
                            {typeof entry.summary === 'string'
                              ? entry.summary
                              : entry.summary?.en || ''}
                          </p>
                        </div>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            </div>
          )}
        </>
      )}
    </div>
  );
}
