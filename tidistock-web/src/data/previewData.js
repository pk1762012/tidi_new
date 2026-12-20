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
    { id: 'daily_engagement', enabled: true, order: 4 },
    { id: 'fundamental_scans_preview', enabled: true, order: 5 },
    { id: 'insight_cards_strip', enabled: true, order: 6 },
    { id: 'academy_workshops_banner', enabled: true, order: 7 },
  ],
  chartOfTheDay: {
    id: 'cotd-2026-12-20',
    publishTime: '4:00 PM IST',
    date: '2026-12-20',
    badge: { en: '4:00 PM Chart of the Day', kn: 'ಸಂಜೆ 4:00 ದಿನದ ಚಾರ್ಟ್' },
    concept: {
      en: 'Volume-Backed Base Breakouts vs Low-Volume Fakeouts',
      kn: 'ವಾಲ್ಯೂಮ್-ಆಧಾರಿತ ಬೇಸ್ ಬ್ರೇಕ್‌ಔಟ್ vs ಕಡಿಮೆ ವಾಲ್ಯೂಮ್ ಫೇಕ್‌ಔಟ್',
    },
    summary: {
      en: 'When a quality business consolidates cleanly above its rising 200-DMA for 8–16 weeks and breaks out on >1.8× average daily volume, institutional participation is usually confirmed. Low-volume spikes above resistance often fade back into the range.',
      kn: 'ಗುಣಮಟ್ಟದ ಕಂಪನಿ ತನ್ನ 200-DMA ಮೇಲ್ಭಾಗದಲ್ಲಿ 8–16 ವಾರಗಳ ಕಾಲ ಸ್ಥಿರಗೊಂಡು ಸರಾಸರಿಗಿಂತ >1.8× ವಾಲ್ಯೂಮ್‌ನೊಂದಿಗೆ ಬ್ರೇಕ್‌ಔಟ್ ಆದಾಗ ಸಂಸ್ಥೆಗಳ ಭಾಗವಹಿಸುವಿಕೆ ದೃಢವಾಗುತ್ತದೆ. ಕಡಿಮೆ ವಾಲ್ಯೂಮ್ ಜಿಗಿತಗಳು ಸಾಮಾನ್ಯವಾಗಿ ಮತ್ತೆ ರೇಂಜ್‌ಗೆ ಮರಳುತ್ತವೆ.',
    },
    keyTakeaways: [
      {
        en: 'Verify ≥1.8× 20-day average volume expansion on the breakout session.',
        kn: 'ಬ್ರೇಕ್‌ಔಟ್ ದಿನದಲ್ಲಿ 20-ದಿನದ ಸರಾಸರಿಗಿಂತ ≥1.8× ವಾಲ್ಯೂಮ್ ಹೆಚ್ಚಳ ಪರಿಶೀಲಿಸಿ.',
      },
      {
        en: 'Pair technical trend confirmation with trailing EPS & cash-flow quality.',
        kn: 'ಟೆಕ್ನಿಕಲ್ ಟ್ರೆಂಡ್ ಜೊತೆಗೆ EPS ಮತ್ತು ಕ್ಯಾಶ್ ಫ್ಲೋ ಗುಣಮಟ್ಟವನ್ನು ದೃಢಪಡಿಸಿ.',
      },
      {
        en: 'Educational chart concept only — not a buy or sell recommendation.',
        kn: 'ಶೈಕ್ಷಣಿಕ ಚಾರ್ಟ್ ಪರಿಕಲ್ಪನೆ ಮಾತ್ರ — ಖರೀದಿ ಅಥವಾ ಮಾರಾಟ ಶಿಫಾರಸು ಅಲ್ಲ.',
      },
    ],
    ctaLabel: {
      en: 'Launch Financial Planning Course (PiP Video)',
      kn: 'ಹಣಕಾಸು ಯೋಜನೆ ಕೋರ್ಸ್ ನೋಡಿ (PiP ವೀಡಿಯೊ)',
    },
    ctaRoute: '/academy#course-video',
  },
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
        en: 'Unlock all 10 Fundamental Scans, live Research Calls, and daily 8:30 AM Kannada & English Morning Pulse audio.',
        kn: 'ಎಲ್ಲಾ 10 ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು, ಲೈವ್ ರಿಸರ್ಚ್ ಕಾಲ್ಸ್ ಮತ್ತು ದೈನಂದಿನ ಬೆಳಗ್ಗೆ 8:30 ಆಡಿಯೋ ಅನ್‌ಲಾಕ್ ಮಾಡಿ.',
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
      en: 'Unlock Full Research Calls & All 10 Fundamental Scans',
      kn: 'ಸಂಪೂರ್ಣ ರಿಸರ್ಚ್ ಕಾಲ್ಸ್ & ಎಲ್ಲಾ 10 ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್ ಅನ್‌ಲಾಕ್ ಮಾಡಿ',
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
        { en: 'All 10 Live Fundamental Scans (incl. BFSI criteria)', kn: 'ಎಲ್ಲಾ 10 ಲೈವ್ ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು (BFSI ಸೇರಿ)' },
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
        { en: 'All 10 Live Fundamental Scans + 3-Stock Side-by-Side Compare', kn: 'ಎಲ್ಲಾ 10 ಲೈವ್ ಸ್ಕ್ಯಾನ್‌ಗಳು + 3-ಸ್ಟಾಕ್ ತುಲನೆ' },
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

