import React, { act } from 'react';
import { createRoot } from 'react-dom/client';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppProvider } from '../context/AppContext';
import { AudioProvider } from '../context/AudioContext';
import { LanguageProvider } from '../context/LanguageContext';
import ScansPage, {
  SCAN_PRESETS_STORAGE_KEY,
  filterScanStocks,
  getScanFilterSpecs,
} from '../pages/ScansPage';
import WatchlistPage from '../pages/WatchlistPage';
import CommunityPage from '../pages/CommunityPage';
import HomePage from '../pages/HomePage';
import MarketPulsePollCard from '../components/MarketPulsePollCard';
import ChartOfTheDayCard from '../components/ChartOfTheDayCard';

globalThis.IS_REACT_ACT_ENVIRONMENT = true;

const SAMPLE_STOCKS = [
  {
    symbol: 'ITC.NS',
    displaySymbol: 'ITC',
    companyName: 'ITC Limited',
    sector: 'Consumer Defensive',
    industry: 'Tobacco & FMCG',
    sectorGroup: 'NON_FINANCIAL',
    metrics: {
      peRatio: 26.5,
      pbRatio: 7.4,
      eps: 16.8,
      beta: 0.62,
      dividendYieldPct: 3.15,
      earningsYieldPct: 3.77,
      marketCapCr: 540000,
      yearHigh: 528,
      yearLow: 399,
    },
    whyQualified: ['High dividend yield cushion', 'Low beta compounding profile'],
    risks: ['Regulatory excise sensitivity'],
    dataDate: '2026-12-20',
    score: 94,
  },
  {
    symbol: 'HDFCBANK.NS',
    displaySymbol: 'HDFCBANK',
    companyName: 'HDFC Bank Limited',
    sector: 'Financial Services',
    industry: 'Banks - Private',
    sectorGroup: 'BANK_NBFC_INSURER',
    metrics: {
      peRatio: 19.2,
      pbRatio: 2.8,
      eps: 88.4,
      beta: 0.92,
      dividendYieldPct: 1.15,
      earningsYieldPct: 5.21,
      marketCapCr: 1280000,
      yearHigh: 1880,
      yearLow: 1363,
    },
    whyQualified: ['BFSI P/B 2.8x within band', 'Strong franchise scale'],
    risks: ['Credit-cycle NIM pressure'],
    dataDate: '2026-12-20',
    score: 92,
  },
  {
    symbol: 'KFINTECH.NS',
    displaySymbol: 'KFINTECH',
    companyName: 'KFin Technologies Limited',
    sector: 'Financial Services',
    industry: 'Capital Markets',
    sectorGroup: 'BANK_NBFC_INSURER',
    metrics: {
      peRatio: 44.0,
      pbRatio: 11.2,
      eps: 19.5,
      beta: 1.18,
      dividendYieldPct: 0.55,
      earningsYieldPct: 2.27,
      marketCapCr: 15500,
      yearHigh: 1380,
      yearLow: 620,
    },
    whyQualified: ['Asset-light market infrastructure scale'],
    risks: ['Capital-market cyclicality'],
    dataDate: '2026-12-20',
    score: 86,
  },
  {
    symbol: 'SMALLCORP.NS',
    displaySymbol: 'SMALLCORP',
    companyName: 'SmallCap Precision Engineering Ltd',
    sector: 'Industrials',
    industry: 'Industrial Machinery',
    sectorGroup: 'NON_FINANCIAL',
    metrics: {
      peRatio: 14.5,
      pbRatio: 1.9,
      eps: 32.0,
      beta: 0.78,
      dividendYieldPct: 2.4,
      earningsYieldPct: 6.9,
      marketCapCr: 3200,
      yearHigh: 520,
      yearLow: 310,
    },
    whyQualified: ['Attractive valuation with strong EPS'],
    risks: ['Small-cap liquidity risk'],
    dataDate: '2026-12-20',
    score: 83,
  },
];

