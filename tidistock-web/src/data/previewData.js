/**
 * SEBI compliance metadata, default app-config shells, educational insight cards,
 * and Financial Planning Course preview metadata.
 *
 * SECURITY / DATA INTEGRITY RULE:
 * - ZERO fabricated Model Portfolios or fake stock recommendations live here.
 * - Model Portfolios, Equity Recommendations, Fundamental Scans, and Academy
 *   Catalog (courses + Karnataka branches) MUST come exclusively from live
 *   `tidi_Front_back` endpoints.
 */

export const SEBI_IDENTITY = {
  entityName: 'TIDI Wealth Research (Manoj Kumar — SEBI Registered Research Analyst)',
  tradeName: 'TIDI Wealth / TIDI Stock',
  sebiRegNo: 'INH000018472',
  raasbMembershipNo: 'RAASB-5219',
  registrationType: 'Individual Research Analyst (Non-Discretionary Research & Model Portfolios)',
  validity: 'Perpetual (Subject to SEBI Regulations, 2014)',
  registeredOffice: '2nd Floor, Residency Business Hub, Electronic City Phase 1, Bengaluru, Karnataka 560100',
  complianceOfficer: 'Compliance Desk — TIDI Wealth Research',
  complianceEmail: 'compliance@tidistock.com',
  grievanceEmail: 'grievance@tidistock.com',
  supportPhone: '+91 80 4719 2840',
  scoresUrl: 'https://scores.sebi.gov.in/',
  smartOdrUrl: 'https://smartodr.in/',
};

