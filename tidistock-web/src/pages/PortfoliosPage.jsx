import React, { useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  AlertCircle,
  Calendar,
  CandlestickChart,
  Crown,
  Lock,
  PieChart,
  ShieldCheck,
  Target,
  TrendingDown,
  Users,
  Wallet,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { chartableStocks, parseInrPrice } from '../lib/stockChartMath';

function getUnlockedPortfolioStocks(portfolio, isPro) {
  return chartableStocks(
    (portfolio?.holdings || [])
      .filter(
        (h) =>
          h.action !== 'BUFFER' &&
          h.symbol !== 'CASH_LIQUID' &&
          (!portfolio.isPro || !h.lockedForFree || isPro),
      )
      .map((h) => ({
        symbol: h.symbol,
        exchange: h.exchange || 'NSE',
        lastPrice: parseInrPrice(h.price || h.cmp),
      })),
  );
}

export default function PortfoliosPage() {
  const { modelPortfolios, isPro, openUpgradeModal, openStockChart } = useApp();
  const { L, t } = useLanguage();
  const [searchParams, setSearchParams] = useSearchParams();

  const initialSlug = searchParams.get('selected') || modelPortfolios[0]?.slug;
  const [selectedSlug, setSelectedSlug] = useState(initialSlug);

  const activePortfolio =
    modelPortfolios.find((mp) => mp.slug === selectedSlug) || modelPortfolios[0];

  if (!activePortfolio) return null;

  const handleSelect = (slug) => {
    setSelectedSlug(slug);
    setSearchParams({ selected: slug });
  };

  const openPortfolioCharts = (mp) => {
    const stocks = getUnlockedPortfolioStocks(mp, isPro);
    if (stocks.length > 0) {
      openStockChart({ stocks, title: L(mp.name) });
    } else {
      openUpgradeModal('YTKANNADA', `portfolio_chart:${mp.slug}`);
    }
  };

  const activePortfolioStocks = getUnlockedPortfolioStocks(activePortfolio, isPro);

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
          <PieChart className="h-3.5 w-3.5" />
          <span>{modelPortfolios.length} Structured Multi-Year Baskets</span>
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

      {/* Portfolio Selector Strip */}
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {modelPortfolios.map((mp) => {
          const active = mp.slug === activePortfolio.slug;
          const mpStocks = getUnlockedPortfolioStocks(mp, isPro);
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
                <span className={active ? 'text-emerald-400 font-bold' : 'text-trust-700 font-bold'}>
                  {L(mp.category)}
                </span>
                <div className="flex items-center gap-1.5">
                  {mp.isPro ? (
                    <span className="rounded bg-gold-500/20 px-1.5 py-0.5 font-bold text-gold-400">
                      PRO
                    </span>
                  ) : (
                    <span className="rounded bg-emerald-500/20 px-1.5 py-0.5 font-bold text-emerald-600">
                      OPEN
                    </span>
                  )}
                  <button
                    type="button"
                    onClick={() => openPortfolioCharts(mp)}
                    aria-label={
                      mpStocks.length > 0
                        ? `View stock charts for ${L(mp.name)}`
                        : `Unlock Pro to view charts for ${L(mp.name)}`
                    }
                    title={
                      mpStocks.length > 0
                        ? `View constituent charts (${mpStocks.length})`
                        : 'Unlock Pro to view portfolio charts'
                    }
                    className={`inline-flex items-center justify-center rounded-lg p-1 transition ${
                      active
                        ? 'bg-white/10 text-emerald-300 hover:bg-white/20'
                        : 'border border-slate-200 bg-slate-50 text-trust-600 hover:border-trust-500 hover:bg-trust-50'
                    }`}
                  >
                    <CandlestickChart className="h-3.5 w-3.5" />
                  </button>
                </div>
              </div>
              <button
                type="button"
                onClick={() => handleSelect(mp.slug)}
                className="mt-2 block w-full text-left"
              >
                <h2 className="text-base font-extrabold">{L(mp.name)}</h2>
                <p className={`mt-1 text-xs ${active ? 'text-slate-300' : 'text-slate-500'}`}>
                  {mp.stockCount} stocks · {mp.cashWeightPct}% cash · {L(mp.horizon)}
                </p>
              </button>
            </div>
          );
        })}
      </div>

      {/* Active Portfolio Full Specification */}
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
        {/* Left: Mandate, Holdings & Cash Allocation (7 cols) */}
        <div className="lg:col-span-7 space-y-6">
          <div className="surface-card p-6 space-y-5">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <span className="text-xs font-bold uppercase tracking-wider text-trust-700">
                  {L(activePortfolio.category)} · Risk: {L(activePortfolio.riskLevel)}
                </span>
                <h2 className="mt-1 text-2xl font-extrabold text-navy-900">
                  {L(activePortfolio.name)}
                </h2>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  onClick={() => openPortfolioCharts(activePortfolio)}
                  aria-label={`View constituent charts for ${L(activePortfolio.name)}`}
                  title={
                    activePortfolioStocks.length > 0
                      ? `Open multi-stock chart (${activePortfolioStocks.length} stocks)`
                      : 'Unlock Pro to view portfolio charts'
                  }
                  className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                >
                  <CandlestickChart className="h-4 w-4 text-trust-600" />
                  <span>View Charts</span>
                </button>
                <span className="rounded-xl bg-slate-100 px-3 py-1.5 text-xs font-bold text-slate-700">
                  Rebalance: {L(activePortfolio.rebalanceFrequency)}
                </span>
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs sm:text-sm">
              <div className="rounded-xl border border-slate-200 bg-slate-50 p-3.5">
                <p className="flex items-center gap-1.5 text-xs font-bold text-slate-500">
                  <Target className="h-3.5 w-3.5 text-trust-600" />
                  <span>{t.portfolios.objective}</span>
                </p>
                <p className="mt-1.5 text-slate-800 leading-relaxed">{L(activePortfolio.objective)}</p>
              </div>

              <div className="rounded-xl border border-slate-200 bg-slate-50 p-3.5">
                <p className="flex items-center gap-1.5 text-xs font-bold text-slate-500">
                  <Users className="h-3.5 w-3.5 text-trust-600" />
                  <span>{t.portfolios.audience}</span>
                </p>
                <p className="mt-1.5 text-slate-800 leading-relaxed">{L(activePortfolio.audience)}</p>
              </div>
            </div>

            <div className="grid grid-cols-3 gap-3 text-center">
              <div className="rounded-xl border border-slate-200 p-3">
                <p className="text-[11px] font-semibold text-slate-500">{t.portfolios.horizon}</p>
                <p className="mt-1 font-bold text-navy-900">{L(activePortfolio.horizon)}</p>
              </div>
              <div className="rounded-xl border border-slate-200 p-3">
                <p className="text-[11px] font-semibold text-slate-500">{t.portfolios.capital}</p>
                <p className="mt-1 font-mono font-bold text-navy-900">{activePortfolio.indicativeCapital}</p>
              </div>
              <div className="rounded-xl border border-slate-200 p-3">
                <p className="text-[11px] font-semibold text-slate-500">Cash Buffer</p>
                <p className="mt-1 font-mono font-bold text-trust-700">{activePortfolio.cashWeightPct}%</p>
              </div>
            </div>

            {/* Constituents & Cash Weights Table */}
            <div>
              <div className="flex items-center justify-between mb-3">
                <h3 className="text-sm font-extrabold uppercase tracking-wider text-navy-900 flex items-center gap-2">
                  <Wallet className="h-4 w-4 text-trust-600" />
                  <span>{t.portfolios.holdingsTable}</span>
                </h3>
                {activePortfolio.isPro && !isPro && (
                  <button
                    type="button"
                    onClick={() => openUpgradeModal('YTKANNADA', `portfolio:${activePortfolio.slug}`)}
                    className="inline-flex items-center gap-1.5 rounded-lg bg-trust-600 px-3 py-1.5 text-xs font-bold text-white hover:bg-trust-700"
                  >
                    <Crown className="h-3.5 w-3.5 text-gold-400" />
                    <span>Unlock Full Constituents</span>
                  </button>
                )}
              </div>

              <div className="overflow-x-auto rounded-xl border border-slate-200">
                <table className="w-full text-left text-xs sm:text-sm">
                  <thead className="bg-slate-50 text-[11px] uppercase tracking-wider text-slate-500 border-b border-slate-200">
                    <tr>
                      <th className="px-4 py-3 font-bold">Stock / Instrument</th>
                      <th className="px-4 py-3 font-bold">Sector</th>
                      <th className="px-4 py-3 font-bold text-right">Target Weight</th>
                      <th className="px-4 py-3 font-bold text-right">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {activePortfolio.holdings.map((h) => {
                      const lockedRow = activePortfolio.isPro && h.lockedForFree && !isPro;
                      const isCashRow = h.action === 'BUFFER' || h.symbol === 'CASH_LIQUID';
                      return (
                        <tr key={h.symbol} className="hover:bg-slate-50/60">
                          <td className="px-4 py-3">
                            {lockedRow ? (
                              <div className="flex items-center gap-2">
                                <span aria-hidden="true" className="blur-teaser font-mono font-bold">
                                  {h.symbol}
                                </span>
                                <span className="inline-flex items-center gap-1 rounded bg-navy-900 px-1.5 py-0.5 text-[10px] font-bold text-gold-400">
                                  <Lock className="h-2.5 w-2.5" /> PRO
                                </span>
                              </div>
                            ) : (
                              <div className="flex items-center justify-between gap-2">
                                <div>
                                  <p className="font-mono font-bold text-navy-900">{h.symbol}</p>
                                  <p className="text-xs text-slate-500">{h.name}</p>
                                </div>
                                {!isCashRow ? (
                                  <button
                                    type="button"
                                    onClick={() =>
                                      openStockChart({
                                        symbol: h.symbol,
                                        exchange: h.exchange || 'NSE',
                                        lastPrice: parseInrPrice(h.price || h.cmp),
                                      })
                                    }
                                    aria-label={`View chart for ${h.symbol}`}
                                    title={`View ${h.symbol} chart & fundamentals`}
                                    className="inline-flex shrink-0 items-center justify-center rounded-lg border border-slate-200 bg-white p-1.5 text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                  >
                                    <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                  </button>
                                ) : null}
                              </div>
                            )}
                          </td>
                          <td className="px-4 py-3 text-slate-600">{h.sector}</td>
                          <td className="px-4 py-3 text-right font-mono font-bold text-navy-900 tabular-nums">
                            {h.weightPct.toFixed(1)}%
                          </td>
                          <td className="px-4 py-3 text-right">
                            <span
                              className={`inline-block rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${
                                h.action === 'ADDED'
                                  ? 'bg-emerald-100 text-emerald-800'
                                  : h.action === 'TRIMMED'
                                    ? 'bg-amber-100 text-amber-800'
                                    : h.action === 'BUFFER'
                                      ? 'bg-blue-100 text-blue-800'
                                      : 'bg-slate-100 text-slate-700'
                              }`}
                            >
                              {h.action}
                            </span>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        </div>

        {/* Right: Benchmark & Drawdown Context + Dated Rebalance Log (5 cols) */}
        <div className="lg:col-span-5 space-y-6">
          {/* Benchmark & Drawdown Context */}
          <div className="rounded-2xl border border-navy-700 bg-navy-900 p-6 text-white shadow-card space-y-4">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-extrabold uppercase tracking-wider text-emerald-400">
                {t.portfolios.benchmarkContext}
              </h3>
              <span className="font-mono text-[11px] text-slate-400">
                As of {activePortfolio.benchmark.asOfDate}
              </span>
            </div>

            <p className="text-xs text-slate-300">
              Benchmark: <strong className="text-white">{activePortfolio.benchmark.name}</strong>
            </p>

            <div className="grid grid-cols-2 gap-3">
              <div className="rounded-xl bg-white/5 border border-white/10 p-3.5">
                <p className="text-[11px] text-slate-400">1Y Model (Illustrative)</p>
                <p className="mt-1 font-mono text-xl font-extrabold text-emerald-400 tabular-nums">
                  {activePortfolio.benchmark.model1YCagr}
                </p>
                <p className="mt-0.5 text-[11px] text-slate-400">
                  vs Bench {activePortfolio.benchmark.benchmark1YCagr}
                </p>
              </div>
              <div className="rounded-xl bg-white/5 border border-white/10 p-3.5">
                <p className="text-[11px] text-slate-400">3Y CAGR (Model)</p>
                <p className="mt-1 font-mono text-xl font-extrabold text-white tabular-nums">
                  {activePortfolio.benchmark.model3YCagr}
                </p>
                <p className="mt-0.5 text-[11px] text-slate-400">
                  vs Bench {activePortfolio.benchmark.benchmark3YCagr}
                </p>
              </div>
            </div>

            <div className="rounded-xl border border-amber-400/30 bg-amber-500/10 p-3.5 flex items-center justify-between">
              <div className="flex items-center gap-2">
                <TrendingDown className="h-4 w-4 text-amber-300" />
                <div>
                  <p className="text-xs font-bold text-amber-100">Historical Max Drawdown</p>
                  <p className="text-[11px] text-slate-300">Peak-to-trough stress context</p>
                </div>
              </div>
              <div className="text-right font-mono">
                <p className="text-sm font-extrabold text-amber-300">
                  {activePortfolio.benchmark.maxDrawdownModel}
                </p>
                <p className="text-[10px] text-slate-400">
                  Bench {activePortfolio.benchmark.maxDrawdownBenchmark}
                </p>
              </div>
            </div>

            <p className="text-[11px] leading-relaxed text-slate-400 flex items-start gap-1.5">
              <ShieldCheck className="h-3.5 w-3.5 shrink-0 text-slate-400 mt-0.5" />
              <span>
                Theoretical model figures exclude brokerage, taxes &amp; slippage. Past performance
                does not assure future returns.
              </span>
            </p>
          </div>

          {/* Dated Rebalance Change Log & Rationale */}
          <div className="surface-card p-6 space-y-4">
            <h3 className="text-sm font-extrabold uppercase tracking-wider text-navy-900 flex items-center gap-2">
              <Calendar className="h-4 w-4 text-trust-600" />
              <span>{t.portfolios.rebalanceLog}</span>
            </h3>

            <div className="space-y-4">
              {activePortfolio.rebalanceLog.map((entry, idx) => (
                <div
                  key={idx}
                  className="relative border-l-2 border-trust-500 pl-4 space-y-1.5"
                >
                  <span className="inline-block rounded bg-slate-100 px-2 py-0.5 font-mono text-[11px] font-bold text-navy-900">
                    {entry.date}
                  </span>
                  <p className="text-sm font-bold text-navy-900">{L(entry.summary)}</p>
                  <p className="text-xs leading-relaxed text-slate-600">{L(entry.rationale)}</p>
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
