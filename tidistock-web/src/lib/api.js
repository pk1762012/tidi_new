/**
 * Clean REST client for `tidi_Front_back` public & authenticated endpoints.
 *
 * SECURITY & DATA INTEGRITY RULES:
 * - Zero API secrets or client-side HMAC/JWT signing in the browser bundle.
 * - Uses only public `VITE_TIDI_API_URL` and optional user session Bearer token.
 * - Model Portfolios, Recommendations, Fundamental Scans, and Academy Catalog
 *   NEVER fall back to fake/invented portfolios or hardcoded stock symbols.
 *   When an endpoint is temporarily unreachable, they return empty lists with
 *   `isUnavailable: true` so the UI renders a clean retry/unavailable state.
 */

import {
  FINANCIAL_PLANNING_COURSE_PREVIEW,
  PREVIEW_APP_CONFIG,
  PREVIEW_BRIEFING,
  PREVIEW_COMMUNITY_QA,
  PREVIEW_DAILY_POLL,
  PREVIEW_INSIGHT_CARDS,
} from '../data/previewData';
import { getAttributionPayload } from './attribution';

export const API_BASE_URL = (
  import.meta.env?.VITE_TIDI_API_URL || 'https://api.tidistock.com/api'
).replace(/\/+$/, '');

export const PUBLIC_WEB_URL = (
  import.meta.env?.VITE_PUBLIC_WEB_URL ||
  (typeof window !== 'undefined' ? window.location.origin : 'https://tidistock.com')
).replace(/\/+$/, '');

export function hasUserAuthToken() {
  try {
    return Boolean(
      typeof window !== 'undefined' && window.localStorage.getItem('tidi_user_token'),
    );
  } catch {
    return false;
  }
}

