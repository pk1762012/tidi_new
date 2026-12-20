import React, { act } from 'react';
import { createRoot } from 'react-dom/client';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  fetchAcademyData,
  fetchFundamentalScans,
  fetchModelPortfolios,
  fetchRecommendations,
  isPortfolioUnlocked,
  isRecommendationLocked,
  normalizeAcademyCatalogResponse,
  normalizeFundamentalScansResponse,
  normalizeModelPortfoliosResponse,
  normalizeRecommendationsResponse,
} from '../lib/api';
import { AppProvider } from '../context/AppContext';
import { AudioProvider } from '../context/AudioContext';
import { LanguageProvider } from '../context/LanguageContext';
import ScansPage, { filterScanStocks } from '../pages/ScansPage';
import PortfoliosPage from '../pages/PortfoliosPage';
import RecommendationsPage from '../pages/RecommendationsPage';
import AcademyPage from '../pages/AcademyPage';
import HomePage from '../pages/HomePage';

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

function make25LiveStocks() {
  return Array.from({ length: 25 }, (_, i) => {
    const isBfsi = i % 3 === 0;
    const sym = `STOCK${String(i + 1).padStart(2, '0')}`;
    return {
      symbol: `${sym}.NS`,
      displaySymbol: sym,
      companyName: `Sample Live Corp ${i + 1}`,
      sector: isBfsi ? 'Financial Services' : 'Industrials',
      industry: isBfsi ? 'Banks - Private' : 'Capital Goods',
      sectorGroup: isBfsi ? 'BANK_NBFC_INSURER' : 'NON_FINANCIAL',
      metrics: {
        peRatio: 14 + i * 1.5,
        pbRatio: 1.8 + (i % 5) * 0.4,
        eps: 25 + i * 2,
        beta: 0.85 + (i % 4) * 0.08,
        dividendYieldPct: 1.1 + (i % 3) * 0.3,
        marketCapCr: 8000 + i * 3500,
        yearHigh: 1200 + i * 20,
        yearLow: 800 + i * 10,
      },
      whyQualified: ['Positive trailing EPS', 'Disciplined valuation within scan bounds'],
      risks: ['Cyclical margin sensitivity'],
      dataDate: '2026-12-20',
      score: 90 - i,
    };
  });
}

const LIVE_SCANS_API_RESPONSE = {
  status: true,
  data: {
    dataStatus: 'ok',
    totalUniverseEvaluated: 500,
    isPro: false,
    freeScanCount: 2,
    proScanCount: 4,
    dataDate: '2026-12-20',
    noAutoBuyDisclaimer:
      'Educational research screener only — not automated buy/sell advice.',
    scans: [
      {
        id: 'scan_consistent_compounders',
        slug: 'consistent_compounders',
        name: 'Consistent Compounders',
        nameKn: 'ನಿರಂತರ ಬೆಳವಣಿಗೆ ಕಂಪನಿಗಳು',
        description: 'Established businesses with positive earnings and disciplined volatility.',
        descriptionKn: 'ಸ್ಥಿರ ಲಾಭ ಮತ್ತು ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನ.',
        category: 'quality',
        isFree: true,
        locked: false,
        supportsFinancialCriteria: true,
        criteriaSummary: {
          nonFinancial: ['Positive trailing EPS', 'Trailing P/E between 5x and 55x'],
          bankNbfcInsurer: ['P/B between 0.7x and 4.5x'],
        },
        totalMatches: 84,
        teaserCount: 25,
        stocks: make25LiveStocks(),
        blurredPreview: [],
      },
      {
        id: 'scan_quality_at_reasonable_valuation',
        slug: 'quality_at_reasonable_valuation',
        name: 'Quality at Reasonable Valuation',
        nameKn: 'ಸಮಂಜಸ ಬೆಲೆಯಲ್ಲಿ ಗುಣಮಟ್ಟದ ಷೇರುಗಳು',
        description: 'Profitable companies near sector medians.',
        descriptionKn: 'ವಲಯದ ಸರಾಸರಿಗಿಂತ ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನ.',
        category: 'valuation',
        isFree: true,
        locked: false,
        supportsFinancialCriteria: true,
        criteriaSummary: {
          nonFinancial: ['Trailing P/E <= 30x'],
          bankNbfcInsurer: ['P/B <= 2.8x'],
        },
        totalMatches: 62,
        teaserCount: 25,
        stocks: make25LiveStocks(),
        blurredPreview: [],
      },
      {
        id: 'scan_high_growth_companies',
        slug: 'high_growth_companies',
        name: 'High-Growth Companies',
        nameKn: 'ವೇಗದ ಬೆಳವಣಿಗೆಯ ಕಂಪನಿಗಳು',
        description: 'Fast-scaling leaders.',
        descriptionKn: 'ವೇಗದ ಬೆಳವಣಿಗೆ.',
        category: 'growth',
        isFree: false,
        locked: true,
        supportsFinancialCriteria: true,
        criteriaSummary: {
          nonFinancial: ['Revenue/profit growth >= 15%'],
          bankNbfcInsurer: ['P/B 1.8x–6.0x'],
        },
        totalMatches: 97,
        teaserCount: 97,
        stocks: [],
        blurredPreview: [
          { rank: 1, maskedSymbol: 'A***Z', sector: 'Technology', sectorGroup: 'NON_FINANCIAL', hint: 'Pro match' },
        ],
      },
    ],
  },
};