export const PREVIEW_APP_CONFIG = {
  configVersion: '2026.12.20-web-v1',
  homeSections: [
    { id: 'banner_carousel', enabled: true, order: 1 },
    { id: 'pinned_research', enabled: true, order: 2 },
    { id: 'morning_pulse', enabled: true, order: 3 },
    { id: 'fundamental_scans_preview', enabled: true, order: 4 },
    { id: 'insight_cards_strip', enabled: true, order: 5 },
    { id: 'academy_workshops_banner', enabled: true, order: 6 },
  ],
  banners: [
    {
      id: 'bnr-kalaburagi-meet',
      tag: { en: 'Karnataka Investor Meet', kn: 'ಕರ್ನಾಟಕ ಹೂಡಿಕೆದಾರರ ಸಭೆ' },
      title: {
        en: 'Karnataka Financial Planning Workshops & Branches — Explore Academy',
        kn: 'ಕರ್ನಾಟಕ ಹಣಕಾಸು ಯೋಜನೆ ಕಾರ್ಯಾಗಾರ & ಶಾಖೆಗಳು — ಅಕಾಡೆಮಿ ನೋಡಿ',
      },
      subtitle: {
        en: 'Meet the TIDI team across our Karnataka branches for practical sessions on goal-based allocation, fundamental stock scans & disciplined investing.',
        kn: 'ಗುರಿ-ಆಧಾರಿತ ಹೂಡಿಕೆ, ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್ ಮತ್ತು ದೀರ್ಘಕಾಲೀನ ಸಂಪತ್ತು ನಿರ್ಮಾಣದ ಕುರಿತು TIDI ಕರ್ನಾಟಕ ಶಾಖೆಗಳಲ್ಲಿ ನೇರ ಸಂವಾದ.',
      },
      ctaLabel: { en: 'Explore Branches & Courses', kn: 'ಶಾಖೆಗಳು & ಕೋರ್ಸ್ ನೋಡಿ' },
      actionType: 'route',
      actionTarget: '/academy#branches',
      accent: 'emerald',
    },
    {
      id: 'bnr-model-portfolios',
      tag: { en: 'SEBI RA Model Portfolios', kn: 'SEBI RA ಮಾಡೆಲ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ' },
      title: {
        en: 'Structured Multi-Year Model Portfolios — Disciplined Rebalancing',
        kn: 'ರಚನಾತ್ಮಕ ಬಹು-ವರ್ಷದ ಮಾಡೆಲ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊಗಳು — ಶಿಸ್ತುಬದ್ಧ ರೀಬ್ಯಾಲೆನ್ಸ್',
      },
      subtitle: {
        en: 'Inspect risk profiles, rebalance frequencies, minimum investments, and subscribe to unlock live portfolio constituents and target weights.',
        kn: 'ರಿಸ್ಕ್ ಪ್ರೊಫೈಲ್, ರೀಬ್ಯಾಲೆನ್ಸ್ ಅವಧಿ, ಕನಿಷ್ಠ ಹೂಡಿಕೆ ಪರಿಶೀಲಿಸಿ ಮತ್ತು ಚಂದಾದಾರರಾಗಿ ಷೇರುಗಳ ಹಂಚಿಕೆಯನ್ನು ಅನ್‌ಲಾಕ್ ಮಾಡಿ.',
      },
      ctaLabel: { en: 'Inspect Portfolios', kn: 'ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ನೋಡಿ' },
      actionType: 'route',
      actionTarget: '/portfolios',
      accent: 'navy',
    },
    {
      id: 'bnr-yt-kannada',
      tag: { en: 'YouTube Kannada Community', kn: 'ಯೂಟ್ಯೂಬ್ ಕನ್ನಡ ಸಮುದಾಯ' },
      title: {
        en: 'Start TIDI Pro Research from ₹250/mo — Use Code YTKANNADA',
        kn: 'ತಿಂಗಳಿಗೆ ₹250 ರಿಂದ TIDI Pro ರಿಸರ್ಚ್ ಆರಂಭಿಸಿ — ಕೋಡ್ YTKANNADA',
      },
      subtitle: {
        en: 'Unlock all 6 Fundamental Scans, live Research Calls, and daily 8:30 AM Kannada & English Morning Pulse audio.',
        kn: 'ಎಲ್ಲಾ 6 ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು, ಲೈವ್ ರಿಸರ್ಚ್ ಕಾಲ್ಸ್ ಮತ್ತು ದೈನಂದಿನ ಬೆಳಗ್ಗೆ 8:30 ಆಡಿಯೋ ಅನ್‌ಲಾಕ್ ಮಾಡಿ.',
      },
      ctaLabel: { en: 'View Pro Plans', kn: 'Pro ಯೋಜನೆಗಳು' },
      actionType: 'checkout',
      couponCode: 'YTKANNADA',
      accent: 'gold',
    },
  ],
  promoOverlay: {
    id: 'promo-ytkannada-dec-2026',
    active: true,
    hideForPro: true,
    maxShows: 3,
    cooldownHours: 24,
    badge: { en: 'Community Offer', kn: 'ಸಮುದಾಯ ಕೊಡುಗೆ' },
    title: {
      en: 'Unlock Full Research Calls & All 6 Fundamental Scans',
      kn: 'ಸಂಪೂರ್ಣ ರಿಸರ್ಚ್ ಕಾಲ್ಸ್ & ಎಲ್ಲಾ 6 ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್ ಅನ್‌ಲಾಕ್ ಮಾಡಿ',
    },
    subtitle: {
      en: 'Apply code YTKANNADA at checkout for an instant community discount on Quarterly, Half-Yearly, or Annual TIDI Pro Research plans.',
      kn: 'ತ್ರೈಮಾಸಿಕ, ಅರ್ಧವಾರ್ಷಿಕ ಅಥವಾ ವಾರ್ಷಿಕ TIDI Pro ಯೋಜನೆಗಳಲ್ಲಿ ತಕ್ಷಣದ ರಿಯಾಯಿತಿಗಾಗಿ YTKANNADA ಕೋಡ್ ಬಳಸಿ.',
    },
    couponCode: 'YTKANNADA',
    ctaLabel: { en: 'Apply YTKANNADA & View Plans', kn: 'YTKANNADA ಅನ್ವಯಿಸಿ' },
    startsAt: '2026-01-01T00:00:00Z',
    endsAt: '2027-12-31T23:59:59Z',
  },
  subscriptionTiers: [
    {
      id: 'monthly',
      code: 'MONTHLY',
      name: { en: '1 Month Pro', kn: '1 ತಿಂಗಳು Pro' },
      durationLabel: { en: '30 Days', kn: '30 ದಿನಗಳು' },
      priceInr: 250,
      mrpInr: 350,
      discountBadge: 'Save 29%',
      popular: false,
      features: [
        { en: 'Daily 8:30 AM Morning Pulse (Kannada & English)', kn: 'ದೈನಂದಿನ ಬೆಳಗ್ಗೆ 8:30 ಮಾರ್ನಿಂಗ್ ಪಲ್ಸ್ (ಕನ್ನಡ & ಇಂಗ್ಲಿಷ್)' },
        { en: 'All 6 Core Fundamental Scans (incl. BFSI criteria)', kn: 'ಎಲ್ಲಾ 6 ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು (BFSI ಸೇರಿ)' },
        { en: 'Live Research Recommendations with Entry, Target & SL', kn: 'ಲೈವ್ ರಿಸರ್ಚ್ ಶಿಫಾರಸುಗಳು (ಎಂಟ್ರಿ, ಟಾರ್ಗೆಟ್ & SL)' },
      ],
    },
    {
      id: 'quarterly',
      code: 'QUARTERLY',
      name: { en: '3 Months Pro', kn: '3 ತಿಂಗಳು Pro' },
      durationLabel: { en: '90 Days', kn: '90 ದಿನಗಳು' },
      priceInr: 750,
      mrpInr: 1050,
      discountBadge: 'Save 29%',
      popular: false,
      features: [
        { en: 'Everything in Monthly Pro', kn: 'ಮಾಸಿಕ Pro ನ ಎಲ್ಲಾ ಸೌಲಭ್ಯಗಳು' },
        { en: 'Full Research Archive & Live Calls Access', kn: 'ಸಂಪೂರ್ಣ ರಿಸರ್ಚ್ ಆರ್ಕೈವ್ & ಲೈವ್ ಕಾಲ್ಸ್ ಪ್ರವೇಶ' },
        { en: 'Quarterly Earnings Deep-Dive Audio Notes', kn: 'ತ್ರೈಮಾಸಿಕ ಫಲಿತಾಂಶ ವಿಶ್ಲೇಷಣಾ ಆಡಿಯೋ' },
      ],
    },
    {
      id: 'half_yearly',
      code: 'HALF_YEARLY',
      name: { en: '6 Months Pro', kn: '6 ತಿಂಗಳು Pro' },
      durationLabel: { en: '180 Days', kn: '180 ದಿನಗಳು' },
      priceInr: 1500,
      mrpInr: 2100,
      discountBadge: 'Save 29%',
      popular: true,
      features: [
        { en: 'All 6 Core Fundamental Scans + Phase 2 Early Access', kn: 'ಎಲ್ಲಾ 6 ಸ್ಕ್ಯಾನ್ + ಹಂತ 2 ಮುಂಚಿತ ಪ್ರವೇಶ' },
        { en: 'All Live & Historical Research Calls', kn: 'ಎಲ್ಲಾ ಲೈವ್ & ಐತಿಹಾಸಿಕ ರಿಸರ್ಚ್ ಕಾಲ್ಸ್' },
        { en: 'Priority Q&A in Monthly Karnataka Webinars', kn: 'ಮಾಸಿಕ ಕರ್ನಾಟಕ ವೆಬಿನಾರ್‌ಗಳಲ್ಲಿ ಆದ್ಯತೆ ಪ್ರಶ್ನೋತ್ತರ' },
      ],
    },
    {
      id: 'annual',
      code: 'ANNUAL',
      name: { en: '12 Months Pro', kn: '12 ತಿಂಗಳು Pro' },
      durationLabel: { en: '365 Days', kn: '365 ದಿನಗಳು' },
      priceInr: 3000,
      mrpInr: 4200,
      discountBadge: 'Best Value · 29% Off',
      popular: false,
      features: [
        { en: 'Complete Annual Research Suite', kn: 'ಸಂಪೂರ್ಣ ವಾರ್ಷಿಕ ಸಂಶೋಧನೆ ಪ್ರವೇಶ' },
        { en: 'Unlimited Morning Pulse & Audio Archive', kn: 'ಅನಿಯಮಿತ ಮಾರ್ನಿಂಗ್ ಪಲ್ಸ್ & ಆಡಿಯೋ ಆರ್ಕೈವ್' },
        { en: 'Priority Seat Allocation at Karnataka Investor Meets', kn: 'ಕರ್ನಾಟಕ ಹೂಡಿಕೆದಾರರ ಸಭೆಗಳಲ್ಲಿ ಆದ್ಯತೆಯ ಆಸನ' },
      ],
    },
  ],
  coupons: {
    YTKANNADA: {
      code: 'YTKANNADA',
      discountType: 'percent',
      discountValue: 10,
      label: { en: 'YouTube Kannada Community — Extra 10% Off', kn: 'ಯೂಟ್ಯೂಬ್ ಕನ್ನಡ ಸಮುದಾಯ — ಹೆಚ್ಚುವರಿ 10% ರಿಯಾಯಿತಿ' },
    },
    KALABURAGI: {
      code: 'KALABURAGI',
      discountType: 'flat',
      discountValue: 150,
      minOrderInr: 750,
      label: { en: 'Kalaburagi Workshop Attendee — ₹150 Off (₹750+)', kn: 'ಕಲಬುರಗಿ ಕಾರ್ಯಾಗಾರ ಕೊಡುಗೆ — ₹150 ರಿಯಾಯಿತಿ' },
    },
    ECITYBLR: {
      code: 'ECITYBLR',
      discountType: 'flat',
      discountValue: 150,
      minOrderInr: 750,
      label: { en: 'Electronic City Meet — ₹150 Off (₹750+)', kn: 'ಎಲೆಕ್ಟ್ರಾನಿಕ್ ಸಿಟಿ ಸಭೆ — ₹150 ರಿಯಾಯಿತಿ' },
    },
    TIDI50: {
      code: 'TIDI50',
      discountType: 'flat',
      discountValue: 50,
      minOrderInr: 250,
      label: { en: 'Welcome Reader — ₹50 Off', kn: 'ಸ್ವಾಗತ ಕೊಡುಗೆ — ₹50 ರಿಯಾಯಿತಿ' },
    },
  },
};