const TEN_LIVE_SCANS_META = [
  { slug: 'consistent_compounders', name: 'Consistent Compounders', category: 'quality', isFree: true },
  { slug: 'quality_at_reasonable_valuation', name: 'Quality at Reasonable Valuation', category: 'valuation', isFree: true },
  { slug: 'high_growth_companies', name: 'High-Growth Companies', category: 'growth', isFree: false },
  { slug: 'improving_fundamentals', name: 'Improving Fundamentals', category: 'momentum', isFree: false },
  { slug: 'cash_flow_champions', name: 'Cash Flow Champions', category: 'cashflow', isFree: false },
  { slug: 'financial_red_flags', name: 'Financial Red Flags', category: 'risk', isFree: false },
  { slug: 'debt_reduction', name: 'Debt Reduction', category: 'quality', isFree: false },
  { slug: 'dividend_quality', name: 'Dividend Quality', category: 'dividend', isFree: false },
  { slug: 'capital_efficiency_leaders', name: 'Capital Efficiency Leaders', category: 'quality', isFree: false },
  { slug: 'potential_value_opportunities', name: 'Potential Value Opportunities', category: 'valuation', isFree: false },
];

function make10ScansResponse(isPro = false) {
  return {
    status: true,
    data: {
      dataStatus: 'ok',
      totalUniverseEvaluated: 500,
      isPro,
      freeScanCount: 2,
      proScanCount: 8,
      dataDate: '2026-12-20',
      noAutoBuyDisclaimer: 'Educational screener only — not automated buy/sell advice.',
      scans: TEN_LIVE_SCANS_META.map((meta, idx) => {
        const locked = !meta.isFree && !isPro;
        return {
          id: `scan_${meta.slug}`,
          slug: meta.slug,
          name: meta.name,
          nameKn: meta.name,
          description: `${meta.name} quantitative screening framework.`,
          descriptionKn: `${meta.name} ಫ್ರೇಮ್‌ವರ್ಕ್.`,
          category: meta.category,
          isFree: meta.isFree,
          locked,
          supportsFinancialCriteria: true,
          availableSectors: ['Consumer Defensive', 'Financial Services', 'Industrials'],
          criteriaSummary: {
            nonFinancial: ['Positive trailing EPS'],
            bankNbfcInsurer: ['BFSI P/B discipline'],
          },
          totalMatches: 40 + idx * 5,
          teaserCount: 4,
          stocks: locked ? [] : SAMPLE_STOCKS,
          blurredPreview: locked
            ? [{ rank: 1, maskedSymbol: 'T***S', sector: 'Technology', hint: 'Pro match' }]
            : [],
        };
      }),
    },
  };
}

const LIVE_POLL_RESPONSE = {
  data: {
    id: 'poll-live-1',
    date: '2026-12-20',
    question: 'Which fundamental filter matters most to you in Q3?',
    questionKn: 'Q3 ನಲ್ಲಿ ನಿಮಗೆ ಯಾವ ಫಿಲ್ಟರ್ ಮುಖ್ಯ?',
    options: [
      { id: 'opt-1', label: 'Operating Cash Flow', labelKn: 'ನಗದು ಹರಿವು', votes: 60, pct: 60 },
      { id: 'opt-2', label: 'Valuation (P/E & P/B)', labelKn: 'ಮೌಲ್ಯಮಾಪನ', votes: 40, pct: 40 },
    ],
    totalVotes: 100,
    userVoteOptionId: null,
    streakCount: 4,
    freezeAvailable: true,
    freezeUsedThisMonth: false,
    explanation: 'Cash flow validates accounting profit.',
  },
};

