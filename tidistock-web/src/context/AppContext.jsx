import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import {
  createAlert,
  deleteAlert,
  deleteWatchlistItem,
  fetchAcademyData,
  fetchAlerts,
  fetchAppConfig,
  fetchFundamentalScans,
  fetchLatestBriefing,
  fetchLatestInsightCards,
  fetchModelPortfolios,
  fetchRecommendations,
  fetchSubscriptionPrices,
  fetchWatchlist,
  hasUserAuthToken,
  normalizeWatchlistItem,
  saveWatchlistItem,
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
const WATCHLIST_META_KEY = 'tidi_watchlist_meta_v1';
const PRO_KEY = 'tidi_pro_status_v1';

function readInitialWatchlistItems() {
  try {
    const rawMeta = window.localStorage.getItem(WATCHLIST_META_KEY);
    const parsedMeta = rawMeta ? JSON.parse(rawMeta) : [];
    const bySymbol = new Map();
    if (Array.isArray(parsedMeta)) {
      for (const item of parsedMeta) {
        const norm = normalizeWatchlistItem(item);
        if (norm) bySymbol.set(norm.symbol, norm);
      }
    }
    const rawSyms = window.localStorage.getItem(WATCHLIST_KEY);
    const parsedSyms = rawSyms ? JSON.parse(rawSyms) : [];
    if (Array.isArray(parsedSyms)) {
      for (const sym of parsedSyms) {
        const norm = normalizeWatchlistItem(sym);
        if (norm && !bySymbol.has(norm.symbol)) {
          bySymbol.set(norm.symbol, norm);
        }
      }
    }
    return Array.from(bySymbol.values());
  } catch {
    return [];
  }
}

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

  const [watchlistItems, setWatchlistItems] = useState(() => readInitialWatchlistItems());
  const [alerts, setAlerts] = useState([]);
  const [isUserAuthenticated, setIsUserAuthenticated] = useState(() => hasUserAuthToken());

  const watchlist = useMemo(
    () => watchlistItems.map((item) => item.symbol),
    [watchlistItems],
  );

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
      const [
        cfgRes,
        briefRes,
        scansRes,
        cardsRes,
        pricesRes,
        mpRes,
        recRes,
        acadRes,
        wlRes,
        alertRes,
      ] = await Promise.all([
        fetchAppConfig(),
        fetchLatestBriefing(),
        fetchFundamentalScans(),
        fetchLatestInsightCards(),
        fetchSubscriptionPrices(),
        fetchModelPortfolios(),
        fetchRecommendations(),
        fetchAcademyData(),
        fetchWatchlist(),
        fetchAlerts(),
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
      setIsUserAuthenticated(Boolean(wlRes.isAuthenticated || hasUserAuthToken()));
      if (Array.isArray(wlRes.data) && (wlRes.isAuthenticated || wlRes.data.length > 0)) {
        setWatchlistItems((prev) => {
          if (wlRes.isAuthenticated) return wlRes.data;
          const map = new Map(prev.map((i) => [i.symbol, i]));
          for (const item of wlRes.data) {
            if (!map.has(item.symbol)) map.set(item.symbol, item);
          }
          return Array.from(map.values());
        });
      }
      if (Array.isArray(alertRes.data)) {
        setAlerts(alertRes.data);
      }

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

  const persistWatchlistState = useCallback((nextItems) => {
    try {
      window.localStorage.setItem(
        WATCHLIST_KEY,
        JSON.stringify(nextItems.map((i) => i.symbol)),
      );
      window.localStorage.setItem(WATCHLIST_META_KEY, JSON.stringify(nextItems));
    } catch {
      // ignore
    }
  }, []);

  const toggleWatchlist = useCallback(
    (symbol, meta = {}) => {
      const sym = String(symbol || '').trim().toUpperCase();
      if (!sym) return;
      let removed = false;
      let addedItem = null;

      setWatchlistItems((prev) => {
        const exists = prev.some((item) => item.symbol === sym);
        let next;
        if (exists) {
          removed = true;
          next = prev.filter((item) => item.symbol !== sym);
        } else {
          addedItem = normalizeWatchlistItem({
            symbol: sym,
            companyName: meta.companyName || sym,
            sector: meta.sector || null,
            scanOrigin: meta.scanOrigin || null,
            notes: meta.notes || '',
            exchange: meta.exchange || 'NSE',
            addedAt: new Date().toISOString().slice(0, 10),
          });
          next = addedItem ? [addedItem, ...prev] : prev;
        }
        persistWatchlistState(next);
        return next;
      });

      if (removed) {
        deleteWatchlistItem(sym);
      } else if (addedItem) {
        saveWatchlistItem(addedItem);
      }
    },
    [persistWatchlistState],
  );

  const upsertWatchlistItem = useCallback(
    async (itemInput) => {
      const norm = normalizeWatchlistItem(itemInput);
      if (!norm) return { ok: false };
      setWatchlistItems((prev) => {
        const existing = prev.find((x) => x.symbol === norm.symbol);
        const merged = existing
          ? {
              ...existing,
              ...norm,
              companyName:
                norm.companyName && norm.companyName !== norm.symbol
                  ? norm.companyName
                  : existing.companyName,
              sector: norm.sector ?? existing.sector,
              scanOrigin: norm.scanOrigin ?? existing.scanOrigin,
              notes: itemInput.notes !== undefined ? norm.notes : existing.notes,
            }
          : norm;
        const next = [merged, ...prev.filter((x) => x.symbol !== norm.symbol)];
        persistWatchlistState(next);
        return next;
      });
      return saveWatchlistItem(norm);
    },
    [persistWatchlistState],
  );

  const removeWatchlistItem = useCallback(
    async (symbol) => {
      const sym = String(symbol || '').trim().toUpperCase();
      if (!sym) return { ok: false };
      setWatchlistItems((prev) => {
        const next = prev.filter((x) => x.symbol !== sym);
        persistWatchlistState(next);
        return next;
      });
      return deleteWatchlistItem(sym);
    },
    [persistWatchlistState],
  );

  const addSmartAlert = useCallback(async (payload) => {
    const res = await createAlert(payload);
    if (res.ok && res.alert) {
      setAlerts((prev) => [res.alert, ...prev.filter((a) => a.id !== res.alert.id)]);
    }
    return res;
  }, []);

  const removeSmartAlert = useCallback(async (alertId) => {
    setAlerts((prev) => prev.filter((a) => a.id !== alertId));
    return deleteAlert(alertId);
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
      isUserAuthenticated,
      watchlist,
      watchlistItems,
      toggleWatchlist,
      upsertWatchlistItem,
      removeWatchlistItem,
      alerts,
      addSmartAlert,
      removeSmartAlert,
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
      isUserAuthenticated,
      watchlist,
      watchlistItems,
      toggleWatchlist,
      upsertWatchlistItem,
      removeWatchlistItem,
      alerts,
      addSmartAlert,
      removeSmartAlert,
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
