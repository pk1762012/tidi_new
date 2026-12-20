import React, { useEffect, useMemo, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  AlertTriangle,
  Bookmark,
  BookmarkCheck,
  Building2,
  CandlestickChart,
  ChevronDown,
  ChevronUp,
  Clock,
  Crown,
  Landmark,
  Layers,
  Lock,
  RefreshCw,
  RotateCcw,
  SearchCode,
  ShieldAlert,
  SlidersHorizontal,
  Sparkles,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { PHASE2_SCANS_ROADMAP } from '../data/previewData';

export const DEFAULT_MAX_PE = 100;
export const DEFAULT_MIN_MCAP_CR = 0;

/**
 * Pure filter for live fundamental scan stocks.
 * Defaults (sectorFilter='ALL', maxPe=100, minMarketCap=0) preserve all qualifying stocks.
 */
export function filterScanStocks(
  stocks = [],
  { sectorFilter = 'ALL', maxPe = DEFAULT_MAX_PE, minMarketCap = DEFAULT_MIN_MCAP_CR } = {},
) {
  return (Array.isArray(stocks) ? stocks : []).filter((stock) => {
    if (sectorFilter !== 'ALL' && stock.sectorGroup !== sectorFilter) {
      return false;
    }
    const m = stock.metrics || {};
    if (maxPe < DEFAULT_MAX_PE) {
      if (m.peRatio === null || m.peRatio === undefined || m.peRatio > maxPe) {
        return false;
      }
    }
    if (minMarketCap > 0) {
      if (m.marketCapCr === null || m.marketCapCr === undefined || m.marketCapCr < minMarketCap) {
        return false;
      }
    }
    return true;
  });
}

function fmtNum(val, digits = 1, suffix = '') {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `${Number(val).toFixed(digits)}${suffix}`;
}

function fmtInrNum(val, digits = 2) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `₹${Number(val).toLocaleString('en-IN', {
    maximumFractionDigits: digits,
    minimumFractionDigits: digits,
  })}`;
}

function fmtMcapCr(val) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `₹${Math.round(Number(val)).toLocaleString('en-IN')} Cr`;
}