const LIVE_QA_RESPONSE = {
  data: {
    isPro: false,
    weeklyFreeLimit: 3,
    items: [
      {
        id: 'qa-1',
        question: 'How much emergency fund should a Karnataka family keep before equity SIPs?',
        questionKn: 'ಈಕ್ವಿಟಿ SIP ಮುನ್ನ ಎಷ್ಟು ತುರ್ತು ನಿಧಿ ಇರಬೇಕು?',
        askedBy: 'Ramesh S.',
        city: 'Mysuru',
        category: 'Financial Planning',
        answeredAt: '2026-12-19',
        answerText: 'Keep 6 months of core expenses in a liquid fund first.',
        answerAudioUrl: 'https://example.com/audio/qa-1.mp3',
        answerDurationSec: 58,
        upvotes: 19,
        userUpvoted: false,
        isAnswered: true,
      },
      {
        id: 'qa-2',
        question: 'Why does BFSI screening check P/B instead of D/E?',
        askedBy: 'Anita K.',
        city: 'Bengaluru',
        category: 'BFSI Analysis',
        answeredAt: '2026-12-18',
        answerText: 'Deposits are raw material for banks, so P/B and ROA are appropriate.',
        answerAudioUrl: null,
        upvotes: 12,
        userUpvoted: false,
        isAnswered: true,
      },
      {
        id: 'qa-3',
        question: 'How often should long-term investors review quarterly filings?',
        askedBy: 'Vikram D.',
        city: 'Hubballi',
        category: 'Fundamentals',
        answeredAt: '2026-12-17',
        answerText: 'Review every quarterly XBRL filing for margin & debt consistency.',
        answerAudioUrl: null,
        upvotes: 9,
        userUpvoted: false,
        isAnswered: true,
      },
      {
        id: 'qa-4',
        question: 'Archive Q4 only visible to Pro members',
        askedBy: 'Deepak P.',
        city: 'Mangaluru',
        category: 'Fundamentals',
        answeredAt: '2026-12-10',
        answerText: 'Pro archive answer.',
        upvotes: 5,
        isAnswered: true,
      },
    ],
  },
};

function mockPhase2And3Fetch({ isPro = false } = {}) {
  return vi.spyOn(globalThis, 'fetch').mockImplementation(async (url, opts) => {
    const u = String(url);
    const method = (opts?.method || 'GET').toUpperCase();

    if (u.includes('/fundamental-scans')) {
      return { ok: true, status: 200, json: async () => make10ScansResponse(isPro) };
    }
    if (u.includes('/polls/today')) {
      return { ok: true, status: 200, json: async () => LIVE_POLL_RESPONSE };
    }
    if (u.includes('/polls/') && u.includes('/vote') && method === 'POST') {
      const body = JSON.parse(opts.body);
      return {
        ok: true,
        status: 200,
        json: async () => ({
          data: {
            ...LIVE_POLL_RESPONSE.data,
            totalVotes: 101,
            userVoteOptionId: body.optionId,
            streakCount: 5,
            options: [
              { id: 'opt-1', label: 'Operating Cash Flow', votes: 61, pct: 60 },
              { id: 'opt-2', label: 'Valuation (P/E & P/B)', votes: 40, pct: 40 },
            ],
          },
        }),
      };
    }
    if (u.includes('/qa/') && u.includes('/upvote') && method === 'POST') {
      return { ok: true, status: 200, json: async () => ({ data: { upvotes: 20 } }) };
    }
    if (u.includes('/qa') && method === 'POST') {
      const body = JSON.parse(opts.body);
      return {
        ok: true,
        status: 200,
        json: async () => ({
          data: {
            item: {
              id: 'qa-new-1',
              question: body.question,
              category: body.category,
              city: body.city,
              askedBy: 'Pro Tester',
              upvotes: 1,
              userUpvoted: true,
              isAnswered: false,
            },
          },
        }),
      };
    }
    if (u.includes('/qa')) {
      return { ok: true, status: 200, json: async () => LIVE_QA_RESPONSE };
    }
    if (u.includes('/model-portfolios')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({ portfolios: [], isPro }),
      };
    }
    if (u.includes('/recommendations')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({ recommendations: [], total: 0, liveCount: 0, closedCount: 0, isPro }),
      };
    }
    if (u.includes('/academy/catalog')) {
      return { ok: true, status: 200, json: async () => ({ courses: [], branches: [] }) };
    }
    if (u.includes('/app-config')) {
      return { ok: true, status: 200, json: async () => ({ data: {} }) };
    }
    return { ok: true, status: 200, json: async () => ({}) };
  });
}

