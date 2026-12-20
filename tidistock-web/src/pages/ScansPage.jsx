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
  Lock,
  ShieldAlert,
  SlidersHorizontal,
  Sparkles,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { parseInrPrice } from '../lib/stockChartMath';

export default function ScansPage() {
  const { scansData, isPro, watchlist, toggleWatchlist, openUpgradeModal, openStockChart } = useApp();
  const { L, t } = useLanguage();
  const [searchParams, setSearchParams] = useSearchParams();

  const coreScans = scansData?.coreScans || [];
  const phase2Scans = scansData?.phase2Scans || [];

  const initialScanId = searchParams.get('scan') || coreScans[0]?.id || 'consistent-compounders';
  const [activeScanId, setActiveScanId] = useState(initialScanId);
  const [sectorMode, setSectorMode] = useState('corporate'); // 'corporate' | 'bfsi'
  const [expandedStock, setExpandedStock] = useState(null);
  const [minRoce, setMinRoce] = useState(14);
  const [minGrowth, setMinGrowth] = useState(10);

  const activeScan = useMemo(
    () => coreScans.find((s) => s.id === activeScanId) || coreScans[0],
    [coreScans, activeScanId],
  );

  // Sync slider defaults when switching scan
  useEffect(() => {
    if (!activeScan) return;
    const s0 = activeScan.sliders?.[0]?.defaultVal ?? 14;
    const s1 = activeScan.sliders?.[1]?.defaultVal ?? 10;
    setMinRoce(s0);
    setMinGrowth(s1);
    setExpandedStock(null);
  }, [activeScan?.id]);

  const handleSelectScan = (scanId) => {
    setActiveScanId(scanId);
    setSearchParams({ scan: scanId });
  };

  if (!activeScan) return null;

  const isLockedScan = !activeScan.isFree && !isPro;

  const filteredStocks = (activeScan.stocks || []).filter((stock) => {
    const matchesSector = sectorMode === 'bfsi' ? Boolean(stock.isBfsi) : !stock.isBfsi;
    if (!matchesSector) return false;
    if (activeScan.isWarningScan) return true;
    return stock.roceOrRoe >= minRoce && stock.salesCagr5y >= minGrowth;
  });

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Page Header */}
      <div className="flex flex-col gap-4 lg:flex-row lg:items-end lg:justify-between">
        <div className="max-w-3xl">
          <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-trust-400 text-emerald-400">
            <span>6 Core Fundamental Frameworks · {scansData.financialDataAsOf}</span>
          </span>
          <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
            {t.scans.title}
          </h1>
          <p className="mt-2 text-sm sm:text-base text-slate-600">{t.scans.subtitle}</p>
        </div>

        {/* Corporate vs Bank/NBFC/Insurer Criteria Toggle */}
        <div
          role="group"
          aria-label="Sector financial criteria toggle"
          className="inline-flex rounded-2xl border border-slate-200 bg-white p-1 shadow-sm self-start"
        >
          <button
            type="button"
            onClick={() => setSectorMode('corporate')}
            className={`inline-flex items-center gap-2 rounded-xl px-4 py-2.5 text-xs sm:text-sm font-bold transition ${
              sectorMode === 'corporate'
                ? 'bg-navy-900 text-white shadow-sm'
                : 'text-slate-600 hover:text-navy-900'
            }`}
          >
            <Building2 className="h-4 w-4" />
            <span>{t.scans.corporateToggle}</span>
          </button>
          <button
            type="button"
            onClick={() => setSectorMode('bfsi')}
            className={`inline-flex items-center gap-2 rounded-xl px-4 py-2.5 text-xs sm:text-sm font-bold transition ${
              sectorMode === 'bfsi'
                ? 'bg-navy-900 text-white shadow-sm'
                : 'text-slate-600 hover:text-navy-900'
            }`}
          >
            <Landmark className="h-4 w-4 text-gold-400" />
            <span>{t.scans.bfsiToggle}</span>
          </button>
        </div>
      </div>

      {/* Explicit Mandatory SEBI Screening Notice */}
      <div className="rounded-2xl border border-amber-300/80 bg-amber-50 p-4 text-amber-950 flex items-start gap-3">
        <AlertTriangle className="h-5 w-5 shrink-0 text-amber-700 mt-0.5" />
        <div className="text-xs sm:text-sm">
          <p className="font-extrabold">{t.scans.sebiNoticeTitle}</p>
          <p className="mt-0.5 text-amber-900/90 leading-relaxed">{t.scans.sebiNoticeBody}</p>
        </div>
      </div>

      {/* 6 Core Scan Selector Cards */}
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {coreScans.map((scan) => {
          const selected = scan.id === activeScan.id;
          return (
            <button
              key={scan.id}
              type="button"
              onClick={() => handleSelectScan(scan.id)}
              className={`rounded-2xl border p-4 text-left transition-all ${
                selected
                  ? 'border-navy-900 bg-navy-900 text-white shadow-elevated'
                  : 'border-slate-200 bg-white text-navy-900 hover:border-slate-300'
              }`}
            >
              <div className="flex items-center justify-between gap-2">
                <span
                  className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                    scan.isWarningScan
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
                  {scan.isWarningScan && <ShieldAlert className="h-3 w-3" />}
                  {!scan.isFree && <Lock className="h-3 w-3" />}
                  <span>{scan.isFree ? t.scans.freeBadge : t.scans.proBadge}</span>
                </span>
                <span className={`font-mono text-xs ${selected ? 'text-slate-300' : 'text-slate-400'}`}>
                  {scan.stocks.filter((st) => (sectorMode === 'bfsi' ? st.isBfsi : !st.isBfsi)).length} stocks
                </span>
              </div>
              <h2 className="mt-2.5 text-base font-extrabold">{L(scan.name)}</h2>
              <p className={`mt-1 text-xs leading-relaxed ${selected ? 'text-slate-300' : 'text-slate-600'}`}>
                {L(scan.tagline)}
              </p>
            </button>
          );
        })}
      </div>

      {/* Active Scan Detail Panel + Threshold Sliders */}
      <section className="surface-card overflow-hidden">
        <div className="border-b border-slate-200 bg-slate-50/80 p-5 sm:p-6 space-y-4">
          <div className="flex flex-wrap items-start justify-between gap-4">
            <div>
              <h3 className="text-xl font-extrabold text-navy-900">{L(activeScan.name)}</h3>
              <p className="mt-1 font-mono text-xs font-semibold text-trust-700 bg-trust-50 border border-trust-500/20 inline-block rounded-lg px-3 py-1.5">
                {sectorMode === 'bfsi' ? activeScan.criteriaBfsi : activeScan.criteriaCorporate}
              </p>
            </div>
            <div className="text-xs text-slate-500 flex items-center gap-1.5">
              <Clock className="h-3.5 w-3.5" />
              <span>
                {t.scans.dataAsOf}: <strong className="text-slate-700">{scansData.financialDataAsOf}</strong>
              </span>
            </div>
          </div>

          {/* Threshold Sliders */}
          {!activeScan.isWarningScan && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 rounded-xl border border-slate-200 bg-white p-4">
              <div>
                <div className="flex items-center justify-between text-xs font-bold text-slate-700 mb-1.5">
                  <span className="inline-flex items-center gap-1.5">
                    <SlidersHorizontal className="h-3.5 w-3.5 text-trust-600" />
                    <span>{sectorMode === 'bfsi' ? 'Min ROE (%)' : 'Min ROCE (%)'}</span>
                  </span>
                  <span className="font-mono text-navy-900">≥ {minRoce}%</span>
                </div>
                <input
                  type="range"
                  min={activeScan.sliders?.[0]?.min ?? 8}
                  max={activeScan.sliders?.[0]?.max ?? 35}
                  step={1}
                  value={minRoce}
                  onChange={(e) => setMinRoce(Number(e.target.value))}
                  className="w-full accent-emerald-600 cursor-pointer"
                />
              </div>

              <div>
                <div className="flex items-center justify-between text-xs font-bold text-slate-700 mb-1.5">
                  <span>{sectorMode === 'bfsi' ? 'Min 5Y Loan/AUM Growth (%)' : 'Min 5Y Sales CAGR (%)'}</span>
                  <span className="font-mono text-navy-900">≥ {minGrowth}%</span>
                </div>
                <input
                  type="range"
                  min={activeScan.sliders?.[1]?.min ?? 5}
                  max={activeScan.sliders?.[1]?.max ?? 35}
                  step={1}
                  value={minGrowth}
                  onChange={(e) => setMinGrowth(Number(e.target.value))}
                  className="w-full accent-emerald-600 cursor-pointer"
                />
              </div>
            </div>
          )}
        </div>

        {/* Stock Rows (Blurred & Locked if Pro Scan and Free User) */}
        <div className="relative">
          {isLockedScan && (
            <div className="absolute inset-0 z-20 flex flex-col items-center justify-center bg-white/75 p-6 text-center backdrop-blur-[3px]">
              <div className="max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-elevated space-y-3">
                <div className="mx-auto flex h-11 w-11 items-center justify-center rounded-xl bg-navy-900 text-gold-400">
                  <Lock className="h-5 w-5" />
                </div>
                <h4 className="text-lg font-extrabold text-navy-900">
                  Unlock {L(activeScan.name)} with TIDI Pro
                </h4>
                <p className="text-xs sm:text-sm text-slate-600">
                  2 Core Scans are open free for everyone. Upgrade to Pro (from ₹250/mo) to unlock
                  all 6 scans including High-Growth, Improving Fundamentals, Cash Flow Champions, and
                  Financial Red Flags.
                </p>
                <button
                  type="button"
                  onClick={() => openUpgradeModal('YTKANNADA', `scan_lock:${activeScan.id}`)}
                  className="inline-flex items-center gap-2 rounded-xl bg-trust-600 px-5 py-2.5 text-sm font-bold text-white hover:bg-trust-700"
                >
                  <Crown className="h-4 w-4 text-gold-400" />
                  <span>{t.cta.unlockPro}</span>
                </button>
              </div>
            </div>
          )}

          <div className={`divide-y divide-slate-200 ${isLockedScan ? 'blur-teaser' : ''}`}>
            {filteredStocks.length === 0 ? (
              <div className="p-8 text-center text-sm text-slate-500">
                No companies match the current slider thresholds in this sector filter. Lower the
                sliders slightly to inspect qualifying stocks.
              </div>
            ) : (
              filteredStocks.map((stock) => {
                const isExpanded = expandedStock === stock.symbol;
                const saved = watchlist.includes(stock.symbol);

                return (
                  <div key={stock.symbol} className="p-5 sm:p-6">
                    <div className="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
                      <div>
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="font-mono text-lg font-extrabold text-navy-900">
                            {stock.symbol}
                          </span>
                          <span className="text-sm font-semibold text-slate-700">
                            {stock.name}
                          </span>
                          <span className="rounded-full bg-slate-100 px-2.5 py-0.5 text-[11px] font-semibold text-slate-600">
                            {stock.sector}
                          </span>
                        </div>
                        <p className="mt-1 text-xs text-slate-500">
                          {t.scans.dataAsOf}: {stock.dataDate}
                        </p>
                      </div>

                      {/* Key Metrics */}
                      <div className="flex flex-wrap items-center gap-3 sm:gap-5 text-xs">
                        <div>
                          <p className="text-[10px] uppercase text-slate-400 font-semibold">CMP</p>
                          <p className="font-mono font-bold text-navy-900 tabular-nums">{stock.price}</p>
                        </div>
                        <div>
                          <p className="text-[10px] uppercase text-slate-400 font-semibold">
                            {stock.isBfsi ? 'ROE' : 'ROCE'}
                          </p>
                          <p className="font-mono font-bold text-trust-700 tabular-nums">
                            {stock.roceOrRoe}%
                          </p>
                        </div>
                        <div>
                          <p className="text-[10px] uppercase text-slate-400 font-semibold">5Y Growth</p>
                          <p className="font-mono font-bold text-navy-900 tabular-nums">
                            {stock.salesCagr5y}%
                          </p>
                        </div>
                        <div>
                          <p className="text-[10px] uppercase text-slate-400 font-semibold">Balance Sheet</p>
                          <p className="font-mono font-semibold text-slate-700">{stock.debtToEquity}</p>
                        </div>
                        <div>
                          <p className="text-[10px] uppercase text-slate-400 font-semibold">Valuation</p>
                          <p className="font-mono font-semibold text-slate-700">{stock.valuation}</p>
                        </div>

                        <div className="flex items-center gap-2">
                          {!isLockedScan ? (
                            <button
                              type="button"
                              onClick={() =>
                                openStockChart({
                                  symbol: stock.symbol,
                                  exchange: stock.exchange || 'NSE',
                                  lastPrice: parseInrPrice(stock.price),
                                })
                              }
                              aria-label={`View chart for ${stock.symbol}`}
                              title={`View ${stock.symbol} chart & fundamentals`}
                              className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-white px-3 py-1.5 text-xs font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                            >
                              <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                              <span>Chart</span>
                            </button>
                          ) : null}

                          <button
                            type="button"
                            onClick={() => toggleWatchlist(stock.symbol)}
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
                            <span>{saved ? t.scans.watchlistAdded : t.scans.watchlistAdd}</span>
                          </button>

                          <button
                            type="button"
                            onClick={() =>
                              setExpandedStock((prev) => (prev === stock.symbol ? null : stock.symbol))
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

                    {/* Expandable Deep Dive: Why it qualified + 5Y trend + Key risks */}
                    {isExpanded && (
                      <div className="mt-5 grid grid-cols-1 gap-4 rounded-2xl border border-slate-200 bg-slate-50 p-4 lg:grid-cols-12">
                        <div className="lg:col-span-5 space-y-3">
                          <div>
                            <p className="text-xs font-extrabold uppercase tracking-wider text-trust-700">
                              {t.scans.whyQualified}
                            </p>
                            <p className="mt-1 text-xs sm:text-sm leading-relaxed text-slate-700">
                              {L(stock.whyQualified)}
                            </p>
                          </div>
                          <div className="rounded-xl border border-red-200/80 bg-red-50/70 p-3">
                            <p className="text-xs font-extrabold uppercase tracking-wider text-red-700">
                              {t.scans.keyRisks}
                            </p>
                            <p className="mt-1 text-xs leading-relaxed text-red-900">
                              {L(stock.keyRisks)}
                            </p>
                          </div>
                        </div>

                        <div className="lg:col-span-7">
                          <p className="text-xs font-extrabold uppercase tracking-wider text-navy-900 mb-2">
                            {t.scans.fiveYearTrend}
                          </p>
                          <div className="grid grid-cols-2 sm:grid-cols-5 gap-2">
                            {(stock.fiveYearTrend || []).map((row) => (
                              <div
                                key={row.fy}
                                className="rounded-xl border border-slate-200 bg-white p-2.5 text-xs"
                              >
                                <p className="font-mono font-bold text-navy-900">{row.fy}</p>
                                <p className="mt-1 text-[11px] text-slate-500">{row.rev}</p>
                                <p className="font-mono text-xs font-semibold text-slate-800">
                                  PAT {row.pat}
                                </p>
                                <p className="mt-1 rounded bg-trust-50 px-1.5 py-0.5 font-mono text-[10px] font-bold text-trust-700">
                                  {row.metric}
                                </p>
                              </div>
                            ))}
                          </div>
                        </div>
                      </div>
                    )}
                  </div>
                );
              })
            )}
          </div>
        </div>
      </section>

      {/* Upcoming 4 Phase 2 Scans Preview */}
      <section className="space-y-4">
        <div className="flex items-center gap-2">
          <Sparkles className="h-5 w-5 text-gold-600" />
          <h2 className="text-xl font-extrabold text-navy-900">{t.scans.phase2Title}</h2>
        </div>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {phase2Scans.map((p2) => (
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