export const PREVIEW_BRIEFING = {
  id: 'pulse-2026-12-20',
  publishedAt: '2026-12-20T03:00:00Z',
  displayTime: '8:30 AM IST · Today',
  speaker: 'Manoj Kumar, SEBI RA',
  durationSeconds: 185,
  tracks: {
    kn: {
      id: 'pulse-2026-12-20-kn',
      language: 'kn',
      title: 'ಬೆಳಗ್ಗೆ 8:30 ಮಾರ್ನಿಂಗ್ ಪಲ್ಸ್ — RBI ದ್ರವ್ಯತೆ, ಬ್ಯಾಂಕ್ NIM ಒತ್ತಡ & ಕ್ಯಾಪೆಕ್ಸ್ ಫಲಿತಾಂಶ',
      subtitle: 'ಮನೋಜ್ ಕುಮಾರ್ · 3 ನಿಮಿಷ 05 ಸೆಕೆಂಡ್ · ಕನ್ನಡ ಧ್ವನಿ ಬ್ರೀಫಿಂಗ್',
      audioUrl: null,
      durationSeconds: 185,
      highlights: [
        'US 10-ವರ್ಷದ ಬಾಂಡ್ ಯೀಲ್ಡ್ ಸ್ಥಿರವಾಗಿದ್ದು, FII ಮಾರಾಟದ ವೇಗ ಕಡಿಮೆಯಾಗಿದೆ.',
        'ಖಾಸಗಿ ಬ್ಯಾಂಕುಗಳ ಠೇವಣಿ ಬೆಳವಣಿಗೆ (Deposit Growth) vs ಕ್ರೆಡಿಟ್ ಬೆಳವಣಿಗೆ ಅನುಪಾತದ ಮೇಲೆ ಗಮನ.',
        'ಪವರ್ T&D ಮತ್ತು ಇಂಡಸ್ಟ್ರಿಯಲ್ ಕ್ಯಾಪೆಕ್ಸ್ ಆರ್ಡರ್‌ಬುಕ್ Q3 ಮುನ್ನೋಟ.',
      ],
      transcriptPreview:
        'ಶುಭೋದಯ ಹೂಡಿಕೆದಾರರೇ! ಇಂದಿನ ಬೆಳಗ್ಗೆ 8:30 ರ TIDI ಮಾರ್ನಿಂಗ್ ಪಲ್ಸ್‌ಗೆ ಸ್ವಾಗತ. ಇಂದು ಮಾರುಕಟ್ಟೆ ತೆರೆಯುವ ಮುನ್ನ ಮೂರು ಪ್ರಮುಖ ಅಂಶಗಳನ್ನು ಗಮನಿಸಬೇಕು: ಮೊದಲನೆಯದಾಗಿ RBI ದ್ರವ್ಯತೆ ನಿರ್ವಹಣೆ ಮತ್ತು ಬ್ಯಾಂಕುಗಳ CD ಅನುಪಾತ...',
    },
    en: {
      id: 'pulse-2026-12-20-en',
      language: 'en',
      title: '8:30 AM Morning Pulse — RBI Liquidity, Private Bank NIMs & Power T&D Capex',
      subtitle: 'Manoj Kumar · 3 min 05 sec · English Audio Briefing',
      audioUrl: null,
      durationSeconds: 185,
      highlights: [
        'US 10Y yields stabilizing near 4.28% — FII cash outflows moderating across large-cap financials.',
        'Watch deposit-to-credit ratio divergence across mid-tier private banks ahead of Q3 updates.',
        'Power Transmission & Substation order inflows remain multi-year strong, but valuation discipline matters.',
      ],
      transcriptPreview:
        'Good morning investors, welcome to today’s 8:30 AM TIDI Morning Pulse. Three crisp points before the opening bell: First, domestic banking system liquidity and why NIM protection separates Tier-1 franchises from rate-sensitive lenders...',
    },
  },
};