export default function ScansPage() {
  const {
    scansData,
    unavailable,
    isLoading,
    refreshData,
    isPro,
    watchlist,
    toggleWatchlist,
    openUpgradeModal,
    openStockChart,
  } = useApp();
  const { lang, L, t } = useLanguage();
  const [searchParams, setSearchParams] = useSearchParams();

  const scans = scansData?.scans || [];
  const paramScan = searchParams.get('scan');

  const [activeScanKey, setActiveScanKey] = useState(paramScan || '');
  const [sectorFilter, setSectorFilter] = useState('ALL'); // 'ALL' | 'NON_FINANCIAL' | 'BANK_NBFC_INSURER'
  const [maxPe, setMaxPe] = useState(DEFAULT_MAX_PE);
  const [minMarketCap, setMinMarketCap] = useState(DEFAULT_MIN_MCAP_CR);
  const [expandedStock, setExpandedStock] = useState(null);

  useEffect(() => {
    if (paramScan) {
      setActiveScanKey(paramScan);
    } else if (!activeScanKey && scans.length > 0) {
      setActiveScanKey(scans[0].slug || scans[0].id);
    }
  }, [paramScan, scans, activeScanKey]);

  const activeScan = useMemo(
    () =>
      scans.find((s) => s.slug === activeScanKey || s.id === activeScanKey) || scans[0] || null,
    [scans, activeScanKey],
  );

  // Reset filters when switching scans so all qualifying stocks are visible immediately
  useEffect(() => {
    setMaxPe(DEFAULT_MAX_PE);
    setMinMarketCap(DEFAULT_MIN_MCAP_CR);
    setExpandedStock(null);
  }, [activeScan?.id]);

  const handleSelectScan = (scan) => {
    const key = scan.slug || scan.id;
    setActiveScanKey(key);
    setSearchParams({ scan: key });
  };

  const resetFilters = () => {
    setSectorFilter('ALL');
    setMaxPe(DEFAULT_MAX_PE);
    setMinMarketCap(DEFAULT_MIN_MCAP_CR);
  };

  const isLockedScan = Boolean(activeScan && (activeScan.locked || (!activeScan.isFree && !isPro)));
  const isWarningScan = activeScan?.category === 'risk';

  const filteredStocks = useMemo(() => {
    if (!activeScan || isLockedScan) return [];
    return filterScanStocks(activeScan.stocks, { sectorFilter, maxPe, minMarketCap });
  }, [activeScan, isLockedScan, sectorFilter, maxPe, minMarketCap]);

  const scanDisplayName = (scan) =>
    lang === 'kn' && scan.nameKn ? scan.nameKn : scan.name;
  const scanDisplayDesc = (scan) =>
    lang === 'kn' && scan.descriptionKn ? scan.descriptionKn : scan.description;

  const hasTightenedFilters =
    sectorFilter !== 'ALL' || maxPe < DEFAULT_MAX_PE || minMarketCap > DEFAULT_MIN_MCAP_CR;

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Page Header */}
      <div className="flex flex-col gap-4 lg:flex-row lg:items-end lg:justify-between">
        <div className="max-w-3xl">
          <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
            <span>
              {scans.length || 6} Core Fundamental Frameworks
              {scansData?.totalUniverseEvaluated
                ? ` · ${scansData.totalUniverseEvaluated.toLocaleString('en-IN')} Stocks Evaluated`
                : ''}
              {scansData?.dataDate ? ` · ${scansData.dataDate}` : ''}
            </span>
          </span>
          <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
            {t.scans.title}
          </h1>
          <p className="mt-2 text-sm sm:text-base text-slate-600">{t.scans.subtitle}</p>
        </div>

        {/* 3-Pill Sector Filter: All | Non-Financial | Banks / NBFCs / Insurers */}
        <div
          role="group"
          aria-label="Sector filter"
          className="inline-flex flex-wrap rounded-2xl border border-slate-200 bg-white p-1 shadow-sm self-start"
        >
          <button
            type="button"
            onClick={() => setSectorFilter('ALL')}
            className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs sm:text-sm font-bold transition ${
              sectorFilter === 'ALL'
                ? 'bg-navy-900 text-white shadow-sm'
                : 'text-slate-600 hover:text-navy-900'
            }`}
          >
            <Layers className="h-3.5 w-3.5" />
            <span>All</span>
          </button>
          <button
            type="button"
            onClick={() => setSectorFilter('NON_FINANCIAL')}
            className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs sm:text-sm font-bold transition ${
              sectorFilter === 'NON_FINANCIAL'
                ? 'bg-navy-900 text-white shadow-sm'
                : 'text-slate-600 hover:text-navy-900'
            }`}
          >
            <Building2 className="h-3.5 w-3.5" />
            <span>Non-Financial</span>
          </button>
          <button
            type="button"
            onClick={() => setSectorFilter('BANK_NBFC_INSURER')}
            className={`inline-flex items-center gap-1.5 rounded-xl px-3.5 py-2 text-xs sm:text-sm font-bold transition ${
              sectorFilter === 'BANK_NBFC_INSURER'
                ? 'bg-navy-900 text-white shadow-sm'
                : 'text-slate-600 hover:text-navy-900'
            }`}
          >
            <Landmark className="h-3.5 w-3.5 text-gold-400" />
            <span>Banks / NBFCs / Insurers</span>
          </button>
        </div>
      </div>

      {/* Explicit Mandatory SEBI Screening Notice */}
      <div className="rounded-2xl border border-amber-300/80 bg-amber-50 p-4 text-amber-950 flex items-start gap-3">
        <AlertTriangle className="h-5 w-5 shrink-0 text-amber-700 mt-0.5" />
        <div className="text-xs sm:text-sm">
          <p className="font-extrabold">{t.scans.sebiNoticeTitle}</p>
          <p className="mt-0.5 text-amber-900/90 leading-relaxed">
            {scansData?.noAutoBuyDisclaimer || t.scans.sebiNoticeBody}
          </p>
        </div>
      </div>

      {/* Loading / Unavailable / Empty */}
      {isLoading && scans.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-3">
          <div className="mx-auto h-8 w-8 animate-spin rounded-full border-2 border-slate-200 border-t-navy-900" />
          <p className="text-sm font-semibold text-slate-600">
            Evaluating live Fundamental Scans…
          </p>
        </div>
      ) : scans.length === 0 ? (
        <div className="surface-card p-10 text-center space-y-4">
          <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-slate-100 text-slate-600">
            <SearchCode className="h-6 w-6" />
          </div>
          <div className="space-y-1">
            <h2 className="text-lg font-extrabold text-navy-900">
              {unavailable?.scans
                ? 'Fundamental Scans Temporarily Unavailable'
                : 'No Fundamental Scans Available'}
            </h2>
            <p className="mx-auto max-w-md text-xs sm:text-sm text-slate-600">
              Could not reach the live Fundamental Scans engine right now. Please retry in a moment.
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
          {/* 6 Core Scan Selector Cards */}
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {scans.map((scan) => {
              const selected = scan.id === activeScan?.id;
              const locked = Boolean(scan.locked || (!scan.isFree && !isPro));
              const warning = scan.category === 'risk';
              const matchLabel =
                scan.totalMatches > 0
                  ? `${scan.totalMatches} qualifying`
                  : `${scan.stocks.length} stocks`;

              return (
                <button
                  key={scan.id}
                  type="button"
                  onClick={() => handleSelectScan(scan)}
                  className={`rounded-2xl border p-4 text-left transition-all ${
                    selected
                      ? 'border-navy-900 bg-navy-900 text-white shadow-elevated'
                      : 'border-slate-200 bg-white text-navy-900 hover:border-slate-300'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span
                      className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                        warning
                          ? selected
                            ? 'bg-red-500/20 text-red-200'
                            : 'bg-red-50 text-red-700'
                          : scan.isFree
                            ? selected
                              ? 'bg-trust-500/25 text-emerald-200'
                              : 'bg-trust-50 text-trust-700'
                            : selected
                              ? 'bg-gold-500/25 text-amber-200'
                              : 'bg-gold-50 text-gold-700'
                      }`}
                    >
                      {warning && <ShieldAlert className="h-3 w-3" />}
                      {locked && <Lock className="h-3 w-3" />}
                      <span>{scan.isFree ? t.scans.freeBadge : t.scans.proBadge}</span>
                    </span>
                    <span
                      className={`font-mono text-xs ${
                        selected ? 'text-slate-300' : 'text-slate-500'
                      }`}
                    >
                      {matchLabel}
                    </span>
                  </div>
                  <h2 className="mt-2.5 text-base font-extrabold">{scanDisplayName(scan)}</h2>
                  <p
                    className={`mt-1 text-xs leading-relaxed ${
                      selected ? 'text-slate-300' : 'text-slate-600'
                    }`}
                  >
                    {scanDisplayDesc(scan)}
                  </p>
                </button>
              );
            })}
          </div>

          {/* Active Scan Detail Panel + Threshold Sliders */}
          {activeScan && (
            <section className="surface-card overflow-hidden">
              <div className="border-b border-slate-200 bg-slate-50/80 p-5 sm:p-6 space-y-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div className="space-y-2 max-w-3xl">
                    <div className="flex flex-wrap items-center gap-2">
                      <h3 className="text-xl font-extrabold text-navy-900">
                        {scanDisplayName(activeScan)}
                      </h3>
                      <span className="rounded-full bg-navy-900/5 px-2.5 py-0.5 font-mono text-xs font-bold text-navy-900">
                        {activeScan.totalMatches} qualifying stocks
                        {!isLockedScan && activeScan.stocks.length < activeScan.totalMatches
                          ? ` · showing top ${activeScan.stocks.length}`
                          : ''}
                      </span>
                    </div>
                    <p className="text-xs sm:text-sm text-slate-600">
                      {scanDisplayDesc(activeScan)}
                    </p>
                  </div>

                  {scansData?.dataDate && (
                    <div className="text-xs text-slate-500 flex items-center gap-1.5">
                      <Clock className="h-3.5 w-3.5" />
                      <span>
                        {t.scans.dataAsOf}:{' '}
                        <strong className="text-slate-700">{scansData.dataDate}</strong>
                      </span>
                    </div>
                  )}
                </div>

                {/* Criteria Summary Pills (Non-Financial & Bank/NBFC/Insurer) */}
                <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
                  {(sectorFilter === 'ALL' || sectorFilter === 'NON_FINANCIAL') &&
                    activeScan.criteriaSummary?.nonFinancial?.length > 0 && (
                      <div className="rounded-xl border border-trust-500/20 bg-trust-50/60 p-3.5 space-y-1.5">
                        <p className="text-[11px] font-extrabold uppercase tracking-wider text-trust-700 flex items-center gap-1.5">
                          <Building2 className="h-3.5 w-3.5" />
                          <span>Non-Financial Criteria</span>
                        </p>
                        <ul className="space-y-1 text-xs text-slate-700">
                          {activeScan.criteriaSummary.nonFinancial.map((rule, i) => (
                            <li key={i} className="flex items-start gap-1.5">
                              <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-trust-600" />
                              <span>{rule}</span>
                            </li>
                          ))}
                        </ul>
                      </div>
                    )}

                  {(sectorFilter === 'ALL' || sectorFilter === 'BANK_NBFC_INSURER') &&
                    activeScan.criteriaSummary?.bankNbfcInsurer?.length > 0 && (
                      <div className="rounded-xl border border-amber-300/60 bg-amber-50/70 p-3.5 space-y-1.5">
                        <p className="text-[11px] font-extrabold uppercase tracking-wider text-amber-800 flex items-center gap-1.5">
                          <Landmark className="h-3.5 w-3.5" />
                          <span>Banks / NBFCs / Insurers Criteria</span>
                        </p>
                        <ul className="space-y-1 text-xs text-slate-700">
                          {activeScan.criteriaSummary.bankNbfcInsurer.map((rule, i) => (
                            <li key={i} className="flex items-start gap-1.5">
                              <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-amber-600" />
                              <span>{rule}</span>
                            </li>
                          ))}
                        </ul>
                      </div>
                    )}
                </div>

                {/* Threshold Sliders matching REAL live metrics (only for unlocked scans) */}
                {!isLockedScan && (
                  <div className="rounded-xl border border-slate-200 bg-white p-4 space-y-3">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="inline-flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-navy-900">
                        <SlidersHorizontal className="h-3.5 w-3.5 text-trust-600" />
                        <span>Refine Results ({filteredStocks.length} shown)</span>
                      </span>
                      {hasTightenedFilters && (
                        <button
                          type="button"
                          onClick={resetFilters}
                          className="inline-flex items-center gap-1 rounded-lg border border-slate-200 px-2.5 py-1 text-[11px] font-bold text-slate-600 hover:bg-slate-50 hover:text-navy-900"
                        >
                          <RotateCcw className="h-3 w-3" />
                          <span>Reset Filters</span>
                        </button>
                      )}
                    </div>

                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                      <div>
                        <div className="flex items-center justify-between text-xs font-bold text-slate-700 mb-1.5">
                          <label htmlFor="scan-max-pe">Max Trailing P/E</label>
                          <span className="font-mono text-navy-900">
                            {maxPe >= DEFAULT_MAX_PE ? 'Any (Off)' : `≤ ${maxPe}x`}
                          </span>
                        </div>
                        <input
                          id="scan-max-pe"
                          type="range"
                          min={10}
                          max={DEFAULT_MAX_PE}
                          step={1}
                          value={maxPe}
                          onChange={(e) => setMaxPe(Number(e.target.value))}
                          className="w-full accent-emerald-600 cursor-pointer"
                        />
                      </div>

                      <div>
                        <div className="flex items-center justify-between text-xs font-bold text-slate-700 mb-1.5">
                          <label htmlFor="scan-min-mcap">Min Market Cap (₹ Cr)</label>
                          <span className="font-mono text-navy-900">
                            {minMarketCap <= 0
                              ? 'Any (₹0+)'
                              : `≥ ₹${minMarketCap.toLocaleString('en-IN')} Cr`}
                          </span>
                        </div>
                        <input
                          id="scan-min-mcap"
                          type="range"
                          min={0}
                          max={100000}
                          step={500}
                          value={minMarketCap}
                          onChange={(e) => setMinMarketCap(Number(e.target.value))}
                          className="w-full accent-emerald-600 cursor-pointer"
                        />
                      </div>
                    </div>
                  </div>
                )}
              </div>

              {/* Locked Pro Scan Paywall vs Unlocked Live Stock Rows */}
              {isLockedScan ? (
                <div className="relative p-6 sm:p-8" data-testid="scan-locked-panel">
                  {/* Blurred server-masked teaser rows underneath (never real symbols) */}
                  {activeScan.blurredPreview?.length > 0 && (
                    <div
                      aria-hidden="true"
                      className="mb-6 space-y-2.5 blur-[4px] select-none pointer-events-none opacity-65"
                    >
                      {activeScan.blurredPreview.slice(0, 5).map((item, idx) => (
                        <div
                          key={`${item.maskedSymbol || idx}-${idx}`}
                          className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-200 bg-slate-50 px-4 py-3 text-xs"
                        >
                          <div className="flex items-center gap-3">
                            <span className="font-mono font-extrabold text-navy-900">
                              #{item.rank || idx + 1} {item.maskedSymbol || 'P***O'}
                            </span>
                            <span className="rounded-full bg-slate-200 px-2 py-0.5 text-[11px] font-semibold text-slate-700">
                              {item.sector || 'NSE Listed'}
                            </span>
                          </div>
                          <span className="font-mono text-slate-500">{item.hint || 'Pro Scan Match'}</span>
                        </div>
                      ))}
                    </div>
                  )}

                  <div className="mx-auto max-w-lg rounded-2xl border border-slate-200 bg-white p-6 text-center shadow-elevated space-y-3">
                    <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-xl bg-navy-900 text-gold-400">
                      <Lock className="h-5 w-5" />
                    </div>
                    <div className="inline-flex items-center gap-1.5 rounded-full bg-gold-50 border border-gold-400/50 px-3 py-1 font-mono text-xs font-bold text-gold-700">
                      <span>
                        {activeScan.totalMatches || activeScan.teaserCount || 0} qualifying stocks
                      </span>
                    </div>
                    <h4 className="text-lg font-extrabold text-navy-900">
                      Unlock {scanDisplayName(activeScan)} with TIDI Pro
                    </h4>
                    <p className="text-xs sm:text-sm text-slate-600 leading-relaxed">
                      2 Core Scans are open free for everyone. Upgrade to TIDI Pro (from ₹250/mo)
                      to inspect all{' '}
                      <strong>{activeScan.totalMatches || activeScan.teaserCount || ''}</strong>{' '}
                      qualifying companies, full ratios, risk flags, and interactive stock charts.
                    </p>
                    <button
                      type="button"
                      onClick={() => openUpgradeModal('YTKANNADA', `scan_lock:${activeScan.slug}`)}
                      className="inline-flex items-center gap-2 rounded-xl bg-trust-600 px-5 py-2.5 text-sm font-bold text-white shadow-sm hover:bg-trust-700"
                    >
                      <Crown className="h-4 w-4 text-gold-400" />
                      <span>{t.cta.unlockPro}</span>
                    </button>
                  </div>
                </div>
              ) : (
                <div className="divide-y divide-slate-200">
                  {filteredStocks.length === 0 ? (
                    <div className="p-8 text-center space-y-3">
                      <p className="text-sm text-slate-600">
                        No qualifying stocks match the current sector or slider filters.
                      </p>
                      {hasTightenedFilters && (
                        <button
                          type="button"
                          onClick={resetFilters}
                          className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-4 py-2 text-xs font-bold text-white hover:bg-navy-800"
                        >
                          <RotateCcw className="h-3.5 w-3.5" />
                          <span>Show All {activeScan.stocks.length} Qualifying Stocks</span>
                        </button>
                      )}
                    </div>
                  ) : (
                    filteredStocks.map((stock) => {
                      const displaySym = stock.displaySymbol || stock.symbol;
                      const isExpanded = expandedStock === displaySym;
                      const saved = watchlist.includes(displaySym);
                      const isBfsi = stock.sectorGroup === 'BANK_NBFC_INSURER';
                      const m = stock.metrics || {};

                      return (
                        <div key={stock.symbol} className="p-5 sm:p-6">
                          <div className="flex flex-col gap-4 xl:flex-row xl:items-center xl:justify-between">
                            {/* Left: Symbol, Company, Sector, BFSI/Non-Financial Badge */}
                            <div className="min-w-0">
                              <div className="flex flex-wrap items-center gap-2">
                                <span className="font-mono text-lg font-extrabold text-navy-900">
                                  {displaySym}
                                </span>
                                <span className="text-sm font-semibold text-slate-700">
                                  {stock.companyName}
                                </span>
                                <span
                                  className={`rounded-full px-2.5 py-0.5 text-[10px] font-extrabold uppercase tracking-wide ${
                                    isBfsi
                                      ? 'bg-amber-100 text-amber-800 border border-amber-200'
                                      : 'bg-slate-100 text-slate-700 border border-slate-200'
                                  }`}
                                >
                                  {isBfsi ? 'BFSI' : 'Non-Financial'}
                                </span>
                                {stock.sector && (
                                  <span className="rounded-full bg-trust-50 px-2.5 py-0.5 text-[11px] font-semibold text-trust-700">
                                    {stock.sector}
                                  </span>
                                )}
                              </div>
                              <p className="mt-1 text-xs text-slate-500">
                                {stock.industry ? `${stock.industry} · ` : ''}
                                {t.scans.dataAsOf}: {stock.dataDate || scansData?.dataDate || '—'}
                              </p>
                            </div>

                            {/* Right: Real Metrics + Chart + Watchlist + Expand */}
                            <div className="flex flex-wrap items-center gap-3 sm:gap-4 text-xs">
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  P/E
                                </p>
                                <p className="font-mono font-bold text-navy-900 tabular-nums">
                                  {fmtNum(m.peRatio, 1, 'x')}
                                </p>
                              </div>
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  P/B
                                </p>
                                <p className="font-mono font-bold text-navy-900 tabular-nums">
                                  {fmtNum(m.pbRatio, 2, 'x')}
                                </p>
                              </div>
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  EPS
                                </p>
                                <p className="font-mono font-bold text-trust-700 tabular-nums">
                                  {fmtInrNum(m.eps, 2)}
                                </p>
                              </div>
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  M-Cap
                                </p>
                                <p className="font-mono font-semibold text-slate-700 tabular-nums">
                                  {fmtMcapCr(m.marketCapCr)}
                                </p>
                              </div>
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  Beta
                                </p>
                                <p className="font-mono font-semibold text-slate-700 tabular-nums">
                                  {fmtNum(m.beta, 2)}
                                </p>
                              </div>
                              <div>
                                <p className="text-[10px] uppercase text-slate-400 font-semibold">
                                  Div Yield
                                </p>
                                <p className="font-mono font-semibold text-slate-700 tabular-nums">
                                  {fmtNum(m.dividendYieldPct, 2, '%')}
                                </p>
                              </div>

                              <div className="flex items-center gap-2">
                                <button
                                  type="button"
                                  onClick={() =>
                                    openStockChart({
                                      symbol: displaySym,
                                      exchange: 'NSE',
                                    })
                                  }
                                  aria-label={`View chart for ${displaySym}`}
                                  title={`View ${displaySym} chart & fundamentals`}
                                  className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-white px-3 py-1.5 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                >
                                  <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                  <span>Chart</span>
                                </button>

                                <button
                                  type="button"
                                  onClick={() => toggleWatchlist(displaySym)}
                                  className={`inline-flex items-center gap-1.5 rounded-xl border px-3 py-1.5 text-xs font-bold transition ${
                                    saved
                                      ? 'border-trust-600 bg-trust-50 text-trust-700'
                                      : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                                  }`}
                                >
                                  {saved ? (
                                    <BookmarkCheck className="h-3.5 w-3.5" />
                                  ) : (
                                    <Bookmark className="h-3.5 w-3.5" />
                                  )}
                                  <span>
                                    {saved ? t.scans.watchlistAdded : t.scans.watchlistAdd}
                                  </span>
                                </button>

                                <button
                                  type="button"
                                  onClick={() =>
                                    setExpandedStock((prev) =>
                                      prev === displaySym ? null : displaySym,
                                    )
                                  }
                                  className="inline-flex items-center gap-1 rounded-xl bg-slate-100 px-3 py-1.5 text-xs font-bold text-navy-900 hover:bg-slate-200"
                                >
                                  <span>{t.scans.whyQualified}</span>
                                  {isExpanded ? (
                                    <ChevronUp className="h-3.5 w-3.5" />
                                  ) : (
                                    <ChevronDown className="h-3.5 w-3.5" />
                                  )}
                                </button>
                              </div>
                            </div>
                          </div>

                          {/* Expandable Deep Dive: Why it qualified + Key Risks + 52W Range + Data Date */}
                          {isExpanded && (
                            <div className="mt-5 grid grid-cols-1 gap-4 rounded-2xl border border-slate-200 bg-slate-50 p-4 lg:grid-cols-12">
                              <div className="lg:col-span-6 space-y-2">
                                <p className="text-xs font-extrabold uppercase tracking-wider text-trust-700">
                                  {t.scans.whyQualified}
                                </p>
                                {stock.whyQualified?.length > 0 ? (
                                  <ul className="space-y-1.5 text-xs sm:text-sm leading-relaxed text-slate-700">
                                    {stock.whyQualified.map((reason, idx) => (
                                      <li key={idx} className="flex items-start gap-2">
                                        <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-trust-600" />
                                        <span>{reason}</span>
                                      </li>
                                    ))}
                                  </ul>
                                ) : (
                                  <p className="text-xs text-slate-500">
                                    Passed quantitative screening rules for this framework.
                                  </p>
                                )}
                              </div>

                              <div className="lg:col-span-6 space-y-3">
                                <div className="rounded-xl border border-red-200/80 bg-red-50/70 p-3 space-y-1.5">
                                  <p className="text-xs font-extrabold uppercase tracking-wider text-red-700">
                                    {t.scans.keyRisks}
                                  </p>
                                  {stock.risks?.length > 0 ? (
                                    <ul className="space-y-1 text-xs leading-relaxed text-red-900">
                                      {stock.risks.map((risk, idx) => (
                                        <li key={idx} className="flex items-start gap-2">
                                          <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-red-500" />
                                          <span>{risk}</span>
                                        </li>
                                      ))}
                                    </ul>
                                  ) : (
                                    <p className="text-xs text-red-900">
                                      Verify latest quarterly filings and governance disclosures
                                      before investing.
                                    </p>
                                  )}
                                </div>

                                <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-200 bg-white px-3 py-2 text-xs text-slate-600">
                                  <span>
                                    52W Range:{' '}
                                    <strong className="font-mono text-navy-900">
                                      {fmtInrNum(m.yearLow, 0)} – {fmtInrNum(m.yearHigh, 0)}
                                    </strong>
                                  </span>
                                  <span className="font-mono text-[11px] text-slate-500">
                                    Data Date: {stock.dataDate || scansData?.dataDate || '—'}
                                  </span>
                                </div>
                              </div>
                            </div>
                          )}
                        </div>
                      );
                    })
                  )}
                </div>
              )}
            </section>
          )}
        </>
      )}

      {/* Upcoming 4 Phase 2 Scans Preview */}
      <section className="space-y-4">
        <div className="flex items-center gap-2">
          <Sparkles className="h-5 w-5 text-gold-600" />
          <h2 className="text-xl font-extrabold text-navy-900">{t.scans.phase2Title}</h2>
        </div>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {PHASE2_SCANS_ROADMAP.map((p2) => (
            <div
              key={p2.id}
              className="rounded-2xl border border-dashed border-slate-300 bg-white/70 p-4 space-y-2"
            >
              <span className="inline-block rounded-full bg-slate-100 px-2.5 py-0.5 font-mono text-[10px] font-bold text-slate-600">
                {p2.eta}
              </span>
              <h3 className="text-sm font-extrabold text-navy-900">{L(p2.name)}</h3>
              <p className="text-xs leading-relaxed text-slate-600">{L(p2.desc)}</p>
            </div>
          ))}
        </div>
      </section>
    </div>
  );
}