async function flushRender(element, { initialEntries = ['/'], isPro = false } = {}) {
  if (isPro) {
    window.localStorage.setItem('tidi_pro_status_v1', 'true');
  }
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);

  await act(async () => {
    root.render(
      <MemoryRouter initialEntries={initialEntries}>
        <LanguageProvider>
          <AppProvider>
            <AudioProvider isPro={isPro}>{element}</AudioProvider>
          </AppProvider>
        </LanguageProvider>
      </MemoryRouter>,
    );
  });

  await act(async () => {
    await new Promise((r) => setTimeout(r, 25));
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

function setNativeInputValue(element, value) {
  const proto = Object.getPrototypeOf(element);
  const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
  if (setter) {
    setter.call(element, value);
  } else {
    element.value = value;
  }
  element.dispatchEvent(new Event('input', { bubbles: true }));
  element.dispatchEvent(new Event('change', { bubbles: true }));
}

describe('Phase 2 & Phase 3 — 10 Live Scans, Rich Filters, 3-Stock Compare, Poll, Watchlist & Q&A', () => {
  beforeEach(() => {
    window.localStorage.clear();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('pure filterScanStocks handles sector, market-cap bucket, P/E, div yield, search, and multi-column sorting', () => {
    expect(filterScanStocks(SAMPLE_STOCKS, { sector: 'Financial Services' }).map((s) => s.displaySymbol)).toEqual([
      'HDFCBANK',
      'KFINTECH',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { marketCapBucket: 'LARGE' }).map((s) => s.displaySymbol)).toEqual([
      'ITC',
      'HDFCBANK',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { marketCapBucket: 'MID' }).map((s) => s.displaySymbol)).toEqual([
      'KFINTECH',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { marketCapBucket: 'SMALL' }).map((s) => s.displaySymbol)).toEqual([
      'SMALLCORP',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { maxPe: 20 }).map((s) => s.displaySymbol)).toEqual([
      'HDFCBANK',
      'SMALLCORP',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { minDivYield: 2.0 }).map((s) => s.displaySymbol)).toEqual([
      'ITC',
      'SMALLCORP',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { search: 'precision' }).map((s) => s.displaySymbol)).toEqual([
      'SMALLCORP',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { sortBy: 'pe_asc' }).map((s) => s.displaySymbol)).toEqual([
      'SMALLCORP',
      'HDFCBANK',
      'ITC',
      'KFINTECH',
    ]);
    expect(filterScanStocks(SAMPLE_STOCKS, { sortBy: 'div_desc' }).map((s) => s.displaySymbol)).toEqual([
      'ITC',
      'SMALLCORP',
      'HDFCBANK',
      'KFINTECH',
    ]);

    // Every scan category resolves tailored filter specs
    const divSpecs = getScanFilterSpecs({ slug: 'dividend_quality', category: 'dividend' });
    expect(divSpecs.some((s) => s.key === 'minDivYield')).toBe(true);
    const valSpecs = getScanFilterSpecs({ slug: 'potential_value_opportunities', category: 'valuation' });
    expect(valSpecs.some((s) => s.key === 'minEarningsYield')).toBe(true);
  });

  it('ScansPage renders all 10 live scan tabs, removes Phase 2 Coming Soon, and applies rich filters + presets', async () => {
    mockPhase2And3Fetch();
    const { container, unmount } = await flushRender(<ScansPage />, {
      initialEntries: ['/scans?scan=consistent_compounders'],
    });

    const text = container.textContent || '';
    // All 10 live scans present
    for (const meta of TEN_LIVE_SCANS_META) {
      expect(text).toContain(meta.name);
      expect(container.querySelector(`[data-testid="scan-tab-${meta.slug}"]`)).not.toBeNull();
    }
    // Old hardcoded Phase 2 Coming Soon section is gone
    expect(text).not.toContain('Phase 2 Scans (Upcoming)');
    expect(text).not.toContain('Promoter Conviction & Open-Market Buying');

    // Fixed screener header row and 1-to-1 chart buttons (zero duplicate buttons)
    expect(container.querySelector('[data-testid="screener-header-row"]')).not.toBeNull();
    expect(container.querySelectorAll('button[aria-label^="View chart for "]').length).toBe(4);

    // Filter by Market Cap: Large Cap (₹20k+ Cr) -> only ITC & HDFCBANK
    const largeCapBtn = Array.from(container.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Large Cap'),
    );
    await act(async () => {
      largeCapBtn.click();
    });
    expect(container.querySelectorAll('[data-testid^="scan-stock-row-"]').length).toBe(2);
    expect(container.querySelector('[data-testid="active-filter-count"]')?.textContent).toContain('1 active');

    // Filter by Max P/E = 20 -> narrows down to HDFCBANK only
    const maxPeInput = container.querySelector('#scan-filter-maxPe');
    await act(async () => {
      setNativeInputValue(maxPeInput, '20');
    });
    expect(container.querySelectorAll('[data-testid^="scan-stock-row-"]').length).toBe(1);
    expect(container.querySelector('[data-testid="scan-stock-row-HDFCBANK"]')).not.toBeNull();

    // Save Scan Preset persists to localStorage
    const savePresetBtn = Array.from(container.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Save Scan Preset'),
    );
    await act(async () => {
      savePresetBtn.click();
    });
    const savedPresets = JSON.parse(window.localStorage.getItem(SCAN_PRESETS_STORAGE_KEY) || '[]');
    expect(savedPresets.length).toBe(1);
    expect(savedPresets[0].scanSlug).toBe('consistent_compounders');

    // Reset Filters restores all 4 stocks
    const resetBtn = Array.from(container.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Reset Filters'),
    );
    await act(async () => {
      resetBtn.click();
    });
    expect(container.querySelectorAll('[data-testid^="scan-stock-row-"]').length).toBe(4);

    await unmount();
  });

  it('ScansPage 3-stock side-by-side comparison enforces max 3 and opens StockCompareModal', async () => {
    mockPhase2And3Fetch();
    const { container, unmount } = await flushRender(<ScansPage />, {
      initialEntries: ['/scans?scan=consistent_compounders'],
    });

    const cb1 = container.querySelector('input[aria-label="Compare ITC"]');
    const cb2 = container.querySelector('input[aria-label="Compare HDFCBANK"]');
    const cb3 = container.querySelector('input[aria-label="Compare KFINTECH"]');
    const cb4 = container.querySelector('input[aria-label="Compare SMALLCORP"]');

    await act(async () => {
      cb1.click();
      cb2.click();
      cb3.click();
    });

    // 4th stock compare checkbox is disabled at 3/3 limit
    expect(cb4.disabled).toBe(true);
    const bar = container.querySelector('[data-testid="sticky-compare-bar"]');
    expect(bar?.textContent).toContain('Compare 3/3 Stocks');

    const openModalBtn = Array.from(bar.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Compare 3/3 Stocks'),
    );
    await act(async () => {
      openModalBtn.click();
    });

    const modal = container.querySelector('[data-testid="stock-compare-modal"]');
    expect(modal).not.toBeNull();
    expect(modal.textContent).toContain('ITC');
    expect(modal.textContent).toContain('HDFCBANK');
    expect(modal.textContent).toContain('KFINTECH');
    expect(modal.textContent).toContain('Earnings Yield');
    expect(modal.textContent).toContain('Why Qualified');
    expect(modal.textContent).toContain('Key Risks');
    expect(modal.textContent).toContain('View Chart & XBRL');

    await unmount();
  });

  it('MarketPulsePollCard fetches today poll, handles 1-tap vote with visitorKey, and shows live percentages & streak', async () => {
    const fetchSpy = mockPhase2And3Fetch();
    const { container, unmount } = await flushRender(<MarketPulsePollCard />);

    expect(container.textContent).toContain('Which fundamental filter matters most to you in Q3?');
    expect(container.querySelector('[data-testid="poll-streak-badge"]')?.textContent).toContain('4d Streak');
    expect(container.textContent).toContain('1/mo Freeze Ready');

    const opt1 = container.querySelector('[data-testid="poll-option-opt-1"]');
    await act(async () => {
      opt1.click();
      await new Promise((r) => setTimeout(r, 20));
    });

    const voteCall = fetchSpy.mock.calls.find(([u]) => String(u).includes('/polls/poll-live-1/vote'));
    expect(voteCall).toBeDefined();
    const voteBody = JSON.parse(voteCall[1].body);
    expect(voteBody.optionId).toBe('opt-1');
    expect(voteBody.visitorKey).toBeTruthy();

    expect(container.textContent).toContain('60%');
    expect(container.textContent).toContain('40%');
    expect(container.querySelector('[data-testid="poll-streak-badge"]')?.textContent).toContain('5d Streak');

    await unmount();
  });

  it('HomePage mounts MarketPulsePollCard and ChartOfTheDayCard cleanly alongside live sections', async () => {
    mockPhase2And3Fetch();
    const { container, unmount } = await flushRender(<HomePage />, { initialEntries: ['/'] });

    expect(container.querySelector('[data-testid="market-pulse-poll-card"]')).not.toBeNull();
    expect(container.querySelector('[data-testid="chart-of-the-day-card"]')).not.toBeNull();
    expect(container.textContent).toContain('4:00 PM Chart of the Day');
    expect(container.textContent).toContain('Launch Financial Planning Course (PiP Video)');

    await unmount();
  });

  it('WatchlistPage persists stocks, notes, and Smart Alerts with Chart & XBRL actions', async () => {
    mockPhase2And3Fetch();
    const { container, unmount } = await flushRender(<WatchlistPage />, {
      initialEntries: ['/watchlist'],
    });

    // Quick-add TCS to watchlist
    const addInput = container.querySelector('input[aria-label="Add NSE symbol to watchlist"]');
    await act(async () => {
      setNativeInputValue(addInput, 'TCS');
    });
    const addForm = addInput.closest('form');
    await act(async () => {
      addForm.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await new Promise((r) => setTimeout(r, 15));
    });

    expect(container.querySelector('[data-testid="watchlist-card-TCS"]')).not.toBeNull();
    expect(container.querySelector('button[aria-label="View chart for TCS"]')).not.toBeNull();

    // Create a Price Above alert for TCS
    const targetInput = container.querySelector('#alert-target-price');
    await act(async () => {
      setNativeInputValue(targetInput, '4500');
    });
    const alertForm = container.querySelector('[data-testid="smart-alert-form"]');
    await act(async () => {
      alertForm.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await new Promise((r) => setTimeout(r, 15));
    });

    expect(container.textContent).toContain('Price Above');
    expect(container.textContent).toContain('₹4,500');
    expect(container.querySelectorAll('[data-testid^="alert-item-"]').length).toBe(1);

    await unmount();
  });

  it('CommunityPage shows top 3 Q&As for free users, supports Upvote + Audio + Poll, and unlocks composer for Pro', async () => {
    mockPhase2And3Fetch({ isPro: false });
    const { container, unmount } = await flushRender(<CommunityPage />, {
      initialEntries: ['/community'],
      isPro: false,
    });

    // Free user sees top 3 Q&As (4th hidden behind archive notice) + embedded Poll
    expect(container.querySelectorAll('[data-testid^="qa-card-"]').length).toBe(3);
    expect(container.textContent).toContain('+1 more archived Q&As');
    expect(container.textContent).toContain('Direct Question Submissions Are Open for TIDI Pro');
    expect(container.querySelector('[data-testid="market-pulse-poll-card"]')).not.toBeNull();
    expect(container.querySelector('button[aria-label="Listen to Manoj audio answer for qa-1"]')).not.toBeNull();

    // Upvote Q1
    const upvoteBtn = container.querySelector('[data-testid="qa-upvote-qa-1"]');
    await act(async () => {
      upvoteBtn.click();
      await new Promise((r) => setTimeout(r, 15));
    });
    expect(upvoteBtn.textContent).toContain('(20)');
    await unmount();

    // Pro user sees all 4 Q&As and can submit a new question
    const { container: proContainer, unmount: unmountPro } = await flushRender(<CommunityPage />, {
      initialEntries: ['/community'],
      isPro: true,
    });
    expect(proContainer.querySelectorAll('[data-testid^="qa-card-"]').length).toBe(4);
    const textarea = proContainer.querySelector('textarea[aria-label="Your question for Manoj"]');
    expect(textarea).not.toBeNull();

    await act(async () => {
      setNativeInputValue(textarea, 'How do you evaluate ROA vs NIM across private banks?');
    });
    const qaForm = textarea.closest('form');
    await act(async () => {
      qaForm.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(proContainer.textContent).toContain('How do you evaluate ROA vs NIM across private banks?');
    expect(proContainer.textContent).toContain('Question submitted');
    await unmountPro();
  });
});