export const PHASE2_SCANS_ROADMAP = [
  {
    id: 'p2-promoter-buying',
    name: { en: 'Promoter Conviction & Open-Market Buying', kn: 'ಪ್ರಮೋಟರ್ ಖರೀದಿ & ನಂಬಿಕೆ ಸ್ಕ್ಯಾನ್' },
    eta: 'Phase 2 · Q1 2027',
    desc: {
      en: 'Tracks repeated open-market insider purchases combined with clean governance checks.',
      kn: 'ಸ್ವಚ್ಛ ಆಡಳಿತದೊಂದಿಗೆ ಪ್ರಮೋಟರ್‌ಗಳ ಮುಕ್ತ ಮಾರುಕಟ್ಟೆ ಷೇರು ಖರೀದಿ ಪತ್ತೆ.',
    },
  },
  {
    id: 'p2-capex-inflection',
    name: { en: 'CWIP & Capex Commissioning Inflection', kn: 'CWIP & ಕ್ಯಾಪೆಕ್ಸ್ ವಿಸ್ತರಣೆ ಸ್ಕ್ಯಾನ್' },
    eta: 'Phase 2 · Q1 2027',
    desc: {
      en: 'Spots manufacturing plants nearing commercialization before revenue shows up on P&L.',
      kn: 'ಆದಾಯದಲ್ಲಿ ಕಾಣಿಸುವ ಮುನ್ನವೇ ಪೂರ್ಣಗೊಳ್ಳುತ್ತಿರುವ ಹೊಸ ಕಾರ್ಖಾನೆ ವಿಸ್ತರಣೆಗಳ ಗುರುತಿಸುವಿಕೆ.',
    },
  },
  {
    id: 'p2-dividend-aristocrats',
    name: { en: 'Consistent Dividend & Buyback Yielders', kn: 'ಸ್ಥಿರ ಡಿವಿಡೆಂಡ್ & ಬೈಬ್ಯಾಕ್ ಕಂಪನಿಗಳು' },
    eta: 'Phase 2 · Q2 2027',
    desc: {
      en: '10-year unbroken dividend track record backed by positive free cash flow.',
      kn: 'ಸಕಾರಾತ್ಮಕ ಫ್ರೀ ಕ್ಯಾಶ್ ಫ್ಲೋ ಜೊತೆ 10 ವರ್ಷಗಳ ನಿರಂತರ ಡಿವಿಡೆಂಡ್ ದಾಖಲೆ.',
    },
  },
  {
    id: 'p2-institutional-accumulation',
    name: { en: 'DII / Mutual Fund Fresh Accumulation', kn: 'DII / ಮ್ಯೂಚುವಲ್ ಫಂಡ್ ಹೊಸ ಸಂಗ್ರಹಣೆ' },
    eta: 'Phase 2 · Q2 2027',
    desc: {
      en: 'Sequential mutual fund holding increases paired with earnings-revision momentum.',
      kn: 'ಮ್ಯೂಚುವಲ್ ಫಂಡ್ ಹೋಲ್ಡಿಂಗ್ ಹೆಚ್ಚಳ ಮತ್ತು ಲಾಭದ ಅಂದಾಜು ಸುಧಾರಣೆ.',
    },
  },
];