export const PREVIEW_DAILY_POLL = {
  id: 'poll-2026-12-20',
  date: '2026-12-20',
  question: 'Ahead of Q3 earnings, which fundamental metric do you check first before shortlisting a stock?',
  questionKn: 'Q3 ಫಲಿತಾಂಶಗಳ ಮುನ್ನ ಷೇರು ಆಯ್ಕೆ ಮಾಡುವಾಗ ನೀವು ಮೊದಲು ಯಾವ ಮೂಲಭೂತ ಅಂಶವನ್ನು ಪರಿಶೀಲಿಸುತ್ತೀರಿ?',
  options: [
    {
      id: 'opt-cfo',
      label: 'Operating Cash Flow / Net Profit Conversion',
      labelKn: 'ನಗದು ಹರಿವು / ನಿವ್ವಳ ಲಾಭ ಅನುಪಾತ (CFO/PAT)',
      votes: 148,
    },
    {
      id: 'opt-margin',
      label: 'Operating Margin & Return on Equity',
      labelKn: 'ಆಪರೇಟಿಂಗ್ ಮಾರ್ಜಿನ್ & ROE',
      votes: 114,
    },
    {
      id: 'opt-bfsi',
      label: 'Bank / NBFC Asset Quality (NNPA & P/B)',
      labelKn: 'ಬ್ಯಾಂಕ್ / NBFC ಆಸ್ತಿ ಗುಣಮಟ್ಟ (NNPA & P/B)',
      votes: 92,
    },
    {
      id: 'opt-debt',
      label: 'Debt Reduction & Valuation Discipline (P/E)',
      labelKn: 'ಸಾಲ ಕಡಿತ & ಮೌಲ್ಯಮಾಪನ ಶಿಸ್ತು (P/E)',
      votes: 66,
    },
  ],
  totalVotes: 420,
  userVoteOptionId: null,
  streakCount: 1,
  freezeAvailable: true,
  freezeUsedThisMonth: false,
  explanation:
    'Disciplined investors pair cash-flow quality with valuation discipline rather than chasing headline profit spikes.',
  explanationKn:
    'ಶಿಸ್ತುಬದ್ಧ ಹೂಡಿಕೆದಾರರು ಕೇವಲ ಲಾಭದ ಜಿಗಿತವಲ್ಲದೆ ನಗದು ಹರಿವು ಮತ್ತು ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನವನ್ನು ಪರಿಶೀಲಿಸುತ್ತಾರೆ.',
};

