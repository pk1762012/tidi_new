import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import {
  fetchAcademyData,
  fetchAppConfig,
  fetchFundamentalScans,
  fetchLatestBriefing,
  fetchLatestInsightCards,
  fetchModelPortfolios,
  fetchRecommendations,
  fetchSubscriptionPrices,
  syncUserAttribution,
} from '../lib/api';
import {
  captureAttributionFromUrl,
  getConsentStatus,
  setConsentStatus,
} from '../lib/attribution';
import {
  readPromoHistory,
  recordPromoEvent,
  shouldShowPromoOverlay,
  writePromoHistory,
} from '../lib/layoutEngine';
import { chartableStocks } from '../lib/stockChartMath';
import {
  FINANCIAL_PLANNING_COURSE_PREVIEW,
  PREVIEW_APP_CONFIG,
  PREVIEW_BRIEFING,
  PREVIEW_INSIGHT_CARDS,
} from '../data/previewData';

const AppContext = createContext(null);
const WATCHLIST_KEY = 'tidi_watchlist_v1';
const PRO_KEY = 'tidi_pro_status_v1';

const EMPTY_SCANS_DATA = {
  dataStatus: 'loading',
  totalUniverseEvaluated: 0,
  isPro: false,
  freeScanCount: 0,
  proScanCount: 0,
  dataDate: null,
  noAutoBuyDisclaimer: null,
  scans: [],
};

const EMPTY_ACADEMY = {
  courses: [],
  branches: [],
  coursePreview: FINANCIAL_PLANNING_COURSE_PREVIEW,
};