const LIVE_PORTFOLIOS_LOCKED_RESPONSE = {
  portfolios: [
    {
      id: 'mp-bluechip',
      slug: 'bluechip-fund',
      name: 'Bluechip Fund',
      description: 'Large-cap core leaders across Indian equities.',
      riskProfile: 'Moderate',
      rebalanceFrequency: 'Quarterly',
      minInvestment: 50000,
      onetimeOptions: [
        { label: '6 Months', amount: 2999 },
        { label: '12 Months', amount: 4999 },
      ],
      isLocked: true,
      isSubscribed: false,
      constituents: [],
    },
    {
      id: 'mp-multicap',
      slug: 'multicap-fund',
      name: 'Multicap Fund',
      description: 'Flexi-cap growth across large, mid, and small caps.',
      riskProfile: 'Moderate-High',
      rebalanceFrequency: 'Quarterly',
      minInvestment: 75000,
      onetimeOptions: [{ label: '12 Months', amount: 5999 }],
      isLocked: true,
      isSubscribed: false,
      constituents: [],
    },
    {
      id: 'mp-smallcap',
      slug: 'smallcap-booster',
      name: 'Smallcap Booster',
      description: 'High-conviction emerging small-cap opportunities.',
      riskProfile: 'High',
      rebalanceFrequency: 'Monthly',
      minInvestment: 100000,
      onetimeOptions: [{ label: '12 Months', amount: 7999 }],
      isLocked: true,
      isSubscribed: false,
      constituents: [],
    },
  ],
  isPro: false,
};

const LIVE_RECOMMENDATIONS_LOCKED_RESPONSE = {
  recommendations: Array.from({ length: 26 }, (_, i) => ({
    id: `live-rec-${i + 1}`,
    status: 'LIVE',
    type: 'LONG_TERM',
    startDate: '2026-12-15',
    isLocked: true,
    stockSymbol: null,
    stockName: null,
    triggerPrice: null,
    targetPrice: null,
    stopLoss: null,
    bookedPrice: null,
  })),
  total: 26,
  liveCount: 26,
  closedCount: 0,
  isPro: false,
};

const LIVE_ACADEMY_RESPONSE = {
  courses: [
    {
      id: 'course-gold',
      name: 'Gold',
      bookingPrice: 1000,
      price: 15000,
      actualPrice: 25000,
    },
  ],
  branches: [
    'Bengaluru',
    'Mysuru',
    'Kalaburagi',
    'Hubballi',
    'Mangaluru',
    'Belagavi',
    'Shivamogga',
    'Tumakuru',
  ].map((city, i) => ({
    id: `br-${i + 1}`,
    name: `${city} Branch`,
    address: `Main Road, ${city}, Karnataka`,
    phoneNumbers: [`+91 98000 0000${i}`],
    mapLink: `https://maps.google.com/?q=${city}`,
  })),
};

