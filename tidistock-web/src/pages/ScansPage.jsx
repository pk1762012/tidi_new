import React, { useEffect, useMemo, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  AlertTriangle,
  ArrowUpDown,
  Bookmark,
  BookmarkCheck,
  Building2,
  CandlestickChart,
  ChevronDown,
  ChevronUp,
  Clock,
  Crown,
  Filter,
  Landmark,
  Layers,
  Lock,
  RefreshCw,
  RotateCcw,
  Save,
  Scale,
  Search,
  SearchCode,
  ShieldAlert,
  SlidersHorizontal,
  X,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import StockCompareModal from '../components/StockCompareModal';

export const DEFAULT_MAX_PE = 100;
export const DEFAULT_MIN_MCAP_CR = 0;
export const SCAN_PRESETS_STORAGE_KEY = 'tidi_scan_presets_v1';

export const MARKET_CAP_BUCKETS = [
  { id: 'ALL', label: 'All Caps' },
  { id: 'LARGE', label: 'Large Cap (₹20k+ Cr)' },
  { id: 'MID', label: 'Mid Cap (₹5k–20k Cr)' },
  { id: 'SMALL', label: 'Small Cap (<₹5k Cr)' },
];

export const SORT_OPTIONS = [
  { id: 'score', label: 'Scan Score' },
  { id: 'mcap_desc', label: 'Market Cap (High→Low)' },
  { id: 'pe_asc', label: 'Lowest P/E' },
  { id: 'pb_asc', label: 'Lowest P/B' },
  { id: 'eps_desc', label: 'Highest EPS' },
  { id: 'div_desc', label: 'Highest Div Yield' },
  { id: 'beta_asc', label: 'Lowest Beta' },
];

const FALLBACK_FILTER_DEFS = {
  maxPe: {
    key: 'maxPe',
    label: 'Max P/E',
    metric: 'peRatio',
    operator: 'lte',
    min: 5,
    max: 100,
    step: 1,
    unit: 'x',
    placeholder: 'Any',
  },
  maxPb: {
    key: 'maxPb',
    label: 'Max P/B',
    metric: 'pbRatio',
    operator: 'lte',
    min: 0.5,
    max: 25,
    step: 0.5,
    unit: 'x',
    placeholder: 'Any',
  },
  minEps: {
    key: 'minEps',
    label: 'Min EPS (₹)',
    metric: 'eps',
    operator: 'gte',
    min: 0,
    max: 500,
    step: 5,
    unit: '₹',
    placeholder: 'Any',
  },
  minMarketCap: {
    key: 'minMarketCap',
    label: 'Min M-Cap (₹ Cr)',
    metric: 'marketCapCr',
    operator: 'gte',
    min: 0,
    max: 200000,
    step: 500,
    unit: 'Cr',
    placeholder: '0+',
  },
  maxBeta: {
    key: 'maxBeta',
    label: 'Max Beta',
    metric: 'beta',
    operator: 'lte',
    min: 0.2,
    max: 2.5,
    step: 0.05,
    unit: '',
    placeholder: 'Any',
  },
  minBeta: {
    key: 'minBeta',
    label: 'Min Beta',
    metric: 'beta',
    operator: 'gte',
    min: 0,
    max: 2.5,
    step: 0.05,
    unit: '',
    placeholder: 'Any',
  },
  minDivYield: {
    key: 'minDivYield',
    label: 'Min Div Yield (%)',
    metric: 'dividendYieldPct',
    operator: 'gte',
    min: 0,
    max: 10,
    step: 0.25,
    unit: '%',
    placeholder: '0%',
  },
  minEarningsYield: {
    key: 'minEarningsYield',
    label: 'Min Earnings Yield (%)',
    metric: 'earningsYieldPct',
    operator: 'gte',
    min: 0,
    max: 25,
    step: 0.5,
    unit: '%',
    placeholder: '0%',
  },
};

/**
 * Resolve scan-specific numeric filter specs.
 * Prefers backend `scan.filterSpecs` when present, falling back to tailored
 * per-scan/per-category controls so every one of the 10 scans has rich controls.
 */
export function getScanFilterSpecs(scan) {
  if (Array.isArray(scan?.filterSpecs) && scan.filterSpecs.length > 0) {
    return scan.filterSpecs.map((spec, idx) => {
      const key = String(spec.key || spec.id || `spec_${idx}`);
      const fallback = FALLBACK_FILTER_DEFS[key] || {};
      return {
        key,
        label: String(spec.label || fallback.label || key),
        metric: spec.metric || fallback.metric || key,
        operator: spec.operator || fallback.operator || (key.startsWith('min') ? 'gte' : 'lte'),
        min: spec.min ?? fallback.min ?? 0,
        max: spec.max ?? fallback.max ?? 100,
        step: spec.step ?? fallback.step ?? 1,
        unit: spec.unit ?? fallback.unit ?? '',
        placeholder: spec.placeholder ?? fallback.placeholder ?? 'Any',
      };
    });
  }

  const slug = String(scan?.slug || scan?.id || '').toLowerCase();
  const category = String(scan?.category || '').toLowerCase();

  let keys = ['maxPe', 'maxPb', 'minEps', 'minMarketCap'];
  if (slug.includes('consistent_compounders') || category === 'quality') {
    keys = ['maxPe', 'maxBeta', 'minEps', 'minMarketCap'];
  } else if (
    slug.includes('reasonable_valuation') ||
    slug.includes('value') ||
    category === 'valuation'
  ) {
    keys = ['maxPe', 'maxPb', 'minEarningsYield', 'minMarketCap'];
  } else if (slug.includes('high_growth') || category === 'growth') {
    keys = ['maxPe', 'minEps', 'maxBeta', 'minMarketCap'];
  } else if (slug.includes('improving') || category === 'momentum') {
    keys = ['maxPe', 'maxPb', 'maxBeta', 'minEps'];
  } else if (
    slug.includes('cash_flow') ||
    slug.includes('dividend') ||
    category === 'cashflow' ||
    category === 'dividend'
  ) {
    keys = ['minDivYield', 'maxPe', 'minEps', 'minMarketCap'];
  } else if (slug.includes('red_flag') || category === 'risk') {
    keys = ['minBeta', 'maxPe', 'maxPb', 'minMarketCap'];
  } else if (slug.includes('debt') || slug.includes('capital_efficiency')) {
    keys = ['maxPe', 'maxPb', 'minEarningsYield', 'minEps'];
  }

  return keys.map((k) => FALLBACK_FILTER_DEFS[k]).filter(Boolean);
}

function getStockMetric(stock, metric) {
  const m = stock?.metrics || {};
  if (metric === 'earningsYieldPct') {
    if (m.earningsYieldPct !== null && m.earningsYieldPct !== undefined) {
      return Number(m.earningsYieldPct);
    }
    return m.peRatio && m.peRatio > 0 ? Math.round((100 / m.peRatio) * 100) / 100 : null;
  }
  const val = m[metric];
  return val === null || val === undefined || !Number.isFinite(Number(val)) ? null : Number(val);
}

/**
 * Pure filter + sort engine for live fundamental scan stocks.
 * Fully backward-compatible with `{ sectorFilter, maxPe, minMarketCap }` while
 * supporting search, specific sector, market-cap bucket, scan-specific numeric
 * filters, and multi-column sorting.
 */
export function filterScanStocks(
  stocks = [],
  {
    sectorFilter = 'ALL',
    sector = 'ALL',
    marketCapBucket = 'ALL',
    search = '',
    sortBy = 'score',
    maxPe = DEFAULT_MAX_PE,
    minMarketCap = DEFAULT_MIN_MCAP_CR,
    numericFilters = {},
    filterSpecs = [],
    maxPb,
    minEps,
    maxBeta,
    minBeta,
    minDivYield,
    minEarningsYield,
  } = {},
) {
  const query = String(search || '').trim().toLowerCase();

  // Combine shorthand numeric params with numericFilters map
  const combinedNumeric = { ...(numericFilters || {}) };
  if (maxPe !== undefined && maxPe !== null && maxPe !== '' && Number(maxPe) < DEFAULT_MAX_PE) {
    combinedNumeric.maxPe = Number(maxPe);
  }
  if (minMarketCap !== undefined && minMarketCap !== null && minMarketCap !== '' && Number(minMarketCap) > 0) {
    combinedNumeric.minMarketCap = Number(minMarketCap);
  }
  if (maxPb !== undefined && maxPb !== null && maxPb !== '') combinedNumeric.maxPb = Number(maxPb);
  if (minEps !== undefined && minEps !== null && minEps !== '') combinedNumeric.minEps = Number(minEps);
  if (maxBeta !== undefined && maxBeta !== null && maxBeta !== '') combinedNumeric.maxBeta = Number(maxBeta);
  if (minBeta !== undefined && minBeta !== null && minBeta !== '') combinedNumeric.minBeta = Number(minBeta);
  if (minDivYield !== undefined && minDivYield !== null && minDivYield !== '') {
    combinedNumeric.minDivYield = Number(minDivYield);
  }
  if (minEarningsYield !== undefined && minEarningsYield !== null && minEarningsYield !== '') {
    combinedNumeric.minEarningsYield = Number(minEarningsYield);
  }

  const specByKey = new Map();
  for (const def of Object.values(FALLBACK_FILTER_DEFS)) {
    specByKey.set(def.key, def);
  }
  for (const spec of filterSpecs || []) {
    if (spec?.key) specByKey.set(spec.key, spec);
  }

  const filtered = (Array.isArray(stocks) ? stocks : []).filter((stock) => {
    if (sectorFilter !== 'ALL' && stock.sectorGroup !== sectorFilter) {
      return false;
    }
    if (sector && sector !== 'ALL' && stock.sector !== sector) {
      return false;
    }

    if (query) {
      const hay = `${stock.displaySymbol || ''} ${stock.symbol || ''} ${stock.companyName || ''} ${stock.sector || ''} ${stock.industry || ''}`.toLowerCase();
      if (!hay.includes(query)) return false;
    }

    const mcap = getStockMetric(stock, 'marketCapCr');
    if (marketCapBucket === 'LARGE' && (mcap === null || mcap < 20000)) return false;
    if (marketCapBucket === 'MID' && (mcap === null || mcap < 5000 || mcap >= 20000)) return false;
    if (marketCapBucket === 'SMALL' && (mcap === null || mcap >= 5000)) return false;

    for (const [key, rawThreshold] of Object.entries(combinedNumeric)) {
      if (rawThreshold === '' || rawThreshold === null || rawThreshold === undefined) continue;
      const threshold = Number(rawThreshold);
      if (!Number.isFinite(threshold)) continue;

      const spec = specByKey.get(key);
      if (!spec) continue;
      const val = getStockMetric(stock, spec.metric);
      if (val === null) return false;
      if (spec.operator === 'lte' && val > threshold) return false;
      if (spec.operator === 'gte' && val < threshold) return false;
    }

    return true;
  });

  if (!sortBy || sortBy === 'score') {
    return filtered;
  }

  const numOrFallback = (val, asc) =>
    val === null || val === undefined || !Number.isFinite(val)
      ? asc
        ? Number.POSITIVE_INFINITY
        : Number.NEGATIVE_INFINITY
      : val;

  return [...filtered].sort((a, b) => {
    switch (sortBy) {
      case 'mcap_desc':
        return (
          numOrFallback(getStockMetric(b, 'marketCapCr'), false) -
          numOrFallback(getStockMetric(a, 'marketCapCr'), false)
        );
      case 'pe_asc': {
        const av = getStockMetric(a, 'peRatio');
        const bv = getStockMetric(b, 'peRatio');
        return (
          numOrFallback(av !== null && av > 0 ? av : null, true) -
          numOrFallback(bv !== null && bv > 0 ? bv : null, true)
        );
      }
      case 'pb_asc': {
        const av = getStockMetric(a, 'pbRatio');
        const bv = getStockMetric(b, 'pbRatio');
        return (
          numOrFallback(av !== null && av > 0 ? av : null, true) -
          numOrFallback(bv !== null && bv > 0 ? bv : null, true)
        );
      }
      case 'eps_desc':
        return (
          numOrFallback(getStockMetric(b, 'eps'), false) -
          numOrFallback(getStockMetric(a, 'eps'), false)
        );
      case 'div_desc':
        return (
          numOrFallback(getStockMetric(b, 'dividendYieldPct'), false) -
          numOrFallback(getStockMetric(a, 'dividendYieldPct'), false)
        );
      case 'beta_asc':
        return (
          numOrFallback(getStockMetric(a, 'beta'), true) -
          numOrFallback(getStockMetric(b, 'beta'), true)
        );
      default:
        return 0;
    }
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

function readPresets() {
  try {
    const raw = window.localStorage.getItem(SCAN_PRESETS_STORAGE_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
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
  const { lang, t } = useLanguage();
  const [searchParams, setSearchParams] = useSearchParams();

  const scans = scansData?.scans || [];
  const paramScan = searchParams.get('scan');

  const [activeScanKey, setActiveScanKey] = useState(paramScan || '');
  const [searchQuery, setSearchQuery] = useState('');
  const [sectorFilter, setSectorFilter] = useState('ALL');
  const [specificSector, setSpecificSector] = useState('ALL');
  const [marketCapBucket, setMarketCapBucket] = useState('ALL');
  const [sortBy, setSortBy] = useState('score');
  const [numericFilters, setNumericFilters] = useState({});
  const [appliedNotice, setAppliedNotice] = useState(false);

  const [expandedStock, setExpandedStock] = useState(null);
  const [compareSymbols, setCompareSymbols] = useState([]);
  const [compareOpen, setCompareOpen] = useState(false);

  const [presets, setPresets] = useState(() => readPresets());
  const [presetSavedFlash, setPresetSavedFlash] = useState(false);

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

  // Reset scan-specific filters when switching scans (unless loading a preset)
  const [skipNextReset, setSkipNextReset] = useState(false);
  useEffect(() => {
    if (skipNextReset) {
      setSkipNextReset(false);
      return;
    }
    setNumericFilters({});
    setSpecificSector('ALL');
    setExpandedStock(null);
  }, [activeScan?.id]);

  const handleSelectScan = (scan) => {
    const key = scan.slug || scan.id;
    setActiveScanKey(key);
    setSearchParams({ scan: key });
  };

  const resetFilters = () => {
    setSearchQuery('');
    setSectorFilter('ALL');
    setSpecificSector('ALL');
    setMarketCapBucket('ALL');
    setSortBy('score');
    setNumericFilters({});
  };

  const isLockedScan = Boolean(activeScan && (activeScan.locked || (!activeScan.isFree && !isPro)));

  const activeFilterSpecs = useMemo(() => getScanFilterSpecs(activeScan), [activeScan]);

  const availableSectors = useMemo(() => {
    if (!activeScan) return [];
    if (Array.isArray(activeScan.availableSectors) && activeScan.availableSectors.length > 0) {
      return activeScan.availableSectors;
    }
    return Array.from(
      new Set((activeScan.stocks || []).map((st) => st.sector).filter(Boolean)),
    ).sort((a, b) => a.localeCompare(b));
  }, [activeScan]);

  const activeFilterCount = useMemo(() => {
    let count = 0;
    if (searchQuery.trim()) count += 1;
    if (sectorFilter !== 'ALL') count += 1;
    if (specificSector !== 'ALL') count += 1;
    if (marketCapBucket !== 'ALL') count += 1;
    if (sortBy !== 'score') count += 1;
    for (const val of Object.values(numericFilters)) {
      if (val !== '' && val !== null && val !== undefined) count += 1;
    }
    return count;
  }, [searchQuery, sectorFilter, specificSector, marketCapBucket, sortBy, numericFilters]);

  const filteredStocks = useMemo(() => {
    if (!activeScan || isLockedScan) return [];
    return filterScanStocks(activeScan.stocks, {
      sectorFilter,
      sector: specificSector,
      marketCapBucket,
      search: searchQuery,
      sortBy,
      numericFilters,
      filterSpecs: activeFilterSpecs,
    });
  }, [
    activeScan,
    isLockedScan,
    sectorFilter,
    specificSector,
    marketCapBucket,
    searchQuery,
    sortBy,
    numericFilters,
    activeFilterSpecs,
  ]);

  // Build map of all unlocked stocks across loaded scans so 3-stock compare works seamlessly
  const unlockedStockBySymbol = useMemo(() => {
    const map = new Map();
    for (const scan of scans) {
      for (const st of scan.stocks || []) {
        const sym = st.displaySymbol || st.symbol;
        if (!map.has(sym)) map.set(sym, st);
      }
    }
    return map;
  }, [scans]);

  const compareStocks = useMemo(
    () => compareSymbols.map((sym) => unlockedStockBySymbol.get(sym)).filter(Boolean),
    [compareSymbols, unlockedStockBySymbol],
  );

  const toggleCompareSymbol = (displaySym) => {
    setCompareSymbols((prev) => {
      if (prev.includes(displaySym)) {
        return prev.filter((s) => s !== displaySym);
      }
      if (prev.length >= 3) return prev;
      return [...prev, displaySym];
    });
  };

  const handleSavePreset = () => {
    if (!activeScan) return;
    const summaryBits = [];
    if (sectorFilter !== 'ALL') summaryBits.push(sectorFilter === 'BANK_NBFC_INSURER' ? 'BFSI' : 'Non-Fin');
    if (specificSector !== 'ALL') summaryBits.push(specificSector);
    if (marketCapBucket !== 'ALL') summaryBits.push(marketCapBucket);
    for (const [k, v] of Object.entries(numericFilters)) {
      if (v !== '' && v !== null && v !== undefined) summaryBits.push(`${k}:${v}`);
    }
    const label = `${activeScan.name}${summaryBits.length ? ` (${summaryBits.slice(0, 2).join(', ')})` : ''}`;

    const nextPreset = {
      id: `preset-${Date.now()}`,
      label,
      scanSlug: activeScan.slug || activeScan.id,
      filters: {
        searchQuery,
        sectorFilter,
        specificSector,
        marketCapBucket,
        sortBy,
        numericFilters,
      },
    };
    const nextList = [nextPreset, ...presets].slice(0, 6);
    setPresets(nextList);
    try {
      window.localStorage.setItem(SCAN_PRESETS_STORAGE_KEY, JSON.stringify(nextList));
    } catch {
      // ignore
    }
    setPresetSavedFlash(true);
    setTimeout(() => setPresetSavedFlash(false), 1800);
  };

  const handleApplyPreset = (preset) => {
    setSkipNextReset(true);
    setActiveScanKey(preset.scanSlug);
    setSearchParams({ scan: preset.scanSlug });
    const f = preset.filters || {};
    setSearchQuery(f.searchQuery || '');
    setSectorFilter(f.sectorFilter || 'ALL');
    setSpecificSector(f.specificSector || 'ALL');
    setMarketCapBucket(f.marketCapBucket || 'ALL');
    setSortBy(f.sortBy || 'score');
    setNumericFilters(f.numericFilters || {});
  };

  const handleDeletePreset = (presetId) => {
    const nextList = presets.filter((p) => p.id !== presetId);
    setPresets(nextList);
    try {
      window.localStorage.setItem(SCAN_PRESETS_STORAGE_KEY, JSON.stringify(nextList));
    } catch {
      // ignore
    }
  };

  const handleApplyFiltersClick = () => {
    setAppliedNotice(true);
    setTimeout(() => setAppliedNotice(false), 1400);
  };

  const scanDisplayName = (scan) =>
    lang === 'kn' && scan.nameKn ? scan.nameKn : scan.name;
  const scanDisplayDesc = (scan) =>
    lang === 'kn' && scan.descriptionKn ? scan.descriptionKn : scan.description;

  return (
    <div className="mx-auto max-w-7xl space-y-6 px-4 py-8 pb-24 sm:px-6 lg:px-8">
      {/* Page Header */}
      <div className="flex flex-col gap-4 lg:flex-row lg:items-end lg:justify-between">
        <div className="max-w-3xl">
          <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
            <span>
              {scans.length || 10} Live Fundamental Frameworks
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

        {/* 3-Pill Sector Group Filter: All | Non-Financial | Banks / NBFCs / Insurers */}
        <div
          role="group"
          aria-label="Sector group filter"
          className="inline-flex flex-wrap rounded-2xl border border-slate-200 bg-white p-1 shadow-sm self-start"
        >
          <button
            type="button"
            onClick={() => setSectorFilter('ALL')}
            className={`inline-flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-bold whitespace-nowrap transition ${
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
            className={`inline-flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-bold whitespace-nowrap transition ${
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
            className={`inline-flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-bold whitespace-nowrap transition ${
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
            Evaluating all 10 live Fundamental Scans…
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
          {/* All 10 Live Fundamental Scan Selector Grid (2 crisp rows of 5 on desktop) */}
          <div
            data-testid="scan-tabs-grid"
            className="grid grid-cols-1 gap-2.5 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-5"
          >
            {scans.map((scan) => {
              const selected = scan.id === activeScan?.id;
              const locked = Boolean(scan.locked || (!scan.isFree && !isPro));
              const warning = scan.category === 'risk';
              const matchLabel =
                scan.totalMatches > 0
                  ? `${scan.totalMatches} matches`
                  : `${scan.stocks.length} stocks`;

              return (
                <button
                  key={scan.id}
                  type="button"
                  data-testid={`scan-tab-${scan.slug || scan.id}`}
                  onClick={() => handleSelectScan(scan)}
                  className={`flex flex-col justify-between rounded-2xl border p-3.5 text-left transition-all ${
                    selected
                      ? 'border-navy-900 bg-navy-900 text-white shadow-elevated'
                      : 'border-slate-200 bg-white text-navy-900 hover:border-slate-300'
                  }`}
                >
                  <div>
                    <div className="flex items-center justify-between gap-1.5">
                      <span
                        className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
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
                        {warning && <ShieldAlert className="h-2.5 w-2.5" />}
                        {locked && <Lock className="h-2.5 w-2.5" />}
                        <span>{scan.isFree ? t.scans.freeBadge : t.scans.proBadge}</span>
                      </span>
                      <span
                        className={`font-mono text-[11px] tabular-nums ${
                          selected ? 'text-slate-300' : 'text-slate-500'
                        }`}
                      >
                        {matchLabel}
                      </span>
                    </div>
                    <h2 className="mt-2 text-sm font-extrabold leading-snug">
                      {scanDisplayName(scan)}
                    </h2>
                  </div>
                  <p
                    className={`mt-1 text-[11px] leading-relaxed line-clamp-2 ${
                      selected ? 'text-slate-300' : 'text-slate-600'
                    }`}
                  >
                    {scanDisplayDesc(scan)}
                  </p>
                </button>
              );
            })}
          </div>

          {/* Active Scan Detail Panel + Rich Per-Scan Filter Toolbar */}
          {activeScan && (
            <section className="surface-card overflow-hidden">
              <div className="border-b border-slate-200 bg-slate-50/80 p-5 sm:p-6 space-y-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div className="space-y-1.5 max-w-3xl">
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

                {/* Rich Per-Scan Filter Toolbar (for unlocked scans) */}
                {!isLockedScan && (
                  <div
                    data-testid="scan-filter-toolbar"
                    className="rounded-2xl border border-slate-200 bg-white p-4 space-y-4"
                  >
                    {/* Toolbar Header + Active Filter Count + Actions */}
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div className="flex items-center gap-2">
                        <SlidersHorizontal className="h-4 w-4 text-trust-600" />
                        <span className="text-xs font-extrabold uppercase tracking-wider text-navy-900">
                          Scan Filters ({filteredStocks.length} shown)
                        </span>
                        {activeFilterCount > 0 && (
                          <span
                            data-testid="active-filter-count"
                            className="inline-flex items-center gap-1 rounded-full bg-trust-600 px-2 py-0.5 font-mono text-[10px] font-bold text-white"
                          >
                            <Filter className="h-2.5 w-2.5" />
                            <span>{activeFilterCount} active</span>
                          </span>
                        )}
                      </div>

                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          type="button"
                          onClick={handleSavePreset}
                          className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-50 px-2.5 py-1.5 text-[11px] font-bold text-navy-900 hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                        >
                          <Save className="h-3 w-3" />
                          <span>{presetSavedFlash ? 'Preset Saved!' : 'Save Scan Preset'}</span>
                        </button>
                        <button
                          type="button"
                          onClick={handleApplyFiltersClick}
                          className="inline-flex items-center gap-1 rounded-lg bg-navy-900 px-3 py-1.5 text-[11px] font-bold text-white hover:bg-navy-800"
                        >
                          <span>{appliedNotice ? 'Applied ✓' : 'Apply Filters'}</span>
                        </button>
                        {activeFilterCount > 0 && (
                          <button
                            type="button"
                            onClick={resetFilters}
                            className="inline-flex items-center gap-1 rounded-lg border border-slate-200 px-2.5 py-1.5 text-[11px] font-bold text-slate-600 hover:bg-slate-50 hover:text-navy-900"
                          >
                            <RotateCcw className="h-3 w-3" />
                            <span>Reset Filters</span>
                          </button>
                        )}
                      </div>
                    </div>

                    {/* Row 1: Instant Search + Specific Sector Dropdown + Sort Dropdown */}
                    <div className="grid grid-cols-1 gap-3 md:grid-cols-12">
                      <div className="relative md:col-span-5">
                        <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
                        <input
                          type="search"
                          aria-label="Search scan stocks"
                          value={searchQuery}
                          onChange={(e) => setSearchQuery(e.target.value)}
                          placeholder="Search symbol, company name, or industry…"
                          className="w-full rounded-xl border border-slate-200 bg-slate-50/70 py-2 pl-9 pr-3 text-xs font-medium text-navy-900 placeholder:text-slate-400 focus:border-trust-600 focus:bg-white focus:outline-none focus:ring-2 focus:ring-trust-600/15"
                        />
                      </div>

                      <div className="md:col-span-4">
                        <select
                          aria-label="Filter by specific sector"
                          value={specificSector}
                          onChange={(e) => setSpecificSector(e.target.value)}
                          className="w-full rounded-xl border border-slate-200 bg-slate-50/70 px-3 py-2 text-xs font-semibold text-navy-900 focus:border-trust-600 focus:bg-white focus:outline-none"
                        >
                          <option value="ALL">All Sectors ({availableSectors.length})</option>
                          {availableSectors.map((sec) => (
                            <option key={sec} value={sec}>
                              {sec}
                            </option>
                          ))}
                        </select>
                      </div>

                      <div className="relative md:col-span-3">
                        <ArrowUpDown className="pointer-events-none absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
                        <select
                          aria-label="Sort scan stocks"
                          value={sortBy}
                          onChange={(e) => setSortBy(e.target.value)}
                          className="w-full rounded-xl border border-slate-200 bg-slate-50/70 py-2 pl-8 pr-3 text-xs font-semibold text-navy-900 focus:border-trust-600 focus:bg-white focus:outline-none"
                        >
                          {SORT_OPTIONS.map((opt) => (
                            <option key={opt.id} value={opt.id}>
                              Sort: {opt.label}
                            </option>
                          ))}
                        </select>
                      </div>
                    </div>

                    {/* Row 2: Market Cap Bucket Chips */}
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-[11px] font-bold uppercase tracking-wider text-slate-500">
                        Market Cap:
                      </span>
                      {MARKET_CAP_BUCKETS.map((bucket) => (
                        <button
                          key={bucket.id}
                          type="button"
                          onClick={() => setMarketCapBucket(bucket.id)}
                          className={`rounded-full px-3 py-1 text-xs font-bold transition ${
                            marketCapBucket === bucket.id
                              ? 'bg-navy-900 text-white shadow-sm'
                              : 'border border-slate-200 bg-slate-50 text-slate-600 hover:border-slate-300 hover:text-navy-900'
                          }`}
                        >
                          {bucket.label}
                        </button>
                      ))}
                    </div>

                    {/* Row 3: Scan-Specific Numeric Filter Controls */}
                    <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                      {activeFilterSpecs.map((spec) => {
                        const inputId = `scan-filter-${spec.key}`;
                        const value = numericFilters[spec.key] ?? '';
                        return (
                          <div
                            key={spec.key}
                            className="rounded-xl border border-slate-200 bg-slate-50/60 px-3 py-2"
                          >
                            <div className="flex items-center justify-between gap-1 text-[11px] font-bold text-slate-600 mb-1">
                              <label htmlFor={inputId} className="truncate">
                                {spec.label}
                              </label>
                              {value !== '' && (
                                <button
                                  type="button"
                                  onClick={() =>
                                    setNumericFilters((prev) => {
                                      const next = { ...prev };
                                      delete next[spec.key];
                                      return next;
                                    })
                                  }
                                  className="text-[10px] text-slate-400 hover:text-red-600"
                                >
                                  Clear
                                </button>
                              )}
                            </div>
                            <div className="flex items-center gap-1.5">
                              <input
                                id={inputId}
                                type="number"
                                min={spec.min}
                                max={spec.max}
                                step={spec.step}
                                value={value}
                                placeholder={spec.placeholder}
                                onChange={(e) => {
                                  const raw = e.target.value;
                                  setNumericFilters((prev) => {
                                    const next = { ...prev };
                                    if (raw === '') {
                                      delete next[spec.key];
                                    } else {
                                      next[spec.key] = raw;
                                    }
                                    return next;
                                  });
                                }}
                                className="w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1 font-mono text-xs font-bold text-navy-900 tabular-nums focus:border-trust-600 focus:outline-none"
                              />
                              {spec.unit && (
                                <span className="shrink-0 font-mono text-[11px] font-semibold text-slate-400">
                                  {spec.unit}
                                </span>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    {/* Saved Presets Strip */}
                    {presets.length > 0 && (
                      <div className="flex flex-wrap items-center gap-2 border-t border-slate-100 pt-3">
                        <span className="text-[11px] font-bold uppercase tracking-wider text-slate-500">
                          Saved Presets:
                        </span>
                        {presets.map((preset) => (
                          <div
                            key={preset.id}
                            className="inline-flex items-center gap-1 rounded-full border border-trust-500/30 bg-trust-50/70 pl-3 pr-1.5 py-1 text-[11px] font-bold text-trust-800"
                          >
                            <button
                              type="button"
                              onClick={() => handleApplyPreset(preset)}
                              className="hover:underline"
                            >
                              {preset.label}
                            </button>
                            <button
                              type="button"
                              onClick={() => handleDeletePreset(preset.id)}
                              aria-label={`Delete preset ${preset.label}`}
                              className="rounded-full p-0.5 text-trust-700 hover:bg-trust-200/70"
                            >
                              <X className="h-3 w-3" />
                            </button>
                          </div>
                        ))}
                      </div>
                    )}
                  </div>
                )}
              </div>

              {/* Locked Pro Scan Paywall vs 100% Column-Aligned Unlocked Stock Screener */}
              {isLockedScan ? (
                <div className="relative p-6 sm:p-8" data-testid="scan-locked-panel">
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
                          <span className="font-mono text-slate-500">
                            {item.hint || 'Pro Scan Match'}
                          </span>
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
                      to unlock all 10 live scans,{' '}
                      <strong>{activeScan.totalMatches || activeScan.teaserCount || ''}</strong>{' '}
                      qualifying companies here, side-by-side comparison, and interactive XBRL
                      charts.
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
                <div>
                  {/* Desktop Fixed-Column Screener Header Bar */}
                  <div
                    data-testid="screener-header-row"
                    className="hidden lg:grid lg:grid-cols-[minmax(230px,2.2fr)_72px_68px_84px_112px_64px_82px_228px] lg:items-center lg:gap-2 border-b border-slate-200 bg-slate-100/90 px-5 py-2.5 text-[11px] font-extrabold uppercase tracking-wider text-slate-500"
                  >
                    <div className="pl-6">Stock</div>
                    <div className="text-right">P/E</div>
                    <div className="text-right">P/B</div>
                    <div className="text-right">EPS</div>
                    <div className="text-right">M-Cap</div>
                    <div className="text-right">Beta</div>
                    <div className="text-right">Div Yield</div>
                    <div className="text-right">Actions</div>
                  </div>

                  <div className="divide-y divide-slate-200">
                    {filteredStocks.length === 0 ? (
                      <div className="p-8 text-center space-y-3">
                        <p className="text-sm text-slate-600">
                          No qualifying stocks match the current filter combination.
                        </p>
                        {activeFilterCount > 0 && (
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
                        const isCompared = compareSymbols.includes(displaySym);
                        const compareDisabled = !isCompared && compareSymbols.length >= 3;
                        const isBfsi = stock.sectorGroup === 'BANK_NBFC_INSURER';
                        const m = stock.metrics || {};

                        return (
                          <div
                            key={stock.symbol}
                            data-testid={`scan-stock-row-${displaySym}`}
                            className={`px-4 py-3.5 sm:px-5 transition-colors ${
                              isCompared ? 'bg-trust-50/35' : 'hover:bg-slate-50/70'
                            }`}
                          >
                            {/* Single-DOM Responsive Row: Uniform Mobile Card -> Fixed 8-Col Desktop Screener Row */}
                            <div className="grid grid-cols-1 gap-3 lg:grid-cols-[minmax(230px,2.2fr)_72px_68px_84px_112px_64px_82px_228px] lg:items-center lg:gap-2">
                              {/* Column 1: Compare Checkbox + Exact 2-Line Stock Identity */}
                              <div className="flex items-center gap-2.5 min-w-0">
                                <input
                                  type="checkbox"
                                  checked={isCompared}
                                  disabled={compareDisabled}
                                  onChange={() => toggleCompareSymbol(displaySym)}
                                  aria-label={`Compare ${displaySym}`}
                                  title={
                                    compareDisabled
                                      ? 'Maximum 3 stocks can be compared at once'
                                      : `Add ${displaySym} to side-by-side comparison`
                                  }
                                  className="h-4 w-4 shrink-0 rounded border-slate-300 text-trust-600 focus:ring-trust-600 disabled:opacity-40 cursor-pointer"
                                />
                                <div className="min-w-0 flex-1">
                                  <div className="flex items-center gap-1.5 min-w-0">
                                    <span className="font-mono text-sm font-extrabold text-navy-900 whitespace-nowrap">
                                      {displaySym}
                                    </span>
                                    <span
                                      className={`shrink-0 rounded-full px-2 py-0.5 text-[10px] font-extrabold uppercase tracking-wide whitespace-nowrap ${
                                        isBfsi
                                          ? 'bg-amber-100 text-amber-800 border border-amber-200'
                                          : 'bg-slate-100 text-slate-700 border border-slate-200'
                                      }`}
                                    >
                                      {isBfsi ? 'BFSI' : 'Corp'}
                                    </span>
                                  </div>
                                  <p className="truncate text-xs text-slate-500">
                                    <span className="font-medium text-slate-700">
                                      {stock.companyName}
                                    </span>
                                    {stock.sector ? ` · ${stock.sector}` : ''}
                                  </p>
                                </div>
                              </div>

                              {/* Columns 2–7: Mobile 3x2 Uniform Tile Grid -> Desktop Fixed Right-Aligned Columns via lg:contents */}
                              <div className="grid grid-cols-3 gap-2 lg:contents">
                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    P/E
                                  </span>
                                  <span className="block font-mono text-xs font-bold text-navy-900 tabular-nums whitespace-nowrap">
                                    {fmtNum(m.peRatio, 1, 'x')}
                                  </span>
                                </div>

                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    P/B
                                  </span>
                                  <span className="block font-mono text-xs font-bold text-navy-900 tabular-nums whitespace-nowrap">
                                    {fmtNum(m.pbRatio, 2, 'x')}
                                  </span>
                                </div>

                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    EPS
                                  </span>
                                  <span className="block font-mono text-xs font-bold text-trust-700 tabular-nums whitespace-nowrap">
                                    {fmtInrNum(m.eps, 2)}
                                  </span>
                                </div>

                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    M-Cap
                                  </span>
                                  <span className="block font-mono text-xs font-semibold text-slate-700 tabular-nums whitespace-nowrap">
                                    {fmtMcapCr(m.marketCapCr)}
                                  </span>
                                </div>

                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    Beta
                                  </span>
                                  <span className="block font-mono text-xs font-semibold text-slate-700 tabular-nums whitespace-nowrap">
                                    {fmtNum(m.beta, 2)}
                                  </span>
                                </div>

                                <div className="rounded-lg bg-slate-50 px-2.5 py-1.5 lg:rounded-none lg:bg-transparent lg:p-0 lg:text-right">
                                  <span className="block text-[10px] font-semibold uppercase text-slate-400 lg:hidden">
                                    Div Yield
                                  </span>
                                  <span className="block font-mono text-xs font-semibold text-slate-700 tabular-nums whitespace-nowrap">
                                    {fmtNum(m.dividendYieldPct, 2, '%')}
                                  </span>
                                </div>
                              </div>

                              {/* Column 8: Fixed Single-Line Actions on Desktop / Uniform 3-Col Row on Mobile */}
                              <div className="grid grid-cols-3 gap-1.5 lg:flex lg:items-center lg:justify-end lg:gap-1.5 lg:whitespace-nowrap shrink-0">
                                <button
                                  type="button"
                                  onClick={() =>
                                    openStockChart({
                                      symbol: displaySym,
                                      exchange: 'NSE',
                                    })
                                  }
                                  aria-label={`View chart for ${displaySym}`}
                                  title={`View ${displaySym} chart & XBRL fundamentals`}
                                  className="inline-flex items-center justify-center gap-1 rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-xs font-bold text-navy-900 whitespace-nowrap transition hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                                >
                                  <CandlestickChart className="h-3.5 w-3.5 text-trust-600 shrink-0" />
                                  <span>Chart</span>
                                </button>

                                <button
                                  type="button"
                                  onClick={() =>
                                    toggleWatchlist(displaySym, {
                                      companyName: stock.companyName,
                                      sector: stock.sector,
                                      scanOrigin: activeScan?.name,
                                    })
                                  }
                                  aria-label={
                                    saved
                                      ? `Remove ${displaySym} from watchlist`
                                      : `Save ${displaySym} to watchlist`
                                  }
                                  title={saved ? 'Remove from Watchlist' : 'Add to Watchlist'}
                                  className={`inline-flex items-center justify-center gap-1 rounded-lg border px-2.5 py-1.5 text-xs font-bold whitespace-nowrap transition ${
                                    saved
                                      ? 'border-trust-600 bg-trust-50 text-trust-700'
                                      : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                                  }`}
                                >
                                  {saved ? (
                                    <BookmarkCheck className="h-3.5 w-3.5 shrink-0" />
                                  ) : (
                                    <Bookmark className="h-3.5 w-3.5 shrink-0" />
                                  )}
                                  <span className="lg:hidden">
                                    {saved ? t.scans.watchlistAdded : t.scans.watchlistAdd}
                                  </span>
                                </button>

                                <button
                                  type="button"
                                  aria-expanded={isExpanded}
                                  onClick={() =>
                                    setExpandedStock((prev) =>
                                      prev === displaySym ? null : displaySym,
                                    )
                                  }
                                  className="inline-flex items-center justify-center gap-1 rounded-lg bg-slate-100 px-2.5 py-1.5 text-xs font-bold text-navy-900 whitespace-nowrap hover:bg-slate-200"
                                >
                                  <span>Why</span>
                                  {isExpanded ? (
                                    <ChevronUp className="h-3.5 w-3.5 shrink-0" />
                                  ) : (
                                    <ChevronDown className="h-3.5 w-3.5 shrink-0" />
                                  )}
                                </button>
                              </div>
                            </div>

                            {/* Full-Width Expandable Detail Drawer Underneath Row */}
                            {isExpanded && (
                              <div className="mt-4 grid grid-cols-1 gap-4 rounded-2xl border border-slate-200 bg-slate-50 p-4 lg:grid-cols-12">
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
                                    <span>
                                      Earnings Yield:{' '}
                                      <strong className="font-mono text-navy-900">
                                        {fmtNum(getStockMetric(stock, 'earningsYieldPct'), 2, '%')}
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
                </div>
              )}
            </section>
          )}
        </>
      )}

      {/* Sticky Bottom 3-Stock Comparison Bar */}
      {compareStocks.length > 0 && (
        <div
          data-testid="sticky-compare-bar"
          className="fixed bottom-4 left-1/2 z-40 w-[calc(100%-2rem)] max-w-2xl -translate-x-1/2 rounded-2xl border border-navy-800 bg-navy-900/95 px-4 py-3 text-white shadow-2xl backdrop-blur-md"
        >
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1.5 text-xs font-bold text-emerald-300">
                <Scale className="h-4 w-4" />
                <span>Compare ({compareStocks.length}/3):</span>
              </span>
              {compareStocks.map((st) => {
                const sym = st.displaySymbol || st.symbol;
                return (
                  <span
                    key={sym}
                    className="inline-flex items-center gap-1 rounded-full bg-white/10 px-2.5 py-0.5 font-mono text-xs font-bold"
                  >
                    <span>{sym}</span>
                    <button
                      type="button"
                      onClick={() => toggleCompareSymbol(sym)}
                      aria-label={`Remove ${sym}`}
                      className="text-slate-300 hover:text-white"
                    >
                      <X className="h-3 w-3" />
                    </button>
                  </span>
                );
              })}
            </div>

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setCompareSymbols([])}
                className="rounded-lg px-2.5 py-1.5 text-xs font-semibold text-slate-300 hover:bg-white/10 hover:text-white"
              >
                Clear
              </button>
              <button
                type="button"
                onClick={() => setCompareOpen(true)}
                className="inline-flex items-center gap-1.5 rounded-xl bg-trust-500 px-4 py-2 text-xs font-extrabold text-navy-950 shadow-sm hover:bg-emerald-400"
              >
                <span>Compare {compareStocks.length}/3 Stocks →</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Side-by-Side 3-Stock Comparison Modal */}
      <StockCompareModal
        open={compareOpen}
        stocks={compareStocks}
        onClose={() => setCompareOpen(false)}
        onRemove={(sym) => {
          setCompareSymbols((prev) => {
            const next = prev.filter((s) => s !== sym);
            if (next.length === 0) setCompareOpen(false);
            return next;
          });
        }}
      />
    </div>
  );
}