export const PREVIEW_COMMUNITY_QA = [
  {
    id: 'qa-2026-w51-1',
    question:
      'How should a salaried family split monthly savings between emergency fund, index funds, and direct equities?',
    questionKn:
      'ವೇತನದಾರ ಕುಟುಂಬವು ಮಾಸಿಕ ಉಳಿತಾಯವನ್ನು ತುರ್ತು ನಿಧಿ, ಇಂಡೆಕ್ಸ್ ಫಂಡ್ ಮತ್ತು ನೇರ ಈಕ್ವಿಟಿ ನಡುವೆ ಹೇಗೆ ಹಂಚಬೇಕು?',
    askedBy: 'Prashanth H.',
    city: 'Mysuru',
    category: 'Financial Planning',
    answeredAt: '2026-12-19',
    answerText:
      'First ring-fence 6 months of household expenses in a liquid fund and ensure adequate term + family floater health insurance. Only surplus money not needed for the next 5+ years belongs in equities — beginners can build a core index/mutual-fund base before allocating 20–30% to direct research-backed equities.',
    answerTextKn:
      'ಮೊದಲು 6 ತಿಂಗಳ ಕುಟುಂಬ ಖರ್ಚನ್ನು ತುರ್ತು ನಿಧಿಯಲ್ಲಿ ಇರಿಸಿ ಮತ್ತು ಸೂಕ್ತ ಟರ್ಮ್ + ಆರೋಗ್ಯ ವಿಮೆ ಮಾಡಿಸಿ. ಮುಂದಿನ 5+ ವರ್ಷ ಅಗತ್ಯವಿಲ್ಲದ ಹೆಚ್ಚುವರಿ ಹಣವನ್ನು ಮಾತ್ರ ಈಕ್ವಿಟಿಯಲ್ಲಿ ಹೂಡಿಕೆ ಮಾಡಿ.',
    answerAudioUrl: 'tidi://qa-audio/qa-2026-w51-1',
    answerDurationSec: 72,
    upvotes: 64,
    userUpvoted: false,
    featured: true,
    isAnswered: true,
  },
  {
    id: 'qa-2026-w51-2',
    question:
      'Why do TIDI Fundamental Scans use P/B and ROA for Banks & NBFCs instead of Debt-to-Equity?',
    questionKn:
      'TIDI ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳಲ್ಲಿ ಬ್ಯಾಂಕ್ ಮತ್ತು NBFC ಗಳಿಗೆ Debt-to-Equity ಬದಲು P/B ಮತ್ತು ROA ಏಕೆ ಬಳಸಲಾಗುತ್ತದೆ?',
    askedBy: 'Kavitha R.',
    city: 'Bengaluru',
    category: 'BFSI Analysis',
    answeredAt: '2026-12-18',
    answerText:
      'For a bank or NBFC, customer deposits and borrowings are raw material rather than corporate debt. Applying a non-financial Debt-to-Equity filter wrongly rejects every healthy bank. Instead, evaluate Price-to-Book against ROE, Return on Assets (ROA), Net NPA stability, and provision coverage.',
    answerTextKn:
      'ಬ್ಯಾಂಕ್ ಅಥವಾ NBFC ಗೆ ಠೇವಣಿಗಳು ಮತ್ತು ಸಾಲಗಳು ಕಚ್ಚಾ ವಸ್ತುಗಳಾಗಿವೆ. ಆದ್ದರಿಂದ ಸಾಮಾನ್ಯ Debt-to-Equity ಬದಲು P/B, ROA, Net NPA ಮತ್ತು ಪ್ರಾವಿಷನ್ ಕವರೇಜ್ ಆಧಾರದ ಮೇಲೆ ಬ್ಯಾಂಕುಗಳನ್ನು ಅಳೆಯಬೇಕು.',
    answerAudioUrl: 'tidi://qa-audio/qa-2026-w51-2',
    answerDurationSec: 65,
    upvotes: 51,
    userUpvoted: false,
    featured: true,
    isAnswered: true,
  },
  {
    id: 'qa-2026-w51-3',
    question:
      'What are the top red flags to check before averaging down on a stock that has fallen 35%?',
    questionKn:
      '35% ಕುಸಿದ ಷೇರಿನಲ್ಲಿ ಮತ್ತೆ ಹೂಡಿಕೆ (averaging down) ಮಾಡುವ ಮುನ್ನ ಯಾವ ರೆಡ್-ಫ್ಲ್ಯಾಗ್‌ಗಳನ್ನು ಪರಿಶೀಲಿಸಬೇಕು?',
    askedBy: 'Naveen B.',
    city: 'Kalaburagi',
    category: 'Risk Discipline',
    answeredAt: '2026-12-17',
    answerText:
      'Never average down purely because a stock looks cheaper than its 52-week high. Check whether trailing EPS is deteriorating, receivables or debt are jumping faster than sales, promoter pledges rose, or governance disclosures changed. Add only when the underlying business thesis remains intact.',
    answerTextKn:
      '52-ವಾರದ ಗರಿಷ್ಠಕ್ಕಿಂತ ಕಡಿಮೆ ಇದೆ ಎಂಬ ಕಾರಣಕ್ಕೆ ಮಾತ್ರ ಷೇರು ಖರೀದಿಸಬೇಡಿ. ಲಾಭದ ಕುಸಿತ, ಸಾಲದ ಹೆಚ್ಚಳ, ಪ್ರಮೋಟರ್ ಪ್ಲೆಡ್ಜ್ ಅಥವಾ ಆಡಳಿತ ಸಮಸ್ಯೆಗಳಿವೆಯೇ ಎಂದು ಮೊದಲು ಪರಿಶೀಲಿಸಿ.',
    answerAudioUrl: 'tidi://qa-audio/qa-2026-w51-3',
    answerDurationSec: 78,
    upvotes: 47,
    userUpvoted: false,
    featured: true,
    isAnswered: true,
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