export const PREVIEW_INSIGHT_CARDS = [
  {
    id: 'ins-1',
    category: { en: 'Compounding Habit', kn: 'ಸಂಪತ್ತು ನಿಯಮ' },
    date: '20 Dec 2026',
    headline: {
      en: 'High ROE without Cash Flow is an Accounting Illusion.',
      kn: 'ನಗದು ಹರಿವಿಲ್ಲದ ಹೆಚ್ಚಿನ ROE ಕೇವಲ ಲೆಕ್ಕಪತ್ರದ ಭ್ರಮೆ.',
    },
    body: {
      en: 'Before buying any stock showing 25%+ profit growth, check 5-year cumulative Operating Cash Flow ÷ Net Profit. Quality franchises convert ≥80% of profits into real bank cash.',
      kn: '25%+ ಲಾಭದ ಬೆಳವಣಿಗೆ ತೋರಿಸುವ ಯಾವುದೇ ಷೇರು ಖರೀದಿಸುವ ಮುನ್ನ 5-ವರ್ಷದ Operating Cash Flow ÷ Net Profit ಪರಿಶೀಲಿಸಿ. ಉತ್ತಮ ಕಂಪನಿಗಳು 80%+ ಲಾಭವನ್ನು ನಗದಾಗಿ ಪರಿವರ್ತಿಸುತ್ತವೆ.',
    },
    metricHighlight: { en: 'CFO / PAT ≥ 80% Rule', kn: 'CFO / PAT ≥ 80% ನಿಯಮ' },
    utmCampaign: 'insight_cashflow_rule',
  },
  {
    id: 'ins-2',
    category: { en: 'BFSI Checklist', kn: 'ಬ್ಯಾಂಕ್ ವಿಶ್ಲೇಷಣೆ' },
    date: '19 Dec 2026',
    headline: {
      en: 'Never Evaluate Banks Using Debt-to-Equity or EV/EBITDA.',
      kn: 'ಬ್ಯಾಂಕುಗಳನ್ನು Debt-to-Equity ಅಥವಾ EV/EBITDA ಮೂಲಕ ಅಳೆಯಬೇಡಿ.',
    },
    body: {
      en: 'Deposits are a bank’s raw material. Evaluate Banks & NBFCs on ROA (≥1.5%), Net NPA (<0.8%), CASA stability, Provision Coverage Ratio, and Price-to-Book vs ROE.',
      kn: 'ಠೇವಣಿಗಳು ಬ್ಯಾಂಕ್‌ನ ಕಚ್ಚಾ ವಸ್ತು. ಬ್ಯಾಂಕ್ & NBFC ಗಳನ್ನು ROA (≥1.5%), Net NPA (<0.8%), CASA ಸ್ಥಿರತೆ ಮತ್ತು P/B vs ROE ಆಧಾರದ ಮೇಲೆ ಪರಿಶೀಲಿಸಿ.',
    },
    metricHighlight: { en: 'ROA · NNPA · P/B', kn: 'ROA · NNPA · P/B' },
    utmCampaign: 'insight_bfsi_checklist',
  },
  {
    id: 'ins-3',
    category: { en: 'Risk Discipline', kn: 'ರಿಸ್ಕ್ ಶಿಸ್ತು' },
    date: '18 Dec 2026',
    headline: {
      en: 'A 50% Drawdown Needs a 100% Gain Just to Break Even.',
      kn: '50% ನಷ್ಟವನ್ನು ತುಂಬಲು 100% ಲಾಭ ಬೇಕಾಗುತ್ತದೆ.',
    },
    body: {
      en: 'Wealth creation is decided as much by the red-flag companies you avoid as by the winners you hold. Always check promoter pledge, auditor notes, and position sizing first.',
      kn: 'ನೀವು ಆಯ್ಕೆ ಮಾಡುವ ಉತ್ತಮ ಷೇರುಗಳಷ್ಟೇ, ನೀವು ತಪ್ಪಿಸುವ ರೆಡ್-ಫ್ಲ್ಯಾಗ್ ಕಂಪನಿಗಳೂ ಸಂಪತ್ತು ನಿರ್ಮಾಣದಲ್ಲಿ ಮುಖ್ಯ. ಪ್ರಮೋಟರ್ ಪ್ಲೆಡ್ಜ್ ಮತ್ತು ಪೊಸಿಷನ್ ಸೈಜಿಂಗ್ ಮೊದಲು ಗಮನಿಸಿ.',
    },
    metricHighlight: { en: 'Protect Downside First', kn: 'ಮೊದಲು ಬಂಡವಾಳ ರಕ್ಷಿಸಿ' },
    utmCampaign: 'insight_drawdown_math',
  },
];