export function AppProvider({ children }) {
  const [appConfig, setAppConfig] = useState(PREVIEW_APP_CONFIG);
  const [briefing, setBriefing] = useState(PREVIEW_BRIEFING);
  const [scansData, setScansData] = useState(EMPTY_SCANS_DATA);
  const [insightCards, setInsightCards] = useState(PREVIEW_INSIGHT_CARDS);
  const [subscriptionTiers, setSubscriptionTiers] = useState(PREVIEW_APP_CONFIG.subscriptionTiers);
  const [modelPortfolios, setModelPortfolios] = useState([]);
  const [recommendations, setRecommendations] = useState([]);
  const [recommendationsMeta, setRecommendationsMeta] = useState({
    total: 0,
    liveCount: 0,
    closedCount: 0,
    isPro: false,
  });
  const [academy, setAcademy] = useState(EMPTY_ACADEMY);

  const [unavailable, setUnavailable] = useState({
    portfolios: false,
    recommendations: false,
    scans: false,
    academy: false,
  });

  const [isPreviewMode, setIsPreviewMode] = useState(false);
  const [isLoading, setIsLoading] = useState(true);
  const [reloadTick, setReloadTick] = useState(0);

  const [isPro, setIsProState] = useState(() => {
    try {
      return window.localStorage.getItem(PRO_KEY) === 'true';
    } catch {
      return false;
    }
  });

  const [watchlist, setWatchlist] = useState(() => {
    try {
      const raw = window.localStorage.getItem(WATCHLIST_KEY);
      const parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  });

  const [consentStatus, setConsentStatusState] = useState(() => getConsentStatus());

  // Global modals
  const [upgradeModal, setUpgradeModal] = useState({
    open: false,
    couponCode: '',
    triggerReason: null,
  });
  const [shareModal, setShareModal] = useState({ open: false, card: null });
  const [stockChartModal, setStockChartModal] = useState({
    open: false,
    symbol: null,
    exchange: 'NSE',
    lastPrice: undefined,
    stocks: null,
    title: null,
  });
  const [activePromo, setActivePromo] = useState(null);

  // Capture attribution params on mount (never writes storage until consent accepted)
  useEffect(() => {
    captureAttributionFromUrl(window.location.search, {
      landingPage: window.location.pathname,
      referrer: document.referrer || null,
    });
    if (getConsentStatus() === 'accepted') {
      syncUserAttribution('web_session_start');
    }
  }, []);

  const refreshData = useCallback(() => {
    setReloadTick((n) => n + 1);
  }, []);

  // Bootstrap all server-driven data
  useEffect(() => {
    let mounted = true;
    async function hydrate() {
      setIsLoading(true);
      const [cfgRes, briefRes, scansRes, cardsRes, pricesRes, mpRes, recRes, acadRes] =
        await Promise.all([
          fetchAppConfig(),
          fetchLatestBriefing(),
          fetchFundamentalScans(),
          fetchLatestInsightCards(),
          fetchSubscriptionPrices(),
          fetchModelPortfolios(),
          fetchRecommendations(),
          fetchAcademyData(),
        ]);

      if (!mounted) return;
      setAppConfig(cfgRes.data);
      setBriefing(briefRes.data);
      setScansData(scansRes.data);
      setInsightCards(cardsRes.data);
      setSubscriptionTiers(pricesRes.data);
      setModelPortfolios(mpRes.data);
      setRecommendations(recRes.data);
      setRecommendationsMeta(
        recRes.meta || {
          total: recRes.data.length,
          liveCount: recRes.data.filter((r) => r.status === 'LIVE').length,
          closedCount: recRes.data.filter((r) => r.status !== 'LIVE').length,
          isPro: false,
        },
      );
      setAcademy(acadRes.data);

      setUnavailable({
        portfolios: Boolean(mpRes.isUnavailable),
        recommendations: Boolean(recRes.isUnavailable),
        scans: Boolean(scansRes.isUnavailable),
        academy: Boolean(acadRes.isUnavailable),
      });

      const serverPro = Boolean(
        mpRes.isPro || recRes.meta?.isPro || scansRes.data?.isPro,
      );
      if (serverPro && !isPro) {
        setIsProState(true);
      }

      const anyPreview = cfgRes.isPreview || briefRes.isPreview;
      setIsPreviewMode(anyPreview);
      setIsLoading(false);

      // Evaluate server-driven promo bottom sheet after brief delay
      const promo = cfgRes.data?.promoOverlay;
      const history = readPromoHistory();
      if (shouldShowPromoOverlay(promo, history, { isPro: isPro || serverPro })) {
        setTimeout(() => {
          if (!mounted) return;
          setActivePromo(promo);
          const nextHistory = recordPromoEvent(readPromoHistory(), promo.id, { permanent: false });
          writePromoHistory(nextHistory);
        }, 4200);
      }
    }
    hydrate();
    return () => {
      mounted = false;
    };
  }, [isPro, reloadTick]);

  const setProActive = useCallback((nextVal) => {
    const flag = Boolean(nextVal);
    setIsProState(flag);
    try {
      window.localStorage.setItem(PRO_KEY, String(flag));
    } catch {
      // ignore
    }
  }, []);

  const toggleWatchlist = useCallback((symbol) => {
    setWatchlist((prev) => {
      const exists = prev.includes(symbol);
      const next = exists ? prev.filter((s) => s !== symbol) : [...prev, symbol];
      try {
        window.localStorage.setItem(WATCHLIST_KEY, JSON.stringify(next));
      } catch {
        // ignore
      }
      return next;
    });
  }, []);

  const handleConsentDecision = useCallback((decision) => {
    setConsentStatus(decision);
    setConsentStatusState(decision);
    if (decision === 'accepted') {
      syncUserAttribution('consent_accepted');
    }
  }, []);

  const openUpgradeModal = useCallback((couponCode = '', triggerReason = null) => {
    setActivePromo(null);
    setUpgradeModal({ open: true, couponCode, triggerReason });
  }, []);

  const closeUpgradeModal = useCallback(() => {
    setUpgradeModal({ open: false, couponCode: '', triggerReason: null });
  }, []);

  const openShareModal = useCallback((card) => {
    setShareModal({ open: true, card });
  }, []);

  const closeShareModal = useCallback(() => {
    setShareModal({ open: false, card: null });
  }, []);

  const openStockChart = useCallback(
    ({ symbol, exchange = 'NSE', lastPrice, stocks, title } = {}) => {
      if (Array.isArray(stocks) && stocks.length > 0) {
        const list = chartableStocks(stocks);
        if (!list.length) return;
        setStockChartModal({
          open: true,
          symbol: list[0].symbol,
          exchange: list[0].exchange,
          lastPrice: list[0].lastPrice,
          stocks: list,
          title: title || null,
        });
        return;
      }
      const cleaned = chartableStocks([{ symbol, exchange, lastPrice }]);
      if (!cleaned.length) return;
      setStockChartModal({
        open: true,
        symbol: cleaned[0].symbol,
        exchange: cleaned[0].exchange,
        lastPrice: cleaned[0].lastPrice,
        stocks: null,
        title: title || null,
      });
    },
    [],
  );

  const closeStockChart = useCallback(() => {
    setStockChartModal({
      open: false,
      symbol: null,
      exchange: 'NSE',
      lastPrice: undefined,
      stocks: null,
      title: null,
    });
  }, []);

  const dismissPromo = useCallback(
    (permanent = false) => {
      if (activePromo?.id && permanent) {
        const nextHistory = recordPromoEvent(readPromoHistory(), activePromo.id, {
          permanent: true,
        });
        writePromoHistory(nextHistory);
      }
      setActivePromo(null);
    },
    [activePromo],
  );

  const value = useMemo(
    () => ({
      appConfig,
      briefing,
      scansData,
      insightCards,
      subscriptionTiers,
      modelPortfolios,
      recommendations,
      recommendationsMeta,
      academy,
      unavailable,
      isPreviewMode,
      isLoading,
      refreshData,
      isPro,
      setProActive,
      watchlist,
      toggleWatchlist,
      consentStatus,
      handleConsentDecision,
      upgradeModal,
      openUpgradeModal,
      closeUpgradeModal,
      shareModal,
      openShareModal,
      closeShareModal,
      stockChartModal,
      openStockChart,
      closeStockChart,
      activePromo,
      dismissPromo,
    }),
    [
      appConfig,
      briefing,
      scansData,
      insightCards,
      subscriptionTiers,
      modelPortfolios,
      recommendations,
      recommendationsMeta,
      academy,
      unavailable,
      isPreviewMode,
      isLoading,
      refreshData,
      isPro,
      setProActive,
      watchlist,
      toggleWatchlist,
      consentStatus,
      handleConsentDecision,
      upgradeModal,
      openUpgradeModal,
      closeUpgradeModal,
      shareModal,
      openShareModal,
      closeShareModal,
      stockChartModal,
      openStockChart,
      closeStockChart,
      activePromo,
      dismissPromo,
    ],
  );

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
}

export function useApp() {
  const ctx = useContext(AppContext);
  if (!ctx) throw new Error('useApp must be used within AppProvider');
  return ctx;
}