function mockLiveFetch({
  portfolios = LIVE_PORTFOLIOS_LOCKED_RESPONSE,
  recommendations = LIVE_RECOMMENDATIONS_LOCKED_RESPONSE,
  scans = LIVE_SCANS_API_RESPONSE,
  academy = LIVE_ACADEMY_RESPONSE,
} = {}) {
  return vi.spyOn(globalThis, 'fetch').mockImplementation(async (url) => {
    const u = String(url);
    let body = {};
    if (u.includes('/model-portfolios')) body = portfolios;
    else if (u.includes('/recommendations')) body = recommendations;
    else if (u.includes('/fundamental-scans')) body = scans;
    else if (u.includes('/academy/catalog')) body = academy;
    else if (u.includes('/app-config')) body = { data: {} };
    else if (u.includes('/briefing/latest')) body = { data: null };
    else if (u.includes('/insight-cards/latest')) body = { cards: [] };
    else if (u.includes('/subscription_prices')) body = { tiers: [] };

    return {
      ok: true,
      status: 200,
      json: async () => body,
    };
  });
}

async function flushRender(element, initialEntries = ['/']) {
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);

  await act(async () => {
    root.render(
      <MemoryRouter initialEntries={initialEntries}>
        <LanguageProvider>
          <AppProvider>
            <AudioProvider isPro={false}>{element}</AudioProvider>
          </AppProvider>
        </LanguageProvider>
      </MemoryRouter>,
    );
  });

  // Allow microtasks from Promise.all hydrate to flush
  await act(async () => {
    await new Promise((r) => setTimeout(r, 20));
  });

  return {
    container,
    unmount: async () => {
      await act(async () => {
        root.unmount();
      });
      container.remove();
    },
  };
}

