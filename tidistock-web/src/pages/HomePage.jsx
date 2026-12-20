import React from 'react';
import { Link } from 'react-router-dom';
import {
  ArrowRight,
  Calendar,
  CandlestickChart,
  Crown,
  GraduationCap,
  Lock,
  MapPin,
  PieChart,
  RefreshCw,
  SearchCode,
  Share2,
  ShieldAlert,
  Sparkles,
  TrendingUp,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { isPortfolioUnlocked, isRecommendationLocked } from '../lib/api';
import { resolveHomeSections } from '../lib/layoutEngine';
import { chartableStocks } from '../lib/stockChartMath';
import BannerCarousel from '../components/BannerCarousel';
import MorningPulseCard from '../components/MorningPulseCard';
import MarketPulsePollCard from '../components/MarketPulsePollCard';
import ChartOfTheDayCard from '../components/ChartOfTheDayCard';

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

function formatFirstPlanPrice(onetimeOptions) {
  if (!Array.isArray(onetimeOptions) || onetimeOptions.length === 0) return null;
  const opt = onetimeOptions[0];
  if (typeof opt === 'number' && Number.isFinite(opt)) {
    return `₹${Math.round(opt).toLocaleString('en-IN')}`;
  }
  if (opt && typeof opt === 'object') {
    const raw = opt.amount ?? opt.price ?? opt.amountInr ?? opt.value;
    const num = Number(raw);
    if (raw !== null && raw !== undefined && raw !== '' && Number.isFinite(num)) {
      return `₹${Math.round(num).toLocaleString('en-IN')}`;
    }
  }
  return null;
}

export default function HomePage() {
  const {
    appConfig,
    briefing,
    scansData,
    insightCards,
    modelPortfolios,
    recommendations,
    recommendationsMeta,
    academy,
    unavailable,
    isLoading,
    refreshData,
    isPro,
    openUpgradeModal,
    openShareModal,
    openStockChart,
  } = useApp();
  const { lang, L, t } = useLanguage();

  const baseSections = resolveHomeSections(appConfig);
  const dailyExplicitlyDisabled = Array.isArray(appConfig?.homeSections) &&
    appConfig.homeSections.some((s) => s?.id === 'daily_engagement' && s?.enabled === false);
  const orderedSections =
    !dailyExplicitlyDisabled && !baseSections.some((s) => s.id === 'daily_engagement')
      ? (() => {
          const next = [...baseSections];
          const pulseIdx = next.findIndex((s) => s.id === 'morning_pulse');
          const insertAt = pulseIdx >= 0 ? pulseIdx + 1 : next.length;
          next.splice(insertAt, 0, { id: 'daily_engagement', enabled: true, order: 4 });
          return next;
        })()
      : baseSections;
  const liveScans = scansData?.scans || [];
  const branches = academy?.branches || [];
  const courses = academy?.courses || [];

  const renderSection = (section) => {
    switch (section.id) {
      case 'banner_carousel':
        return <BannerCarousel key={section.id} banners={appConfig?.banners || []} />;

      case 'pinned_research':
        return (
          <section key={section.id} className="space-y-5">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <div>
                <div className="inline-flex items-center gap-1.5 text-xs font-bold uppercase tracking-wider text-trust-700 mb-1">
                  <TrendingUp className="h-3.5 w-3.5" />
                  <span>Pinned Research Desk</span>
                </div>
                <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
                  {t.home.pinnedTitle}
                </h2>
                <p className="mt-1 text-sm text-slate-600 max-w-2xl">
                  {t.home.pinnedSubtitle}
                </p>
              </div>
              <div className="flex items-center gap-3 text-xs sm:text-sm font-bold">
                <Link
                  to="/portfolios"
                  className="inline-flex items-center gap-1 text-navy-900 hover:text-trust-700"
                >
                  <span>{t.nav.portfolios}</span>
                  <ArrowRight className="h-4 w-4" />
                </Link>
                <span className="text-slate-300">|</span>
                <Link
                  to="/recommendations"
                  className="inline-flex items-center gap-1 text-trust-700 hover:underline"
                >
                  <span>{t.nav.recommendations}</span>
                  <ArrowRight className="h-4 w-4" />
                </Link>
              </div>
            </div>

            <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
              {/* Live Research Calls Column (7 cols) */}
              <div className="lg:col-span-7 space-y-4">
                {recommendationsMeta?.total > 0 && (
                  <div className="flex items-center justify-between text-xs font-semibold text-slate-500">
                    <span>
                      {recommendationsMeta.liveCount} Live · {recommendationsMeta.closedCount} Closed
                      Calls
                    </span>
                    <Link
                      to="/recommendations"
                      className="font-bold text-trust-700 hover:underline"
                    >
                      View all {recommendationsMeta.total} →
                    </Link>
                  </div>
                )}

                {isLoading && recommendations.length === 0 ? (
                  <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
                    Loading live Research Calls…
                  </div>
                ) : recommendations.length === 0 ? (
                  <div className="surface-card p-6 text-center space-y-3">
                    <p className="text-sm font-bold text-navy-900">
                      {unavailable?.recommendations
                        ? 'Research Calls Temporarily Unavailable'
                        : 'No Research Calls Available'}
                    </p>
                    <button
                      type="button"
                      onClick={refreshData}
                      className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-3.5 py-2 text-xs font-bold text-white hover:bg-navy-800"
                    >
                      <RefreshCw className="h-3.5 w-3.5" />
                      <span>Retry</span>
                    </button>
                  </div>
                ) : (
                  recommendations.slice(0, 4).map((rec) => {
                    const locked = isRecommendationLocked(rec);
                    const statusUpper = String(rec.status || '').toUpperCase();

                    return (
                      <article
                        key={rec.id}
                        className="surface-card p-5 transition hover:border-slate-300"
                      >
                        <div className="flex flex-wrap items-center justify-between gap-3">
                          <div className="space-y-1.5">
                            <div className="flex flex-wrap items-center gap-2">
                              <span
                                className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide ${
                                  statusUpper === 'LIVE'
                                    ? 'bg-emerald-100 text-emerald-800'
                                    : statusUpper === 'BOOKED_PROFIT'
                                      ? 'bg-blue-100 text-blue-800'
                                      : 'bg-slate-100 text-slate-700'
                                }`}
                              >
                                ● {statusUpper.replace(/_/g, ' ')}
                              </span>
                              <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-bold uppercase text-slate-600">
                                {String(rec.type || 'LONG_TERM').replace(/_/g, ' ')}
                              </span>
                              <span className="inline-flex items-center gap-1 text-xs text-slate-500">
                                <Calendar className="h-3 w-3 text-slate-400" />
                                <span>{formatDate(rec.startDate)}</span>
                              </span>
                            </div>

                            {locked ? (
                              <div className="flex flex-wrap items-center gap-2 pt-0.5">
                                <span
                                  aria-hidden="true"
                                  className="rounded-md bg-slate-200/80 px-2.5 py-0.5 font-mono text-xs font-bold text-slate-600 blur-[3px] select-none"
                                >
                                  Pro Research Pick · Locked
                                </span>
                                <span className="inline-flex items-center gap-1 rounded-md bg-navy-900 px-2 py-0.5 text-[11px] font-bold text-gold-400">
                                  <Lock className="h-3 w-3" />
                                  <span>Pro Research Pick · Locked</span>
                                </span>
                              </div>
                            ) : (
                              <div className="flex flex-wrap items-center gap-2 pt-0.5">
                                <span className="font-mono text-lg font-extrabold text-navy-900">
                                  {rec.stockSymbol}
                                </span>
                                {rec.stockName && rec.stockName !== rec.stockSymbol && (
                                  <span className="text-sm font-medium text-slate-600">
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
                                  className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-50 px-2 py-1 text-[11px] font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                >
                                  <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                  <span className="hidden sm:inline">Chart</span>
                                </button>
                              </div>
                            )}
                          </div>

                          {locked ? (
                            <button
                              type="button"
                              onClick={() => openUpgradeModal('YTKANNADA', `pinned_rec:${rec.id}`)}
                              className="inline-flex items-center gap-1.5 rounded-xl bg-trust-600 px-3.5 py-2 text-xs font-bold text-white hover:bg-trust-700"
                            >
                              <Crown className="h-3.5 w-3.5 text-gold-400" />
                              <span>{t.cta.unlockPro}</span>
                            </button>
                          ) : (
                            <div className="flex items-center gap-3 rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-xs">
                              <div>
                                <p className="text-[10px] font-semibold uppercase text-slate-400">
                                  Trigger
                                </p>
                                <p className="font-mono font-bold text-navy-900 tabular-nums">
                                  {formatInr(rec.triggerPrice)}
                                </p>
                              </div>
                              <div className="h-6 w-px bg-slate-200" />
                              <div>
                                <p className="text-[10px] font-semibold uppercase text-slate-400">
                                  Target
                                </p>
                                <p className="font-mono font-bold text-trust-700 tabular-nums">
                                  {formatInr(rec.targetPrice)}
                                </p>
                              </div>
                            </div>
                          )}
                        </div>
                      </article>
                    );
                  })
                )}
              </div>

              {/* Model Portfolios Column (5 cols) */}
              <div className="lg:col-span-5 space-y-4">
                {isLoading && modelPortfolios.length === 0 ? (
                  <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
                    Loading Model Portfolios…
                  </div>
                ) : modelPortfolios.length === 0 ? (
                  <div className="surface-card p-6 text-center space-y-3">
                    <p className="text-sm font-bold text-navy-900">
                      {unavailable?.portfolios
                        ? 'Model Portfolios Temporarily Unavailable'
                        : 'No Model Portfolios Available'}
                    </p>
                    <button
                      type="button"
                      onClick={refreshData}
                      className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-3.5 py-2 text-xs font-bold text-white hover:bg-navy-800"
                    >
                      <RefreshCw className="h-3.5 w-3.5" />
                      <span>Retry</span>
                    </button>
                  </div>
                ) : (
                  modelPortfolios.slice(0, 4).map((mp) => {
                    const unlocked = isPortfolioUnlocked(mp);
                    const unlockedStocks = unlocked
                      ? chartableStocks(
                          mp.constituents.map((c) => ({
                            symbol: c.symbol,
                            exchange: c.exchange || 'NSE',
                            lastPrice: c.price ?? undefined,
                          })),
                        )
                      : [];
                    const planPrice = formatFirstPlanPrice(mp.onetimeOptions);

                    return (
                      <div
                        key={mp.id}
                        className="surface-card flex flex-col justify-between p-5 transition hover:border-trust-500/40"
                      >
                        <div>
                          <div className="flex items-center justify-between gap-2">
                            <span className="inline-flex items-center gap-1.5 text-xs font-bold text-trust-700">
                              <PieChart className="h-3.5 w-3.5" />
                              <span>{mp.riskProfile}</span>
                            </span>
                            <div className="flex items-center gap-1.5">
                              {unlocked ? (
                                <>
                                  <span className="rounded-full bg-emerald-100 px-2.5 py-0.5 text-[10px] font-bold uppercase text-emerald-800">
                                    SUBSCRIBED
                                  </span>
                                  {unlockedStocks.length > 0 && (
                                    <button
                                      type="button"
                                      onClick={() =>
                                        openStockChart({ stocks: unlockedStocks, title: mp.name })
                                      }
                                      aria-label={`View stock charts for ${mp.name}`}
                                      title={`View constituent charts (${unlockedStocks.length})`}
                                      className="inline-flex items-center justify-center rounded-lg border border-slate-200 bg-slate-50 p-1.5 text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                    >
                                      <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                    </button>
                                  )}
                                </>
                              ) : (
                                <span className="inline-flex items-center gap-1 rounded-full bg-navy-900 px-2.5 py-0.5 text-[10px] font-bold uppercase text-gold-400">
                                  <Lock className="h-2.5 w-2.5" />
                                  <span>LOCKED</span>
                                </span>
                              )}
                            </div>
                          </div>

                          <h3 className="mt-1.5 text-lg font-extrabold text-navy-900">
                            {mp.name}
                          </h3>
                          {mp.description && (
                            <p className="mt-1 text-xs leading-relaxed text-slate-600 line-clamp-2">
                              {mp.description}
                            </p>
                          )}

                          <div className="mt-3 grid grid-cols-2 gap-2 rounded-xl bg-slate-50 p-2.5 text-center border border-slate-100">
                            <div>
                              <p className="text-[10px] font-semibold uppercase text-slate-400">
                                Rebalance
                              </p>
                              <p className="text-xs font-bold text-navy-900 mt-0.5">
                                {mp.rebalanceFrequency}
                              </p>
                            </div>
                            <div>
                              <p className="text-[10px] font-semibold uppercase text-slate-400">
                                {mp.minInvestmentDisplay ? 'Min Investment' : 'Plans From'}
                              </p>
                              <p className="font-mono text-xs font-bold text-navy-900 mt-0.5">
                                {mp.minInvestmentDisplay || planPrice || 'View Plans'}
                              </p>
                            </div>
                          </div>
                        </div>

                        <div className="mt-4 flex items-center justify-between border-t border-slate-100 pt-3">
                          {unlocked ? (
                            <span className="text-[11px] font-semibold text-trust-700">
                              {mp.constituents.length} stocks unlocked
                            </span>
                          ) : (
                            <span className="inline-flex items-center gap-1 text-[11px] text-slate-500">
                              <Lock className="h-3 w-3 text-slate-400" />
                              <span>Subscribe to unlock stocks</span>
                            </span>
                          )}
                          <Link
                            to={`/portfolios?selected=${mp.slug}`}
                            className="inline-flex items-center gap-1 text-xs font-bold text-navy-900 hover:text-trust-700"
                          >
                            <span>{unlocked ? 'View Weights' : 'Inspect Plan'}</span>
                            <ArrowRight className="h-3.5 w-3.5" />
                          </Link>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          </section>
        );

      case 'morning_pulse':
        return (
          <section key={section.id} className="space-y-4">
            <div>
              <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
                {t.home.morningPulseTitle}
              </h2>
              <p className="mt-1 text-sm text-slate-600">{t.home.morningPulseSubtitle}</p>
            </div>
            <MorningPulseCard briefing={briefing} />
          </section>
        );

      case 'daily_engagement':
        return (
          <section key={section.id} className="grid grid-cols-1 gap-6 lg:grid-cols-2">
            <MarketPulsePollCard />
            <ChartOfTheDayCard chartData={appConfig?.chartOfTheDay} />
          </section>
        );

      case 'fundamental_scans_preview':
        return (
          <section key={section.id} className="space-y-5">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <div>
                <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
                  {t.home.scansTitle}
                </h2>
                <p className="mt-1 text-sm text-slate-600 max-w-2xl">{t.home.scansSubtitle}</p>
              </div>
              <Link
                to="/scans"
                className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-4 py-2 text-xs sm:text-sm font-bold text-white hover:bg-navy-800"
              >
                <SearchCode className="h-4 w-4 text-trust-500" />
                <span>Open All {liveScans.length || 10} Scans + BFSI Mode</span>
              </Link>
            </div>

            {isLoading && liveScans.length === 0 ? (
              <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
                Evaluating live Fundamental Scans…
              </div>
            ) : liveScans.length === 0 ? (
              <div className="surface-card p-6 text-center space-y-3">
                <p className="text-sm font-bold text-navy-900">
                  {unavailable?.scans
                    ? 'Fundamental Scans Temporarily Unavailable'
                    : 'No Fundamental Scans Available'}
                </p>
                <button
                  type="button"
                  onClick={refreshData}
                  className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-3.5 py-2 text-xs font-bold text-white hover:bg-navy-800"
                >
                  <RefreshCw className="h-3.5 w-3.5" />
                  <span>Retry</span>
                </button>
              </div>
            ) : (
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
                {liveScans.map((scan) => {
                  const locked = Boolean(scan.locked || (!scan.isFree && !isPro));
                  const isWarning = scan.category === 'risk';
                  const scanName = lang === 'kn' && scan.nameKn ? scan.nameKn : scan.name;
                  const scanDesc =
                    lang === 'kn' && scan.descriptionKn ? scan.descriptionKn : scan.description;
                  const firstCriterion =
                    scan.criteriaSummary?.nonFinancial?.[0] ||
                    scan.criteriaSummary?.bankNbfcInsurer?.[0] ||
                    '';

                  return (
                    <Link
                      key={scan.id}
                      to={`/scans?scan=${scan.slug || scan.id}`}
                      className="surface-card group flex flex-col justify-between p-5 transition hover:-translate-y-0.5 hover:border-trust-500/50"
                    >
                      <div>
                        <div className="flex items-center justify-between gap-2">
                          <span
                            className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[11px] font-bold ${
                              isWarning
                                ? 'bg-red-50 text-red-700 border border-red-200'
                                : scan.isFree
                                  ? 'bg-trust-50 text-trust-700 border border-trust-500/20'
                                  : 'bg-gold-50 text-gold-700 border border-gold-400/40'
                            }`}
                          >
                            {isWarning && <ShieldAlert className="h-3 w-3" />}
                            {locked && <Lock className="h-3 w-3" />}
                            <span>{scan.isFree ? t.scans.freeBadge : t.scans.proBadge}</span>
                          </span>
                          <span className="font-mono text-xs font-semibold text-slate-500">
                            {scan.totalMatches} matches
                          </span>
                        </div>

                        <h3 className="mt-3 text-base font-extrabold text-navy-900 group-hover:text-trust-700">
                          {scanName}
                        </h3>
                        <p className="mt-1 text-xs leading-relaxed text-slate-600">{scanDesc}</p>
                      </div>

                      <div className="mt-4 flex items-center justify-between border-t border-slate-100 pt-3 text-xs">
                        <span className="truncate font-mono text-[11px] text-slate-500 max-w-[70%]">
                          {firstCriterion}
                        </span>
                        <span className="font-bold text-navy-900 group-hover:text-trust-700">
                          {locked ? 'Preview →' : 'Explore →'}
                        </span>
                      </div>
                    </Link>
                  );
                })}
              </div>
            )}
          </section>
        );

      case 'insight_cards_strip':
        return (
          <section key={section.id} className="space-y-5">
            <div>
              <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
                {t.home.insightsTitle}
              </h2>
              <p className="mt-1 text-sm text-slate-600">{t.home.insightsSubtitle}</p>
            </div>

            <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
              {insightCards.map((card) => (
                <div
                  key={card.id}
                  className="flex flex-col justify-between rounded-2xl border border-slate-800 bg-gradient-to-br from-navy-950 via-navy-900 to-navy-800 p-5 text-white shadow-card"
                >
                  <div>
                    <div className="flex items-center justify-between text-[11px]">
                      <span className="rounded-full bg-trust-500/20 px-2.5 py-0.5 font-bold text-emerald-300">
                        {L(card.category)}
                      </span>
                      <span className="font-mono text-slate-400">{card.date}</span>
                    </div>
                    <p className="mt-3 inline-block rounded-lg bg-gold-500/15 px-2.5 py-1 font-mono text-xs font-bold text-amber-300">
                      {L(card.metricHighlight)}
                    </p>
                    <h3 className="mt-3 text-lg font-extrabold leading-snug text-white">
                      {L(card.headline)}
                    </h3>
                    <p className="mt-2 text-xs leading-relaxed text-slate-300">{L(card.body)}</p>
                  </div>

                  <div className="mt-5 flex items-center justify-between border-t border-white/10 pt-3.5">
                    <span className="text-[10px] text-slate-400">SEBI RA Branded PNG</span>
                    <button
                      type="button"
                      onClick={() => openShareModal(card)}
                      className="inline-flex items-center gap-1.5 rounded-xl bg-white/10 px-3 py-1.5 text-xs font-bold text-white transition hover:bg-trust-500 hover:text-navy-950"
                    >
                      <Share2 className="h-3.5 w-3.5" />
                      <span>{t.cta.shareCard}</span>
                    </button>
                  </div>
                </div>
              ))}
            </div>
          </section>
        );

      case 'academy_workshops_banner':
        return (
          <section
            key={section.id}
            className="rounded-3xl border border-slate-200 bg-white p-6 sm:p-8 shadow-card"
          >
            <div className="grid grid-cols-1 gap-8 lg:grid-cols-12 lg:items-center">
              <div className="lg:col-span-7 space-y-3">
                <span className="inline-flex items-center gap-1.5 rounded-full bg-gold-50 border border-gold-400/50 px-3 py-1 text-xs font-bold text-gold-700">
                  <Sparkles className="h-3.5 w-3.5" />
                  <span>{t.academy.courseBadge}</span>
                </span>
                <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
                  {t.home.academyTitle}
                </h2>
                <p className="text-sm leading-relaxed text-slate-600">{t.home.academySubtitle}</p>
                <div className="pt-2 flex flex-wrap gap-3">
                  <Link
                    to="/academy"
                    className="inline-flex items-center gap-2 rounded-xl bg-navy-900 px-5 py-3 text-sm font-bold text-white hover:bg-navy-800"
                  >
                    <span>Watch Course Preview (PiP Video)</span>
                    <ArrowRight className="h-4 w-4" />
                  </Link>
                  <Link
                    to="/academy#branches"
                    className="inline-flex items-center gap-2 rounded-xl border border-slate-300 bg-white px-5 py-3 text-sm font-bold text-navy-900 hover:bg-slate-50"
                  >
                    <span>
                      Karnataka Branches{branches.length > 0 ? ` (${branches.length})` : ''}
                    </span>
                  </Link>
                </div>
              </div>

              <div className="lg:col-span-5 space-y-2.5">
                {courses.slice(0, 1).map((c) => (
                  <Link
                    key={c.id}
                    to="/academy#courses"
                    className="block rounded-2xl border border-gold-400/40 bg-gold-50/40 p-4 transition hover:border-trust-500/50"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="inline-flex items-center gap-1.5 text-sm font-extrabold text-navy-900">
                        <GraduationCap className="h-4 w-4 text-trust-600" />
                        <span>{c.name} Course</span>
                      </span>
                      {c.price !== null && (
                        <span className="rounded-full bg-emerald-100 px-2.5 py-0.5 font-mono text-xs font-bold text-emerald-800">
                          {formatInr(c.price)}
                        </span>
                      )}
                    </div>
                    {c.bookingPrice !== null && (
                      <p className="mt-1 text-xs text-slate-600">
                        Seat booking from {formatInr(c.bookingPrice)} · Offline team-assisted
                        enrolment
                      </p>
                    )}
                  </Link>
                ))}

                {branches.slice(0, 2).map((br) => (
                  <Link
                    key={br.id}
                    to="/academy#branches"
                    className="block rounded-2xl border border-slate-200 bg-slate-50 p-4 transition hover:border-trust-500/50 hover:bg-white"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="inline-flex items-center gap-1.5 text-sm font-extrabold text-navy-900">
                        <MapPin className="h-4 w-4 text-trust-600" />
                        <span>{br.name}</span>
                      </span>
                      <span className="rounded-full bg-slate-200/70 px-2 py-0.5 text-[10px] font-bold text-slate-700">
                        Karnataka Branch
                      </span>
                    </div>
                    {br.address && (
                      <p className="mt-1 text-xs text-slate-600 line-clamp-1">{br.address}</p>
                    )}
                  </Link>
                ))}
              </div>
            </div>
          </section>
        );

      default:
        return null;
    }
  };

  return (
    <div className="mx-auto max-w-7xl space-y-12 px-4 py-8 sm:px-6 lg:px-8">
      {orderedSections.map(renderSection)}
    </div>
  );
}
