import React from 'react';
import { Link } from 'react-router-dom';
import {
  ArrowRight,
  Calendar,
  CandlestickChart,
  Crown,
  Headphones,
  Lock,
  MapPin,
  Pause,
  PieChart,
  Play,
  SearchCode,
  Share2,
  ShieldAlert,
  Sparkles,
  TrendingUp,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { useAudioPlayer } from '../context/AudioContext';
import { resolveHomeSections } from '../lib/layoutEngine';
import { chartableStocks, parseInrPrice } from '../lib/stockChartMath';
import BannerCarousel from '../components/BannerCarousel';
import MorningPulseCard from '../components/MorningPulseCard';

export default function HomePage() {
  const {
    appConfig,
    briefing,
    scansData,
    insightCards,
    modelPortfolios,
    recommendations,
    academy,
    isPro,
    openUpgradeModal,
    openShareModal,
    openStockChart,
  } = useApp();
  const { L, t } = useLanguage();
  const { currentTrack, isPlaying, playTrack } = useAudioPlayer();

  const orderedSections = resolveHomeSections(appConfig);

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
              {/* Pinned Stock Recommendation Teaser Cards (7 cols) */}
              <div className="lg:col-span-7 space-y-4">
                {recommendations.slice(0, 3).map((rec) => {
                  const locked = rec.isPro && !isPro;
                  const audioId = rec.audioRationale?.id;
                  const isThisPlaying = currentTrack?.id === audioId && isPlaying;

                  return (
                    <article
                      key={rec.id}
                      className="surface-card p-5 transition hover:border-slate-300"
                    >
                      <div className="flex flex-wrap items-start justify-between gap-3">
                        <div className="space-y-1">
                          <div className="flex flex-wrap items-center gap-2">
                            <span
                              className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide ${
                                rec.status === 'ACTIVE'
                                  ? 'bg-emerald-100 text-emerald-800'
                                  : rec.status === 'HOLD'
                                    ? 'bg-amber-100 text-amber-800'
                                    : 'bg-slate-100 text-slate-700'
                              }`}
                            >
                              ● {rec.status}
                            </span>
                            <span className="text-xs font-semibold text-slate-500">
                              {L(rec.sector)}
                            </span>
                            <span className="text-xs text-slate-400">· {rec.publishedAt}</span>
                          </div>

                          <div className="flex items-center gap-2 pt-0.5">
                            {locked ? (
                              <>
                                <span
                                  aria-hidden="true"
                                  className="blur-teaser font-mono text-lg font-extrabold text-navy-900"
                                >
                                  {rec.symbol}
                                </span>
                                <span className="inline-flex items-center gap-1 rounded-md bg-navy-900 px-2 py-0.5 text-[11px] font-bold text-gold-400">
                                  <Lock className="h-3 w-3" />
                                  <span>{t.recommendations.lockedTicker}</span>
                                </span>
                                <button
                                  type="button"
                                  onClick={() => openUpgradeModal('YTKANNADA', `pinned_rec_chart:${rec.id}`)}
                                  aria-label="Unlock Pro to view chart"
                                  title="Unlock Pro to view chart"
                                  className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-50 px-2 py-1 text-[11px] font-bold text-slate-600 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                >
                                  <CandlestickChart className="h-3.5 w-3.5" />
                                  <span className="hidden sm:inline">Chart</span>
                                </button>
                              </>
                            ) : (
                              <>
                                <span className="font-mono text-lg font-extrabold text-navy-900">
                                  {rec.symbol}
                                </span>
                                <span className="text-sm font-medium text-slate-600">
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
                                  className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-50 px-2 py-1 text-[11px] font-bold text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                >
                                  <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                                  <span className="hidden sm:inline">Chart</span>
                                </button>
                              </>
                            )}
                          </div>
                        </div>

                        {/* Entry & Target (blurred for locked Pro ideas) */}
                        <div className="flex items-center gap-3 rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-xs">
                          <div>
                            <p className="text-[10px] font-semibold uppercase text-slate-400">
                              {t.recommendations.entryRange}
                            </p>
                            <p
                              className={`font-mono font-bold text-navy-900 tabular-nums ${
                                locked ? 'blur-teaser' : ''
                              }`}
                            >
                              {rec.entryRange}
                            </p>
                          </div>
                          <div className="h-6 w-px bg-slate-200" />
                          <div>
                            <p className="text-[10px] font-semibold uppercase text-slate-400">
                              {t.recommendations.horizon}
                            </p>
                            <p className="font-semibold text-slate-700">{L(rec.horizon)}</p>
                          </div>
                        </div>
                      </div>

                      <p className="mt-3 text-sm leading-relaxed text-slate-700">
                        {L(rec.teaserThesis)}
                      </p>

                      <div className="mt-4 flex flex-wrap items-center justify-between gap-2 border-t border-slate-100 pt-3.5">
                        {/* 60-second Why I Picked This Audio Trigger */}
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
                            className="inline-flex items-center gap-2 rounded-xl border border-navy-900/15 bg-navy-900/5 px-3.5 py-2 text-xs font-bold text-navy-900 transition hover:bg-navy-900 hover:text-white"
                          >
                            {isThisPlaying ? (
                              <Pause className="h-3.5 w-3.5 fill-current" />
                            ) : (
                              <Play className="h-3.5 w-3.5 fill-current" />
                            )}
                            <Headphones className="h-3.5 w-3.5 text-trust-600" />
                            <span>{t.cta.listenAudio}</span>
                            <span className="font-mono text-[11px] opacity-70">
                              0:{rec.audioRationale.durationSeconds}
                            </span>
                          </button>
                        )}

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
                          <Link
                            to="/recommendations"
                            className="inline-flex items-center gap-1 text-xs font-bold text-trust-700 hover:underline"
                          >
                            <span>Full Thesis &amp; Risks</span>
                            <ArrowRight className="h-3.5 w-3.5" />
                          </Link>
                        )}
                      </div>
                    </article>
                  );
                })}
              </div>

              {/* Pinned Model Portfolios Column (5 cols) */}
              <div className="lg:col-span-5 space-y-4">
                {modelPortfolios.slice(0, 3).map((mp) => {
                  const unlockedStocks = chartableStocks(
                    (mp.holdings || [])
                      .filter(
                        (h) =>
                          h.action !== 'BUFFER' &&
                          h.symbol !== 'CASH_LIQUID' &&
                          (!mp.isPro || !h.lockedForFree || isPro),
                      )
                      .map((h) => ({
                        symbol: h.symbol,
                        exchange: h.exchange || 'NSE',
                        lastPrice: parseInrPrice(h.price || h.cmp),
                      })),
                  );

                  return (
                    <div
                      key={mp.id}
                      className="surface-card flex flex-col justify-between p-5 transition hover:border-trust-500/40"
                    >
                      <div>
                        <div className="flex items-center justify-between gap-2">
                          <span className="inline-flex items-center gap-1.5 text-xs font-bold text-trust-700">
                            <PieChart className="h-3.5 w-3.5" />
                            <span>{L(mp.category)}</span>
                          </span>
                          <div className="flex items-center gap-1.5">
                            <span className="rounded-full bg-slate-100 px-2.5 py-0.5 text-[11px] font-semibold text-slate-600">
                              {L(mp.horizon)}
                            </span>
                            <button
                              type="button"
                              onClick={() => {
                                if (unlockedStocks.length > 0) {
                                  openStockChart({ stocks: unlockedStocks, title: L(mp.name) });
                                } else {
                                  openUpgradeModal('YTKANNADA', `portfolio_chart:${mp.slug}`);
                                }
                              }}
                              aria-label={
                                unlockedStocks.length > 0
                                  ? `View stock charts for ${L(mp.name)}`
                                  : `Unlock Pro to view charts for ${L(mp.name)}`
                              }
                              title={
                                unlockedStocks.length > 0
                                  ? `View constituent charts (${unlockedStocks.length} unlocked)`
                                  : 'Unlock Pro to view portfolio charts'
                              }
                              className="inline-flex items-center justify-center rounded-lg border border-slate-200 bg-slate-50 p-1.5 text-navy-900 transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                            >
                              <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                            </button>
                          </div>
                        </div>
                        <h3 className="mt-1.5 text-lg font-extrabold text-navy-900">
                          {L(mp.name)}
                        </h3>
                        <p className="mt-1 text-xs leading-relaxed text-slate-600 line-clamp-2">
                          {L(mp.objective)}
                        </p>

                        <div className="mt-3 grid grid-cols-3 gap-2 rounded-xl bg-slate-50 p-2.5 text-center border border-slate-100">
                          <div>
                            <p className="text-[10px] font-semibold uppercase text-slate-400">Stocks</p>
                            <p className="font-mono text-sm font-bold text-navy-900">{mp.stockCount}</p>
                          </div>
                          <div>
                            <p className="text-[10px] font-semibold uppercase text-slate-400">Cash</p>
                            <p className="font-mono text-sm font-bold text-navy-900">{mp.cashWeightPct}%</p>
                          </div>
                          <div>
                            <p className="text-[10px] font-semibold uppercase text-slate-400">Min Capital</p>
                            <p className="font-mono text-xs font-bold text-navy-900 mt-0.5">
                              {mp.indicativeCapital}
                            </p>
                          </div>
                        </div>
                      </div>

                      <div className="mt-4 flex items-center justify-between border-t border-slate-100 pt-3">
                        <span className="text-[11px] text-slate-500">
                          Last Rebalance: <strong className="text-slate-700">{mp.rebalanceLog?.[0]?.date}</strong>
                        </span>
                        <Link
                          to={`/portfolios?selected=${mp.slug}`}
                          className="inline-flex items-center gap-1 text-xs font-bold text-navy-900 hover:text-trust-700"
                        >
                          <span>{mp.isPro && !isPro ? 'Preview Basket' : 'View Weights'}</span>
                          <ArrowRight className="h-3.5 w-3.5" />
                        </Link>
                      </div>
                    </div>
                  );
                })}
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
                <span>Open All 6 Scans + BFSI Mode</span>
              </Link>
            </div>

            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
              {(scansData?.coreScans || []).map((scan) => {
                const locked = !scan.isFree && !isPro;
                return (
                  <Link
                    key={scan.id}
                    to={`/scans?scan=${scan.id}`}
                    className="surface-card group flex flex-col justify-between p-5 transition hover:-translate-y-0.5 hover:border-trust-500/50"
                  >
                    <div>
                      <div className="flex items-center justify-between gap-2">
                        <span
                          className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[11px] font-bold ${
                            scan.isWarningScan
                              ? 'bg-red-50 text-red-700 border border-red-200'
                              : scan.isFree
                                ? 'bg-trust-50 text-trust-700 border border-trust-500/20'
                                : 'bg-gold-50 text-gold-700 border border-gold-400/40'
                          }`}
                        >
                          {scan.isWarningScan && <ShieldAlert className="h-3 w-3" />}
                          {!scan.isFree && <Lock className="h-3 w-3" />}
                          <span>{scan.isFree ? t.scans.freeBadge : t.scans.proBadge}</span>
                        </span>
                        <span className="font-mono text-xs font-semibold text-slate-400">
                          {scan.stocks.length} matches
                        </span>
                      </div>

                      <h3 className="mt-3 text-base font-extrabold text-navy-900 group-hover:text-trust-700">
                        {L(scan.name)}
                      </h3>
                      <p className="mt-1 text-xs leading-relaxed text-slate-600">
                        {L(scan.tagline)}
                      </p>
                    </div>

                    <div className="mt-4 flex items-center justify-between border-t border-slate-100 pt-3 text-xs">
                      <span className="truncate font-mono text-[11px] text-slate-500 max-w-[72%]">
                        {scan.criteriaCorporate.split('·')[0]}
                      </span>
                      <span className="font-bold text-navy-900 group-hover:text-trust-700">
                        {locked ? 'Preview →' : 'Explore →'}
                      </span>
                    </div>
                  </Link>
                );
              })}
            </div>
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
                    <p className="mt-2 text-xs leading-relaxed text-slate-300">
                      {L(card.body)}
                    </p>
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
                <p className="text-sm leading-relaxed text-slate-600">
                  {t.home.academySubtitle}
                </p>
                <div className="pt-2 flex flex-wrap gap-3">
                  <Link
                    to="/academy"
                    className="inline-flex items-center gap-2 rounded-xl bg-navy-900 px-5 py-3 text-sm font-bold text-white hover:bg-navy-800"
                  >
                    <span>Watch Course Preview (PiP Video)</span>
                    <ArrowRight className="h-4 w-4" />
                  </Link>
                  <Link
                    to="/academy#workshops"
                    className="inline-flex items-center gap-2 rounded-xl border border-slate-300 bg-white px-5 py-3 text-sm font-bold text-navy-900 hover:bg-slate-50"
                  >
                    <span>Karnataka Workshops</span>
                  </Link>
                </div>
              </div>

              <div className="lg:col-span-5 space-y-2.5">
                {(academy?.workshops || []).slice(0, 2).map((ws) => (
                  <Link
                    key={ws.id}
                    to="/academy#workshops"
                    className="block rounded-2xl border border-slate-200 bg-slate-50 p-4 transition hover:border-trust-500/50 hover:bg-white"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="inline-flex items-center gap-1.5 text-sm font-extrabold text-navy-900">
                        <MapPin className="h-4 w-4 text-trust-600" />
                        <span>{ws.city}</span>
                      </span>
                      <span className="rounded-full bg-emerald-100 px-2 py-0.5 text-[11px] font-bold text-emerald-800">
                        {ws.seatsLeft} seats left
                      </span>
                    </div>
                    <p className="mt-1 flex items-center gap-1.5 text-xs text-slate-600">
                      <Calendar className="h-3.5 w-3.5 text-slate-400" />
                      <span>
                        {ws.date} · {ws.language}
                      </span>
                    </p>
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