describe('Live API normalization, strict paywall enforcement & offline safety', () => {
  beforeEach(() => {
    window.localStorage.clear();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('normalizes real /api/fundamental-scans payload with 25 stocks and preserves locked Pro scans', () => {
    const normalized = normalizeFundamentalScansResponse(LIVE_SCANS_API_RESPONSE);
    expect(normalized.dataStatus).toBe('ok');
    expect(normalized.totalUniverseEvaluated).toBe(500);
    expect(normalized.scans).toHaveLength(3);
    expect(normalized.scans[0].slug).toBe('consistent_compounders');
    expect(normalized.scans[0].stocks).toHaveLength(25);
    expect(normalized.scans[0].stocks[0].displaySymbol).toBe('STOCK01');
    expect(normalized.scans[0].stocks[0].sectorGroup).toBe('BANK_NBFC_INSURER');
    expect(normalized.scans[2].locked).toBe(true);
    expect(normalized.scans[2].totalMatches).toBe(97);
    expect(normalized.scans[2].stocks).toEqual([]);

    // Default filters show ALL 25 stocks immediately
    expect(filterScanStocks(normalized.scans[0].stocks)).toHaveLength(25);
    // Sector filtering works cleanly
    expect(
      filterScanStocks(normalized.scans[0].stocks, { sectorFilter: 'BANK_NBFC_INSURER' }).length,
    ).toBe(9);
    expect(
      filterScanStocks(normalized.scans[0].stocks, { sectorFilter: 'NON_FINANCIAL' }).length,
    ).toBe(16);
    // Slider tightening filters on real peRatio & marketCapCr
    expect(
      filterScanStocks(normalized.scans[0].stocks, { maxPe: 20, minMarketCap: 10000 }).every(
        (s) => s.metrics.peRatio <= 20 && s.metrics.marketCapCr >= 10000,
      ),
    ).toBe(true);
  });

  it('enforces strict paywall on Model Portfolios even if raw payload contains leaked constituents', () => {
    const tampered = {
      portfolios: [
        {
          id: 'mp-1',
          name: 'Bluechip Fund',
          isLocked: true,
          isSubscribed: false,
          constituents: [{ symbol: 'SECRETSTOCK', weightPct: 20 }],
        },
        {
          id: 'mp-2',
          name: 'Multicap Fund',
          isLocked: false,
          isSubscribed: true,
          constituents: [{ symbol: 'REALSTOCK', companyName: 'Real Stock Ltd', weightPct: 12.5 }],
        },
      ],
      isPro: false,
    };

    const { portfolios } = normalizeModelPortfoliosResponse(tampered);
    expect(isPortfolioUnlocked(portfolios[0])).toBe(false);
    expect(portfolios[0].constituents).toEqual([]);

    expect(isPortfolioUnlocked(portfolios[1])).toBe(true);
    expect(portfolios[1].constituents).toHaveLength(1);
    expect(portfolios[1].constituents[0].symbol).toBe('REALSTOCK');
  });

  it('enforces strict paywall on Recommendations — strips symbols/prices when locked', () => {
    const res = normalizeRecommendationsResponse({
      recommendations: [
        { id: '1', status: 'LIVE', type: 'LONG_TERM', isLocked: true, stockSymbol: 'LEAKED', triggerPrice: 100 },
        { id: '2', status: 'LIVE', type: 'LONG_TERM', isLocked: false, stockSymbol: null },
        { id: '3', status: 'LIVE', type: 'LONG_TERM', isLocked: false, stockSymbol: 'INFY', stockName: 'Infosys', triggerPrice: 1500, targetPrice: 1850 },
      ],
      total: 3,
      liveCount: 3,
      closedCount: 0,
      isPro: false,
    });

    expect(isRecommendationLocked(res.recommendations[0])).toBe(true);
    expect(res.recommendations[0].stockSymbol).toBeNull();
    expect(res.recommendations[0].triggerPrice).toBeNull();

    expect(isRecommendationLocked(res.recommendations[1])).toBe(true);

    expect(isRecommendationLocked(res.recommendations[2])).toBe(false);
    expect(res.recommendations[2].stockSymbol).toBe('INFY');
    expect(res.recommendations[2].targetPrice).toBe(1850);
  });

  it('never falls back to fake portfolios, fake recommendations, or fake scan stocks when API is unreachable', async () => {
    vi.spyOn(globalThis, 'fetch').mockRejectedValue(new Error('network down'));

    const [mpRes, recRes, scanRes, acadRes] = await Promise.all([
      fetchModelPortfolios(),
      fetchRecommendations(),
      fetchFundamentalScans(),
      fetchAcademyData(),
    ]);

    expect(mpRes.data).toEqual([]);
    expect(mpRes.isUnavailable).toBe(true);
    expect(recRes.data).toEqual([]);
    expect(recRes.isUnavailable).toBe(true);
    expect(scanRes.data.scans).toEqual([]);
    expect(scanRes.isUnavailable).toBe(true);
    expect(acadRes.data.courses).toEqual([]);
    expect(acadRes.data.branches).toEqual([]);
    expect(acadRes.isUnavailable).toBe(true);
  });

  it('normalizes real /api/academy/catalog with Gold course and 8 Karnataka branches', () => {
    const normalized = normalizeAcademyCatalogResponse(LIVE_ACADEMY_RESPONSE);
    expect(normalized.courses).toHaveLength(1);
    expect(normalized.courses[0].name).toBe('Gold');
    expect(normalized.branches).toHaveLength(8);
  });
});

describe('Rendered pages — ScansPage, PortfoliosPage, RecommendationsPage, AcademyPage, HomePage', () => {
  beforeEach(() => {
    window.localStorage.clear();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('renders all 25 live stocks on ScansPage immediately with All Sectors default and chart icons', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<ScansPage />, [
      '/scans?scan=consistent_compounders',
    ]);

    const text = container.textContent || '';
    expect(text).toContain('Consistent Compounders');
    expect(text).toContain('STOCK01');
    expect(text).toContain('STOCK25');
    expect(text).toContain('BFSI');
    expect(text).toContain('Non-Financial');

    // Every unlocked stock row has a working Chart button
    const chartBtns = container.querySelectorAll('button[aria-label^="View chart for STOCK"]');
    expect(chartBtns.length).toBe(25);

    await unmount();
  });

  it('supports locked Pro scan via ?scan=slug and shows real totalMatches + paywall without leaking stocks', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<ScansPage />, [
      '/scans?scan=high_growth_companies',
    ]);

    const text = container.textContent || '';
    expect(text).toContain('High-Growth Companies');
    expect(text).toContain('97 qualifying stocks');
    expect(container.querySelector('[data-testid="scan-locked-panel"]')).not.toBeNull();
    expect(container.querySelectorAll('button[aria-label^="View chart for"]').length).toBe(0);

    await unmount();
  });

  it('PortfoliosPage never shows OPEN badge, stock symbols, or View Charts for unsubscribed users', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<PortfoliosPage />, ['/portfolios']);

    const text = container.textContent || '';
    expect(text).toContain('Bluechip Fund');
    expect(text).toContain('Multicap Fund');
    expect(text).toContain('Smallcap Booster');
    expect(text).toContain('Subscribe to unlock portfolio stocks, target weights & charts');
    expect(text).not.toContain('OPEN');
    expect(text).not.toContain('TIDI Core Compounders');
    expect(text).not.toContain('Steady Cashflow');
    expect(text).not.toContain('HDFCBANK');
    expect(container.querySelector('[data-testid="portfolio-locked-panel"]')).not.toBeNull();
    // Zero View Charts buttons on locked portfolios
    expect(text).not.toContain('View Charts');
    expect(container.querySelectorAll('button[aria-label*="chart"]').length).toBe(0);

    await unmount();
  });

  it('RecommendationsPage renders locked rows with zero stock symbols, prices, or chart icons', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<RecommendationsPage />, ['/recommendations']);

    const text = container.textContent || '';
    expect(text).toContain('26 Live');
    expect(text).toContain('Pro Research Pick · Locked');
    expect(text).not.toContain('HDFCBANK');
    expect(text).not.toContain('CGPOWER');
    expect(text).not.toContain('KFINTECH');
    expect(container.querySelectorAll('[data-testid="recommendation-locked-row"]').length).toBe(26);
    expect(container.querySelectorAll('button[aria-label^="View chart for"]').length).toBe(0);

    await unmount();
  });

  it('RecommendationsPage renders real symbol, prices & chart button when unlocked', async () => {
    mockLiveFetch({
      recommendations: {
        recommendations: [
          {
            id: 'unlocked-1',
            status: 'LIVE',
            type: 'LONG_TERM',
            startDate: '2026-12-10',
            isLocked: false,
            stockSymbol: 'TCS',
            stockName: 'Tata Consultancy Services',
            triggerPrice: 4100,
            targetPrice: 4800,
            stopLoss: 3750,
            bookedPrice: null,
          },
        ],
        total: 1,
        liveCount: 1,
        closedCount: 0,
        isPro: true,
      },
    });

    const { container, unmount } = await flushRender(<RecommendationsPage />, ['/recommendations']);
    const text = container.textContent || '';
    expect(text).toContain('TCS');
    expect(text).toContain('Tata Consultancy Services');
    expect(text).toContain('₹4,100');
    expect(text).toContain('₹4,800');
    expect(container.querySelector('button[aria-label="View chart for TCS"]')).not.toBeNull();

    await unmount();
  });

  it('HomePage enforces strict paywall on locked portfolios & recommendations and renders live scans', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<HomePage />, ['/']);

    const text = container.textContent || '';
    expect(text).toContain('Bluechip Fund');
    expect(text).toContain('Pro Research Pick · Locked');
    expect(text).toContain('Consistent Compounders');
    expect(text).toContain('97 matches');
    expect(text).not.toContain('TIDI Core Compounders');
    expect(text).not.toContain('OPEN');
    expect(container.querySelectorAll('button[aria-label*="chart"]').length).toBe(0);

    await unmount();
  });

  it('AcademyPage renders real Gold course and all 8 Karnataka branches', async () => {
    mockLiveFetch();
    const { container, unmount } = await flushRender(<AcademyPage />, ['/academy']);

    const text = container.textContent || '';
    expect(text).toContain('Gold');
    expect(text).toContain('₹15,000');
    expect(text).toContain('Bengaluru Branch');
    expect(text).toContain('Kalaburagi Branch');
    expect(text).toContain('Tumakuru Branch');
    expect(text).toContain('8 Karnataka Branches');

    await unmount();
  });
});