export const FINANCIAL_PLANNING_COURSE_PREVIEW = {
  id: 'course-fp-kn-en',
  title: {
    en: 'Complete Financial Planning & Equity Framework (Kannada + English)',
    kn: 'ಸಂಪೂರ್ಣ ಹಣಕಾಸು ಯೋಜನೆ & ಈಕ್ವಿಟಿ ಚೌಕಟ್ಟು (ಕನ್ನಡ + ಇಂಗ್ಲಿಷ್)',
  },
  subtitle: {
    en: 'Structured modules designed for Indian families: emergency corpus, term & health insurance sizing, asset allocation, mutual fund vs direct equity selection, and tax-aware rebalancing.',
    kn: 'ಭಾರತೀಯ ಕುಟುಂಬಗಳಿಗಾಗಿ ರಚನಾತ್ಮಕ ಕೋರ್ಸ್: ತುರ್ತು ನಿಧಿ, ವಿಮೆ ಯೋಜನೆ, ಆಸ್ತಿ ಹಂಚಿಕೆ, ಮ್ಯೂಚುವಲ್ ಫಂಡ್ vs ನೇರ ಈಕ್ವಿಟಿ ಮತ್ತು ತೆರಿಗೆ-ಜಾಣ ರೀಬ್ಯಾಲೆನ್ಸಿಂಗ್.',
  },
  proBonusBadge: {
    en: 'Includes 1–3 Months Pro Research Access',
    kn: '1–3 ತಿಂಗಳ Pro ರಿಸರ್ಚ್ ಪ್ರವೇಶ ಒಳಗೊಂಡಿದೆ',
  },
  instructor: 'Manoj Kumar, SEBI RA',
  totalDuration: '9h 40m · 24 HD Lessons',
  languages: 'ಕನ್ನಡ + English Dual Audio',
  feeDisplay: 'Offline Enrolment · Team Assisted',
  previewVideoUrl: 'https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4',
  modules: [
    {
      num: '01',
      duration: '58m',
      title: { en: 'Family Cashflow Audit & 6-Month Emergency Shield', kn: 'ಕುಟುಂಬದ ನಗದು ಹರಿವು & 6 ತಿಂಗಳ ತುರ್ತು ನಿಧಿ' },
      freePreview: true,
    },
    {
      num: '02',
      duration: '1h 10m',
      title: { en: 'Term Insurance, Health Cover & Avoiding Endowment Traps', kn: 'ಟರ್ಮ್ ವಿಮೆ, ಆರೋಗ್ಯ ವಿಮೆ & ತಪ್ಪು ಪಾಲಿಸಿಗಳಿಂದ ರಕ್ಷಣೆ' },
      freePreview: true,
    },
    {
      num: '03',
      duration: '1h 25m',
      title: { en: 'Goal-Based Asset Allocation (Equity, Debt & Gold Buckets)', kn: 'ಗುರಿ-ಆಧಾರಿತ ಆಸ್ತಿ ಹಂಚಿಕೆ (ಈಕ್ವಿಟಿ, ಡೆಟ್ & ಚಿನ್ನ)' },
      freePreview: false,
    },
    {
      num: '04',
      duration: '1h 45m',
      title: { en: 'Reading Annual Reports, Cash Flows & Spotting Red Flags', kn: 'ವಾರ್ಷಿಕ ವರದಿ, ಕ್ಯಾಶ್ ಫ್ಲೋ & ರೆಡ್ ಫ್ಲ್ಯಾಗ್ ಗುರುತಿಸುವಿಕೆ' },
      freePreview: false,
    },
    {
      num: '05',
      duration: '1h 30m',
      title: { en: 'How to Evaluate Banks, NBFCs & Insurers (BFSI Deep Dive)', kn: 'ಬ್ಯಾಂಕ್, NBFC & ವಿಮಾ ಕಂಪನಿಗಳ ವಿಶ್ಲೇಷಣೆ' },
      freePreview: false,
    },
    {
      num: '06',
      duration: '1h 12m',
      title: { en: 'Portfolio Sizing, Rebalancing Rules & Behavioural Discipline', kn: 'ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ಗಾತ್ರ, ರೀಬ್ಯಾಲೆನ್ಸ್ ನಿಯಮ & ಮನೋವಿಜ್ಞಾನ' },
      freePreview: false,
    },
  ],
};