export function getVisitorKey() {
  const KEY = 'tidi_visitor_key_v1';
  try {
    if (typeof window !== 'undefined') {
      const existing = window.localStorage.getItem(KEY);
      if (existing) return existing;
      const created = `v_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
      window.localStorage.setItem(KEY, created);
      return created;
    }
  } catch {
    // ignore
  }
  return 'v_guest_fallback';
}

function getAuthHeaders() {
  try {
    const token =
      typeof window !== 'undefined' ? window.localStorage.getItem('tidi_user_token') : null;
    if (token) {
      return { Authorization: `Bearer ${token}` };
    }
  } catch {
    // ignore
  }
  return {};
}

async function fetchJson(path, { method = 'GET', body, timeoutMs = 8000 } = {}) {
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null;

  try {
    const response = await fetch(`${API_BASE_URL}${path}`, {
      method,
      headers: {
        'Content-Type': 'application/json',
        ...getAuthHeaders(),
      },
      body: body ? JSON.stringify(body) : undefined,
      signal: controller?.signal,
    });

    if (!response.ok) {
      const errData = await response.json().catch(() => ({}));
      const err = new Error(errData?.error || errData?.message || `HTTP ${response.status}`);
      err.status = response.status;
      err.data = errData;
      throw err;
    }

    return await response.json();
  } finally {
    if (timer) clearTimeout(timer);
  }
}

function toFiniteNumber(value) {
  if (value === null || value === undefined || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function slugify(value, fallback) {
  const s = String(value || '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  return s || fallback;
}

// ==================== STRICT PAYWALL & NORMALIZATION HELPERS ====================

/**
 * Strict paywall gate for Model Portfolios.
 * A portfolio's constituents and charts are ONLY visible when the backend
 * explicitly marks it subscribed, unlocked, and returns non-empty constituents.
 */
export function isPortfolioUnlocked(portfolio) {
  return Boolean(
    portfolio &&
      portfolio.isSubscribed === true &&
      portfolio.isLocked !== true &&
      Array.isArray(portfolio.constituents) &&
      portfolio.constituents.length > 0,
  );
}

/**
 * Strict paywall gate for Equity Research Recommendations.
 * Locked whenever backend marks `isLocked: true` OR omits `stockSymbol`.
 */
export function isRecommendationLocked(rec) {
  return !rec || Boolean(rec.isLocked) || !String(rec.stockSymbol || '').trim();
}

/**
 * Normalize `GET /api/model-portfolios` response (`{ portfolios, isPro }` or `{ data: { portfolios, isPro } }`).
 * Never leaks constituents for locked or unsubscribed portfolios.
 */
export function normalizeModelPortfoliosResponse(raw) {
  const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
  const rawList = Array.isArray(payload)
    ? payload
    : Array.isArray(payload?.portfolios)
      ? payload.portfolios
      : Array.isArray(raw?.data)
        ? raw.data
        : [];

  const isPro = Boolean(payload?.isPro);

  const portfolios = rawList
    .filter((item) => item && typeof item === 'object')
    .map((p, idx) => {
      const name = String(p.name || p.model_name || p.planName || p.title || 'Model Portfolio').trim();
      const id = String(p.id || p._id || p.planId || slugify(name, `portfolio-${idx}`));
      const slug = String(p.slug || slugify(name, id));
      const isSubscribed = Boolean(p.isSubscribed);
      const isLocked = p.isLocked !== undefined ? Boolean(p.isLocked) : !isSubscribed;
      const allowConstituents = isSubscribed && !isLocked;

      const rawConstituents =
        allowConstituents && Array.isArray(p.constituents) ? p.constituents : [];

      const constituents = rawConstituents
        .filter((c) => c && typeof c === 'object' && String(c.symbol || c.stockSymbol || c.tradingSymbol || '').trim())
        .map((c) => ({
          symbol: String(c.symbol || c.stockSymbol || c.tradingSymbol).trim().toUpperCase(),
          name: String(c.name || c.companyName || c.stockName || c.symbol || '').trim(),
          sector: String(c.sector || '').trim(),
          weightPct: toFiniteNumber(c.weightPct ?? c.weight ?? c.allocation ?? c.percentage),
          exchange: String(c.exchange || 'NSE').trim().toUpperCase(),
          price: toFiniteNumber(c.price ?? c.ltp ?? c.cmp),
          action: String(c.action || c.status || 'CORE').trim().toUpperCase(),
        }));

      const onetimeOptions = Array.isArray(p.onetimeOptions) ? p.onetimeOptions : [];
      const minInvestment = toFiniteNumber(
        p.minInvestment ?? p.min_investment ?? p.minCapital ?? p.indicativeCapital,
      );

      return {
        id,
        slug,
        planId: p.planId || p._id || p.id || null,
        name,
        description: String(p.description || p.objective || p.overview || p.summary || '').trim(),
        category: String(p.category || p.strategyType || p.segment || 'Model Portfolio').trim(),
        riskProfile: String(p.riskProfile || p.risk_profile || p.riskLevel || 'Moderate-High').trim(),
        rebalanceFrequency: String(
          p.rebalanceFrequency || p.rebalance_frequency || p.frequency || 'Periodic',
        ).trim(),
        horizon: String(p.horizon || p.suggestedHorizon || p.duration || '').trim(),
        minInvestment,
        minInvestmentDisplay:
          minInvestment !== null
            ? `₹${Math.round(minInvestment).toLocaleString('en-IN')}`
            : typeof p.minInvestment === 'string' && p.minInvestment.trim()
              ? p.minInvestment.trim()
              : null,
        stockCount: toFiniteNumber(p.stockCount ?? p.constituentCount) ?? (constituents.length || null),
        onetimeOptions,
        isSubscribed,
        isLocked: !allowConstituents,
        constituents,
        rebalanceLog: Array.isArray(p.rebalanceLog) ? p.rebalanceLog : [],
      };
    });

  return { portfolios, isPro };
}

/**
 * Normalize `GET /api/recommendations` response (`{ recommendations, total, liveCount, closedCount, isPro }`).
 * Strictly strips symbol & prices if `isLocked` or `stockSymbol` is missing.
 */
export function normalizeRecommendationsResponse(raw) {
  const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
  const rawList = Array.isArray(payload)
    ? payload
    : Array.isArray(payload?.recommendations)
      ? payload.recommendations
      : Array.isArray(raw?.data)
        ? raw.data
        : [];

  const recommendations = rawList
    .filter((item) => item && typeof item === 'object')
    .map((r, idx) => {
      const rawStatus = String(r.status || r.stockRecommendationStatus || 'LIVE').trim().toUpperCase();
      const rawSymbol = String(r.stockSymbol || r.symbol || '').trim().toUpperCase();
      const isLocked = Boolean(r.isLocked) || !rawSymbol;

      return {
        id: String(r.id || r._id || `rec-${idx}`),
        status: rawStatus,
        type: String(r.type || r.horizon || 'LONG_TERM').trim().toUpperCase(),
        startDate: r.startDate || r.publishedAt || r.dateCreated || null,
        closedDate: r.closedDate || null,
        isLocked,
        stockSymbol: isLocked ? null : rawSymbol,
        stockName: isLocked ? null : String(r.stockName || r.companyName || rawSymbol).trim(),
        exchange: String(r.exchange || 'NSE').trim().toUpperCase(),
        triggerPrice: isLocked ? null : toFiniteNumber(r.triggerPrice),
        targetPrice: isLocked ? null : toFiniteNumber(r.targetPrice),
        stopLoss: isLocked ? null : toFiniteNumber(r.stopLoss),
        bookedPrice: isLocked ? null : toFiniteNumber(r.bookedPrice),
      };
    });

  const liveCount =
    toFiniteNumber(payload?.liveCount) ??
    recommendations.filter((r) => r.status === 'LIVE').length;
  const closedCount =
    toFiniteNumber(payload?.closedCount) ??
    recommendations.filter((r) => r.status !== 'LIVE').length;

  return {
    recommendations,
    total: toFiniteNumber(payload?.total) ?? recommendations.length,
    liveCount,
    closedCount,
    isPro: Boolean(payload?.isPro),
  };
}

/**
 * Normalize `GET /api/fundamental-scans` response.
 * Directly preserves `scansData.scans` structure returned by `tidi_Front_back`.
 */
export function normalizeFundamentalScansResponse(raw) {
  const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw || {};
  const rawScans = Array.isArray(payload.scans) ? payload.scans : [];

  const scans = rawScans
    .filter((s) => s && typeof s === 'object')
    .map((s, idx) => {
      const id = String(s.id || s.slug || `scan-${idx}`);
      const slug = String(s.slug || s.id || `scan-${idx}`);
      const isFree = Boolean(s.isFree);
      const locked = s.locked !== undefined ? Boolean(s.locked) : !isFree && !payload.isPro;

      const stocks =
        !locked && Array.isArray(s.stocks)
          ? s.stocks
              .filter((st) => st && typeof st === 'object')
              .map((st) => {
                const rawSym = String(st.symbol || '').trim();
                const displaySymbol = String(
                  st.displaySymbol || rawSym.replace(/\.(NS|BO)$/i, ''),
                )
                  .trim()
                  .toUpperCase();
                const m = st.metrics || {};
                const sectorGroup =
                  st.sectorGroup === 'BANK_NBFC_INSURER' ? 'BANK_NBFC_INSURER' : 'NON_FINANCIAL';
                const peRatio = toFiniteNumber(m.peRatio);
                const earningsYieldPct =
                  toFiniteNumber(m.earningsYieldPct) ??
                  (peRatio !== null && peRatio > 0
                    ? Math.round((100 / peRatio) * 100) / 100
                    : null);

                return {
                  symbol: rawSym || displaySymbol,
                  displaySymbol,
                  companyName: String(st.companyName || st.name || displaySymbol).trim(),
                  sector: st.sector ? String(st.sector).trim() : null,
                  industry: st.industry ? String(st.industry).trim() : null,
                  sectorGroup,
                  metrics: {
                    peRatio,
                    pbRatio: toFiniteNumber(m.pbRatio),
                    eps: toFiniteNumber(m.eps),
                    beta: toFiniteNumber(m.beta),
                    dividendYieldPct: toFiniteNumber(m.dividendYieldPct),
                    earningsYieldPct,
                    marketCapCr: toFiniteNumber(m.marketCapCr),
                    yearHigh: toFiniteNumber(m.yearHigh),
                    yearLow: toFiniteNumber(m.yearLow),
                  },
                  whyQualified: Array.isArray(st.whyQualified)
                    ? st.whyQualified.map((w) => String(w))
                    : st.whyQualified
                      ? [String(st.whyQualified)]
                      : [],
                  risks: Array.isArray(st.risks)
                    ? st.risks.map((r) => String(r))
                    : st.risks
                      ? [String(st.risks)]
                      : [],
                  dataDate: st.dataDate || payload.dataDate || null,
                  score: toFiniteNumber(st.score),
                };
              })
          : [];

      const criteriaSummary = {
        nonFinancial: Array.isArray(s.criteriaSummary?.nonFinancial)
          ? s.criteriaSummary.nonFinancial
          : [],
        bankNbfcInsurer: Array.isArray(s.criteriaSummary?.bankNbfcInsurer)
          ? s.criteriaSummary.bankNbfcInsurer
          : [],
      };

      const derivedSectors = Array.from(
        new Set(stocks.map((st) => st.sector).filter(Boolean)),
      ).sort((a, b) => a.localeCompare(b));
      const availableSectors =
        Array.isArray(s.availableSectors) && s.availableSectors.length > 0
          ? s.availableSectors.map((sec) => String(sec).trim()).filter(Boolean)
          : derivedSectors;
      const filterSpecs = Array.isArray(s.filterSpecs) ? s.filterSpecs : [];

      return {
        id,
        slug,
        name: String(s.name || slug).trim(),
        nameKn: String(s.nameKn || s.name || slug).trim(),
        description: String(s.description || '').trim(),
        descriptionKn: String(s.descriptionKn || s.description || '').trim(),
        category: String(s.category || 'quality').trim(),
        isFree,
        locked,
        supportsFinancialCriteria: Boolean(s.supportsFinancialCriteria),
        criteriaSummary,
        availableSectors,
        filterSpecs,
        totalMatches: toFiniteNumber(s.totalMatches) ?? stocks.length,
        teaserCount: toFiniteNumber(s.teaserCount) ?? stocks.length,
        stocks,
        blurredPreview: Array.isArray(s.blurredPreview) ? s.blurredPreview : [],
      };
    });

  return {
    dataStatus: payload.dataStatus || (scans.length > 0 ? 'ok' : 'empty'),
    totalUniverseEvaluated: toFiniteNumber(payload.totalUniverseEvaluated) ?? 0,
    isPro: Boolean(payload.isPro),
    freeScanCount:
      toFiniteNumber(payload.freeScanCount) ?? scans.filter((s) => s.isFree).length,
    proScanCount:
      toFiniteNumber(payload.proScanCount) ?? scans.filter((s) => !s.isFree).length,
    dataDate: payload.dataDate || null,
    noAutoBuyDisclaimer: payload.noAutoBuyDisclaimer || null,
    scans,
  };
}

/**
 * Normalize `GET /api/academy/catalog` response (`{ courses, branches }`).
 */
export function normalizeAcademyCatalogResponse(raw) {
  const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw || {};
  const courses = (Array.isArray(payload.courses) ? payload.courses : [])
    .filter((c) => c && typeof c === 'object')
    .map((c, idx) => ({
      id: String(c.id || c._id || `course-${idx}`),
      name: String(c.name || 'Financial Planning Course').trim(),
      bookingPrice: toFiniteNumber(c.bookingPrice),
      price: toFiniteNumber(c.price),
      actualPrice: toFiniteNumber(c.actualPrice),
      description: c.description ? String(c.description).trim() : '',
    }));

  const branches = (Array.isArray(payload.branches) ? payload.branches : [])
    .filter((b) => b && typeof b === 'object')
    .map((b, idx) => ({
      id: String(b.id || b._id || `branch-${idx}`),
      name: String(b.name || 'Karnataka Branch').trim(),
      address: String(b.address || '').trim(),
      phoneNumbers: Array.isArray(b.phoneNumbers)
        ? b.phoneNumbers.map((p) => String(p).trim()).filter(Boolean)
        : typeof b.phoneNumbers === 'string' && b.phoneNumbers.trim()
          ? [b.phoneNumbers.trim()]
          : [],
      mapLink: b.mapLink ? String(b.mapLink).trim() : null,
    }));

  return {
    courses,
    branches,
    coursePreview: FINANCIAL_PLANNING_COURSE_PREVIEW,
  };
}

// ==================== ENDPOINT FETCHERS ====================

export async function fetchAppConfig() {
  try {
    const data = await fetchJson('/app-config');
    return {
      data: {
        ...PREVIEW_APP_CONFIG,
        ...(data?.data || data || {}),
      },
      isPreview: false,
    };
  } catch {
    return { data: PREVIEW_APP_CONFIG, isPreview: true };
  }
}

export async function fetchLatestBriefing() {
  try {
    const data = await fetchJson('/briefing/latest');
    return { data: data?.data || data, isPreview: false };
  } catch {
    return { data: PREVIEW_BRIEFING, isPreview: true };
  }
}

export async function fetchFundamentalScans() {
  try {
    const raw = await fetchJson('/fundamental-scans');
    const normalized = normalizeFundamentalScansResponse(raw);
    return { data: normalized, isUnavailable: false, isPreview: false };
  } catch {
    return {
      data: {
        dataStatus: 'unavailable',
        totalUniverseEvaluated: 0,
        isPro: false,
        freeScanCount: 0,
        proScanCount: 0,
        dataDate: null,
        noAutoBuyDisclaimer: null,
        scans: [],
      },
      isUnavailable: true,
      isPreview: false,
    };
  }
}

export async function fetchLatestInsightCards() {
  try {
    const data = await fetchJson('/insight-cards/latest');
    const cards = Array.isArray(data) ? data : data?.cards || data?.data?.cards || data?.data;
    if (Array.isArray(cards) && cards.length > 0) {
      return { data: cards, isPreview: false };
    }
    return { data: PREVIEW_INSIGHT_CARDS, isPreview: true };
  } catch {
    return { data: PREVIEW_INSIGHT_CARDS, isPreview: true };
  }
}

export async function fetchSubscriptionPrices() {
  try {
    const data = await fetchJson('/user/subscription_prices');
    const tiers = data?.tiers || data?.data || data;
    if (Array.isArray(tiers) && tiers.length > 0) {
      return { data: tiers, isPreview: false };
    }
    return { data: PREVIEW_APP_CONFIG.subscriptionTiers, isPreview: true };
  } catch {
    return { data: PREVIEW_APP_CONFIG.subscriptionTiers, isPreview: true };
  }
}

export async function fetchModelPortfolios() {
  try {
    const raw = await fetchJson('/model-portfolios');
    const normalized = normalizeModelPortfoliosResponse(raw);
    return {
      data: normalized.portfolios,
      isPro: normalized.isPro,
      isUnavailable: false,
      isPreview: false,
    };
  } catch {
    return {
      data: [],
      isPro: false,
      isUnavailable: true,
      isPreview: false,
    };
  }
}

export async function fetchRecommendations() {
  try {
    const raw = await fetchJson('/recommendations');
    const normalized = normalizeRecommendationsResponse(raw);
    return {
      data: normalized.recommendations,
      meta: {
        total: normalized.total,
        liveCount: normalized.liveCount,
        closedCount: normalized.closedCount,
        isPro: normalized.isPro,
      },
      isUnavailable: false,
      isPreview: false,
    };
  } catch {
    return {
      data: [],
      meta: { total: 0, liveCount: 0, closedCount: 0, isPro: false },
      isUnavailable: true,
      isPreview: false,
    };
  }
}

export async function fetchAcademyData() {
  try {
    const raw = await fetchJson('/academy/catalog');
    const normalized = normalizeAcademyCatalogResponse(raw);
    return {
      data: normalized,
      isUnavailable: false,
      isPreview: false,
    };
  } catch {
    return {
      data: {
        courses: [],
        branches: [],
        coursePreview: FINANCIAL_PLANNING_COURSE_PREVIEW,
      },
      isUnavailable: true,
      isPreview: false,
    };
  }
}

/**
 * Validate subscription coupon server-side (falls back to preview coupon rules offline).
 */
export async function validateSubscriptionCoupon({ type, couponCode, baseAmount }) {
  const normalized = String(couponCode || '').trim().toUpperCase();
  if (!normalized) {
    return { valid: false, error: 'Please enter a coupon code.' };
  }

  try {
    const data = await fetchJson('/user/validate_subscription_coupon', {
      method: 'POST',
      body: { type, couponCode: normalized },
    });
    return {
      valid: true,
      couponCode: normalized,
      discountType: data.discountType,
      discountValue: data.discountValue,
      originalAmount: data.originalAmount ?? baseAmount,
      discountedAmount: data.discountedAmount ?? baseAmount,
      label: data.label || `${normalized} applied`,
      isPreview: false,
    };
  } catch (err) {
    if (err.status === 400 && err.message) {
      return { valid: false, error: err.message };
    }
    const coupon = PREVIEW_APP_CONFIG.coupons[normalized];
    if (!coupon) {
      return {
        valid: false,
        error: 'Invalid code. Try YTKANNADA, KALABURAGI, ECITYBLR, or TIDI50.',
      };
    }
    if (coupon.minOrderInr && baseAmount < coupon.minOrderInr) {
      return {
        valid: false,
        error: `${normalized} requires a minimum plan value of ₹${coupon.minOrderInr}.`,
      };
    }
    const discountAmount =
      coupon.discountType === 'percent'
        ? Math.round((baseAmount * coupon.discountValue) / 100)
        : coupon.discountValue;
    const discountedAmount = Math.max(1, baseAmount - discountAmount);
    return {
      valid: true,
      couponCode: normalized,
      discountType: coupon.discountType,
      discountValue: coupon.discountValue,
      originalAmount: baseAmount,
      discountedAmount,
      label: coupon.label,
      isPreview: true,
    };
  }
}

/**
 * Sync first-party `_rch_ads` attribution to backend `/api/user/attribution`
 * (only when consent has been granted).
 */
export async function syncUserAttribution(eventName = 'web_visit', extra = {}) {
  const attrPayload = getAttributionPayload();
  if (!attrPayload.consent_granted) {
    return { synced: false, reason: 'consent_not_granted' };
  }

  try {
    const data = await fetchJson('/user/attribution', {
      method: 'POST',
      body: {
        event: eventName,
        ...attrPayload,
        ...extra,
      },
      timeoutMs: 3500,
    });
    return { synced: true, data };
  } catch {
    return { synced: false, previewLogged: true, payload: attrPayload };
  }
}

/**
 * Create a Razorpay subscription order on `tidi_Front_back` with `_rch_ads` attribution
 * attached so Bridge C forwards real INR conversions to ReachOva Meta CAPI & Google Ads.
 */
export async function createSubscriptionOrder({
  tierCode,
  couponCode,
  customerName,
  customerEmail,
  customerPhone,
  expectedAmountInr,
}) {
  const attributionPayload = getAttributionPayload();
  try {
    const data = await fetchJson(`/user/create_subscription_order/${encodeURIComponent(tierCode)}`, {
      method: 'POST',
      body: {
        couponCode: couponCode || undefined,
        customer: {
          name: customerName,
          email: customerEmail,
          phone: customerPhone,
        },
        attributionPayload,
      },
      timeoutMs: 6000,
    });
    return {
      isPreview: false,
      orderId: data.orderId || data.id || data.order_id,
      keyId: data.keyId || data.razorpayKeyId || data.key,
      amountPaise: data.amount || Math.round(expectedAmountInr * 100),
      currency: data.currency || 'INR',
      attributionAttached: attributionPayload.consent_granted,
    };
  } catch (err) {
    // Never fake a successful checkout in production: a failed order used to
    // fall back to a "preview" success that unlocked Pro with no payment.
    // The preview path is kept for local development only.
    if (!import.meta.env.DEV) {
      if (err?.status === 401 || err?.status === 403) {
        const e = new Error(
          'Online Pro checkout needs your TIDI Wealth account. Please subscribe in the TIDI Wealth app.',
        );
        e.code = 'SIGN_IN_REQUIRED';
        throw e;
      }
      throw new Error(err?.message && !/^HTTP \d+$/.test(err.message)
        ? err.message
        : 'Unable to start checkout right now. Please try again in a few minutes.');
    }
    return {
      isPreview: true,
      orderId: `order_preview_${Date.now()}`,
      keyId: null,
      amountPaise: Math.round(expectedAmountInr * 100),
      currency: 'INR',
      attributionAttached: attributionPayload.consent_granted,
      attributionPayload,
    };
  }
}

/**
 * Register for a Karnataka Investor Meeting / Workshop natively (replacing raw Google Forms)
 * with `_rch_ads` attribution and explicit user consent checkbox attached.
 */
export async function registerWorkshopLead(formData) {
  const attributionPayload = getAttributionPayload();
  const payload = {
    branchId: formData.branchId,
    workshopId: formData.workshopId || formData.branchId,
    city: formData.city,
    name: formData.name,
    phone: formData.phone,
    email: formData.email,
    preferredLanguage: formData.preferredLanguage,
    experienceLevel: formData.experienceLevel,
    consentAccepted: Boolean(formData.consentAccepted),
    attributionPayload,
    source: 'tidistock_web_native_form',
  };

  try {
    const data = await fetchJson('/workshop/register_offline', {
      method: 'POST',
      body: payload,
      timeoutMs: 5000,
    });
    return {
      ok: true,
      isPreview: false,
      registrationRef: data?.id || data?.registrationId || `TIDI-WS-${Date.now().toString().slice(-6)}`,
      attributionAttached: attributionPayload.consent_granted,
    };
  } catch {
    return {
      ok: true,
      isPreview: true,
      registrationRef: `TIDI-WS-${Date.now().toString().slice(-6)}`,
      attributionAttached: attributionPayload.consent_granted,
      payload,
    };
  }
}

/**
 * Register offline interest for a Financial Planning Course (SEBI-compliant separation
 * from SEBI RA Razorpay account).
 */
export async function registerCourseLead(formData) {
  const attributionPayload = getAttributionPayload();
  const payload = {
    courseId: formData.courseId || 'course-fp-kn-en',
    branchId: formData.branchId || 'online-karnataka',
    name: formData.name,
    phone: formData.phone,
    email: formData.email,
    preferredLanguage: formData.preferredLanguage || 'kn',
    attributionPayload,
  };

  try {
    await fetchJson(
      `/user/register_course_offline/${encodeURIComponent(payload.courseId)}/${encodeURIComponent(payload.branchId)}`,
      {
        method: 'POST',
        body: payload,
        timeoutMs: 5000,
      },
    );
    return { ok: true, isPreview: false, ref: `TIDI-FP-${Date.now().toString().slice(-6)}` };
  } catch {
    return { ok: true, isPreview: true, ref: `TIDI-FP-${Date.now().toString().slice(-6)}` };
  }
}

/**
 * Fetch historical OHLCV candles for a cash NSE/BSE stock from the backend proxy.
 *   GET /api/stock-chart/candles/<symbol>?exchange=NSE|BSE&interval=day|week|15minute
 * Never throws; returns a structured object with `candles` and an optional `reason`
 * when offline or unavailable.
 */
export async function getStockCandles(symbol, exchange = 'NSE', interval = 'day') {
  const sym = String(symbol || '').trim().toUpperCase();
  if (!sym) {
    return {
      symbol: '',
      exchange,
      interval,
      candles: [],
      reason: 'unknown_symbol',
      isPreview: false,
      error: false,
    };
  }

  const qs = new URLSearchParams({ exchange, interval }).toString();
  try {
    const data = await fetchJson(`/stock-chart/candles/${encodeURIComponent(sym)}?${qs}`, {
      timeoutMs: 20000,
    });
    const payload = data?.data && Array.isArray(data.data.candles) ? data.data : data;
    return {
      ...(payload || {}),
      symbol: payload?.symbol || sym,
      exchange: payload?.exchange || exchange,
      interval: payload?.interval || interval,
      candles: Array.isArray(payload?.candles) ? payload.candles : [],
      reason: payload?.reason || null,
      isPreview: false,
      error: false,
    };
  } catch (err) {
    const isOffline = !err?.status;
    return {
      symbol: sym,
      exchange,
      interval,
      candles: [],
      reason: isOffline ? 'offline_unavailable' : 'request_failed',
      isPreview: isOffline,
      error: !isOffline,
    };
  }
}

/**
 * Fetch NSE XBRL quarterly fundamentals and TTM EPS for a stock.
 *   GET /api/stock-chart/fundamentals/<symbol>
 * Never throws; returns a structured object with `quarters`, `latest`, `ttm_eps`,
 * and an optional `reason` when offline or unavailable.
 */
export async function getStockFundamentals(symbol) {
  const sym = String(symbol || '').trim().toUpperCase();
  if (!sym) {
    return {
      symbol: '',
      quarters: [],
      latest: null,
      ttm_eps: null,
      reason: 'unknown_symbol',
      isPreview: false,
      error: false,
    };
  }

  try {
    const data = await fetchJson(`/stock-chart/fundamentals/${encodeURIComponent(sym)}`, {
      timeoutMs: 20000,
    });
    const payload = data?.data && Array.isArray(data.data.quarters) ? data.data : data;
    return {
      ...(payload || {}),
      symbol: payload?.symbol || sym,
      quarters: Array.isArray(payload?.quarters) ? payload.quarters : [],
      latest: payload?.latest ?? null,
      ttm_eps: payload?.ttm_eps ?? null,
      reason: payload?.reason || null,
      isPreview: false,
      error: false,
    };
  } catch (err) {
    const isOffline = !err?.status;
    return {
      symbol: sym,
      quarters: [],
      latest: null,
      ttm_eps: null,
      reason: isOffline ? 'offline_unavailable' : 'request_failed',
      isPreview: isOffline,
      error: !isOffline,
    };
  }
}

// ==================== PHASE 2 & PHASE 3 ENGAGEMENT ENDPOINTS ====================

const LOCAL_POLL_STATE_KEY = 'tidi_daily_poll_state_v1';
const LOCAL_WATCHLIST_META_KEY = 'tidi_watchlist_meta_v1';
const LOCAL_ALERTS_KEY = 'tidi_alerts_v1';
const LOCAL_QA_UPVOTES_KEY = 'tidi_qa_upvotes_v1';

function readJsonStorage(key, fallback) {
  try {
    if (typeof window === 'undefined') return fallback;
    const raw = window.localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    return fallback;
  }
}

function writeJsonStorage(key, value) {
  try {
    if (typeof window !== 'undefined') {
      window.localStorage.setItem(key, JSON.stringify(value));
    }
  } catch {
    // ignore storage quota errors
  }
}

function normalizePollPayload(raw) {
  const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
  const poll = payload?.poll || payload;
  if (!poll || typeof poll !== 'object') return null;

  const rawOptions = Array.isArray(poll.options) ? poll.options : [];
  const totalFromOpts = rawOptions.reduce((sum, o) => sum + (toFiniteNumber(o.votes ?? o.count) ?? 0), 0);
  const totalVotes = toFiniteNumber(poll.totalVotes) ?? totalFromOpts;

  const options = rawOptions.map((o, idx) => {
    const votes = toFiniteNumber(o.votes ?? o.count) ?? 0;
    const pct =
      toFiniteNumber(o.pct ?? o.percentage) ??
      (totalVotes > 0 ? Math.round((votes / totalVotes) * 100) : 0);
    return {
      id: String(o.id || o.optionId || `opt-${idx}`),
      label: String(o.label || o.text || `Option ${idx + 1}`),
      labelKn: String(o.labelKn || o.textKn || o.label || o.text || `Option ${idx + 1}`),
      votes,
      pct,
    };
  });

  const streak = poll.streak || payload?.streak || {};

  return {
    id: String(poll.id || poll._id || 'poll-today'),
    date: String(poll.date || new Date().toISOString().slice(0, 10)),
    question: String(poll.question || poll.title || ''),
    questionKn: String(poll.questionKn || poll.titleKn || poll.question || poll.title || ''),
    options,
    totalVotes,
    userVoteOptionId: poll.userVoteOptionId || payload?.userVoteOptionId || null,
    streakCount:
      toFiniteNumber(poll.streakCount ?? streak.current ?? streak.count) ?? 1,
    freezeAvailable:
      poll.freezeAvailable !== undefined
        ? Boolean(poll.freezeAvailable)
        : streak.freezeAvailable !== undefined
          ? Boolean(streak.freezeAvailable)
          : true,
    freezeUsedThisMonth: Boolean(poll.freezeUsedThisMonth ?? streak.freezeUsedThisMonth),
    explanation: poll.explanation || poll.takeaway || '',
    explanationKn: poll.explanationKn || poll.takeawayKn || poll.explanation || '',
  };
}

function buildLocalFallbackPoll() {
  const localState = readJsonStorage(LOCAL_POLL_STATE_KEY, {});
  const base = PREVIEW_DAILY_POLL;
  const votedId = localState?.[base.id]?.optionId || null;
  const options = base.options.map((o) => {
    const votes = o.votes + (votedId === o.id ? 1 : 0);
    return { ...o, votes };
  });
  const totalVotes = options.reduce((sum, o) => sum + o.votes, 0);
  const withPct = options.map((o) => ({
    ...o,
    pct: totalVotes > 0 ? Math.round((o.votes / totalVotes) * 100) : 0,
  }));

  return {
    ...base,
    options: withPct,
    totalVotes,
    userVoteOptionId: votedId,
    streakCount: localState?.streakCount || (votedId ? 2 : base.streakCount),
    freezeAvailable: localState?.freezeAvailable ?? true,
    freezeUsedThisMonth: Boolean(localState?.freezeUsedThisMonth),
  };
}

export async function fetchTodayPoll() {
  const visitorKey = getVisitorKey();
  try {
    const raw = await fetchJson(`/polls/today?visitorKey=${encodeURIComponent(visitorKey)}`, {
      timeoutMs: 6000,
    });
    const normalized = normalizePollPayload(raw);
    if (normalized && normalized.options.length > 0) {
      return { data: normalized, isPreview: false };
    }
    return { data: buildLocalFallbackPoll(), isPreview: true };
  } catch {
    return { data: buildLocalFallbackPoll(), isPreview: true };
  }
}

export async function voteTodayPoll(pollId, optionId) {
  const visitorKey = getVisitorKey();
  try {
    const raw = await fetchJson(`/polls/${encodeURIComponent(pollId)}/vote`, {
      method: 'POST',
      body: { optionId, visitorKey },
      timeoutMs: 6000,
    });
    const normalized = normalizePollPayload(raw);
    if (normalized && normalized.options.length > 0) {
      return { data: { ...normalized, userVoteOptionId: normalized.userVoteOptionId || optionId }, isPreview: false };
    }
  } catch {
    // Graceful local preview fallback
  }

  const localState = readJsonStorage(LOCAL_POLL_STATE_KEY, {});
  const alreadyVoted = Boolean(localState?.[pollId]?.optionId);
  const nextStreak = alreadyVoted ? localState.streakCount || 2 : (localState.streakCount || 1) + 1;
  const nextState = {
    ...localState,
    streakCount: nextStreak,
    freezeAvailable: localState.freezeAvailable ?? true,
    [pollId]: { optionId, votedAt: new Date().toISOString() },
  };
  writeJsonStorage(LOCAL_POLL_STATE_KEY, nextState);
  return { data: buildLocalFallbackPoll(), isPreview: true };
}

function normalizeQaItem(item, idx = 0) {
  const localUpvotes = readJsonStorage(LOCAL_QA_UPVOTES_KEY, {});
  const id = String(item.id || item._id || `qa-${idx}`);
  const localDelta = localUpvotes[id] ? 1 : 0;
  return {
    id,
    question: String(item.question || item.questionEn || '').trim(),
    questionKn: String(item.questionKn || item.question || '').trim(),
    askedBy: String(item.askedBy || item.authorName || 'TIDI Investor').trim(),
    city: String(item.city || 'Karnataka').trim(),
    category: String(item.category || 'Fundamentals').trim(),
    answeredAt: item.answeredAt || item.updatedAt || item.createdAt || null,
    answerText: item.answerText || item.answer || item.answerEn || null,
    answerTextKn: item.answerTextKn || item.answerKn || item.answerText || item.answer || null,
    answerAudioUrl: item.answerAudioUrl || item.audioUrl || null,
    answerDurationSec: toFiniteNumber(item.answerDurationSec ?? item.durationSec) ?? 65,
    upvotes: (toFiniteNumber(item.upvotes ?? item.upvoteCount) ?? 0) + (item.userUpvoted ? 0 : localDelta),
    userUpvoted: Boolean(item.userUpvoted || localUpvotes[id]),
    featured: Boolean(item.featured),
    isAnswered: item.isAnswered !== undefined ? Boolean(item.isAnswered) : Boolean(item.answerText || item.answer),
  };
}

export async function fetchCommunityQa() {
  try {
    const raw = await fetchJson('/qa', { timeoutMs: 6000 });
    const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
    const rawList = Array.isArray(payload)
      ? payload
      : Array.isArray(payload?.items)
        ? payload.items
        : Array.isArray(payload?.questions)
          ? payload.questions
          : [];
    if (rawList.length > 0) {
      return {
        data: {
          items: rawList.map(normalizeQaItem),
          isPro: Boolean(payload?.isPro),
          weeklyFreeLimit: toFiniteNumber(payload?.weeklyFreeLimit) ?? 3,
        },
        isPreview: false,
      };
    }
  } catch {
    // Graceful preview fallback
  }

  return {
    data: {
      items: PREVIEW_COMMUNITY_QA.map(normalizeQaItem),
      isPro: false,
      weeklyFreeLimit: 3,
    },
    isPreview: true,
  };
}

export async function submitCommunityQuestion({ question, category = 'Fundamentals', city = 'Karnataka' }) {
  const cleanQuestion = String(question || '').trim();
  if (!cleanQuestion) {
    return { ok: false, error: 'Please write your question before submitting.' };
  }

  try {
    const raw = await fetchJson('/qa', {
      method: 'POST',
      body: { question: cleanQuestion, category, city },
      timeoutMs: 6000,
    });
    const payload = raw?.data || raw;
    const created = payload?.item || payload?.question || payload;
    return {
      ok: true,
      isPreview: false,
      item: normalizeQaItem({
        id: created?.id || `qa-live-${Date.now()}`,
        question: created?.question || cleanQuestion,
        questionKn: created?.questionKn || cleanQuestion,
        askedBy: created?.askedBy || 'You (TIDI Pro)',
        city: created?.city || city,
        category: created?.category || category,
        answeredAt: null,
        answerText: null,
        upvotes: 1,
        userUpvoted: true,
        isAnswered: false,
      }),
    };
  } catch (err) {
    if (err.status === 401 || err.status === 403) {
      return {
        ok: false,
        requiresPro: true,
        error: err.message || 'Pro subscription required to submit questions to Manoj.',
      };
    }
    return {
      ok: true,
      isPreview: true,
      item: normalizeQaItem({
        id: `qa-local-${Date.now()}`,
        question: cleanQuestion,
        questionKn: cleanQuestion,
        askedBy: 'You (TIDI Pro)',
        city,
        category,
        answeredAt: null,
        answerText: null,
        upvotes: 1,
        userUpvoted: true,
        isAnswered: false,
      }),
    };
  }
}

export async function upvoteCommunityQuestion(questionId) {
  const visitorKey = getVisitorKey();
  const localUpvotes = readJsonStorage(LOCAL_QA_UPVOTES_KEY, {});
  localUpvotes[questionId] = true;
  writeJsonStorage(LOCAL_QA_UPVOTES_KEY, localUpvotes);

  try {
    const raw = await fetchJson(`/qa/${encodeURIComponent(questionId)}/upvote`, {
      method: 'POST',
      body: { visitorKey },
      timeoutMs: 5000,
    });
    const payload = raw?.data || raw;
    return {
      ok: true,
      upvotes: toFiniteNumber(payload?.upvotes ?? payload?.upvoteCount),
      isPreview: false,
    };
  } catch {
    return { ok: true, upvotes: null, isPreview: true };
  }
}

export function normalizeWatchlistItem(item) {
  if (!item) return null;
  if (typeof item === 'string') {
    const sym = item.trim().toUpperCase();
    if (!sym) return null;
    return {
      symbol: sym,
      companyName: sym,
      sector: null,
      scanOrigin: null,
      notes: '',
      exchange: 'NSE',
      addedAt: new Date().toISOString().slice(0, 10),
    };
  }
  const sym = String(item.symbol || item.stockSymbol || item.displaySymbol || '')
    .replace(/\.(NS|BO)$/i, '')
    .trim()
    .toUpperCase();
  if (!sym) return null;
  return {
    symbol: sym,
    companyName: String(item.companyName || item.name || sym).trim(),
    sector: item.sector ? String(item.sector).trim() : null,
    scanOrigin: item.scanOrigin || item.sourceScan || null,
    notes: String(item.notes || '').trim(),
    exchange: String(item.exchange || 'NSE').trim().toUpperCase(),
    addedAt: item.addedAt || item.createdAt || new Date().toISOString().slice(0, 10),
  };
}

export async function fetchWatchlist() {
  const localMeta = readJsonStorage(LOCAL_WATCHLIST_META_KEY, []);
  if (!hasUserAuthToken()) {
    return {
      data: Array.isArray(localMeta) ? localMeta.map(normalizeWatchlistItem).filter(Boolean) : [],
      isAuthenticated: false,
      isPreview: true,
    };
  }

  try {
    const raw = await fetchJson('/watchlist', { timeoutMs: 6000 });
    const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
    const list = Array.isArray(payload)
      ? payload
      : Array.isArray(payload?.items)
        ? payload.items
        : Array.isArray(payload?.watchlist)
          ? payload.watchlist
          : [];
    const normalized = list.map(normalizeWatchlistItem).filter(Boolean);
    writeJsonStorage(LOCAL_WATCHLIST_META_KEY, normalized);
    return { data: normalized, isAuthenticated: true, isPreview: false };
  } catch {
    return {
      data: Array.isArray(localMeta) ? localMeta.map(normalizeWatchlistItem).filter(Boolean) : [],
      isAuthenticated: false,
      isPreview: true,
    };
  }
}

export async function saveWatchlistItem(item) {
  const normalized = normalizeWatchlistItem(item);
  if (!normalized) return { ok: false };

  const existing = readJsonStorage(LOCAL_WATCHLIST_META_KEY, []);
  const next = [
    normalized,
    ...(Array.isArray(existing) ? existing : []).filter((x) => x?.symbol !== normalized.symbol),
  ];
  writeJsonStorage(LOCAL_WATCHLIST_META_KEY, next);

  if (!hasUserAuthToken()) {
    return { ok: true, item: normalized, isPreview: true };
  }

  try {
    await fetchJson('/watchlist', {
      method: 'POST',
      body: normalized,
      timeoutMs: 5000,
    });
    return { ok: true, item: normalized, isPreview: false };
  } catch {
    return { ok: true, item: normalized, isPreview: true };
  }
}

export async function deleteWatchlistItem(symbol) {
  const sym = String(symbol || '').trim().toUpperCase();
  const existing = readJsonStorage(LOCAL_WATCHLIST_META_KEY, []);
  const next = (Array.isArray(existing) ? existing : []).filter((x) => x?.symbol !== sym);
  writeJsonStorage(LOCAL_WATCHLIST_META_KEY, next);

  if (!hasUserAuthToken()) {
    return { ok: true, isPreview: true };
  }

  try {
    await fetchJson(`/watchlist/${encodeURIComponent(sym)}`, {
      method: 'DELETE',
      timeoutMs: 5000,
    });
    return { ok: true, isPreview: false };
  } catch {
    return { ok: true, isPreview: true };
  }
}

function normalizeAlertItem(item, idx = 0) {
  if (!item || typeof item !== 'object') return null;
  const symbol = String(item.symbol || item.stockSymbol || '').trim().toUpperCase();
  if (!symbol) return null;
  return {
    id: String(item.id || item._id || `alert-${Date.now()}-${idx}`),
    symbol,
    alertType: String(item.alertType || item.type || 'PRICE_ABOVE').trim().toUpperCase(),
    targetValue: toFiniteNumber(item.targetValue ?? item.targetPrice),
    note: String(item.note || '').trim(),
    status: String(item.status || 'ACTIVE').trim().toUpperCase(),
    createdAt: item.createdAt || new Date().toISOString().slice(0, 10),
  };
}

export async function fetchAlerts() {
  const localAlerts = readJsonStorage(LOCAL_ALERTS_KEY, []);
  if (!hasUserAuthToken()) {
    return {
      data: Array.isArray(localAlerts) ? localAlerts.map(normalizeAlertItem).filter(Boolean) : [],
      isAuthenticated: false,
      isPreview: true,
    };
  }

  try {
    const raw = await fetchJson('/alerts', { timeoutMs: 6000 });
    const payload = raw?.data && !Array.isArray(raw.data) ? raw.data : raw;
    const list = Array.isArray(payload)
      ? payload
      : Array.isArray(payload?.alerts)
        ? payload.alerts
        : Array.isArray(payload?.items)
          ? payload.items
          : [];
    const normalized = list.map(normalizeAlertItem).filter(Boolean);
    writeJsonStorage(LOCAL_ALERTS_KEY, normalized);
    return { data: normalized, isAuthenticated: true, isPreview: false };
  } catch {
    return {
      data: Array.isArray(localAlerts) ? localAlerts.map(normalizeAlertItem).filter(Boolean) : [],
      isAuthenticated: false,
      isPreview: true,
    };
  }
}

export async function createAlert({ symbol, alertType, targetValue = null, note = '' }) {
  const sym = String(symbol || '').trim().toUpperCase();
  if (!sym) return { ok: false, error: 'Stock symbol is required.' };

  const draft = normalizeAlertItem({
    id: `alert-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
    symbol: sym,
    alertType,
    targetValue,
    note,
    status: 'ACTIVE',
    createdAt: new Date().toISOString().slice(0, 10),
  });

  if (hasUserAuthToken()) {
    try {
      const raw = await fetchJson('/alerts', {
        method: 'POST',
        body: { symbol: sym, alertType, targetValue, note },
        timeoutMs: 5000,
      });
      const payload = raw?.data || raw;
      const saved = normalizeAlertItem(payload?.alert || payload) || draft;
      const existing = readJsonStorage(LOCAL_ALERTS_KEY, []);
      writeJsonStorage(LOCAL_ALERTS_KEY, [saved, ...(Array.isArray(existing) ? existing : [])]);
      return { ok: true, alert: saved, isPreview: false };
    } catch {
      // fall back locally
    }
  }

  const existing = readJsonStorage(LOCAL_ALERTS_KEY, []);
  writeJsonStorage(LOCAL_ALERTS_KEY, [draft, ...(Array.isArray(existing) ? existing : [])]);
  return { ok: true, alert: draft, isPreview: true };
}

export async function deleteAlert(alertId) {
  const id = String(alertId || '').trim();
  const existing = readJsonStorage(LOCAL_ALERTS_KEY, []);
  writeJsonStorage(
    LOCAL_ALERTS_KEY,
    (Array.isArray(existing) ? existing : []).filter((a) => String(a?.id) !== id),
  );

  if (!hasUserAuthToken()) {
    return { ok: true, isPreview: true };
  }

  try {
    await fetchJson(`/alerts/${encodeURIComponent(id)}`, {
      method: 'DELETE',
      timeoutMs: 5000,
    });
    return { ok: true, isPreview: false };
  } catch {
    return { ok: true, isPreview: true };
  }
}
