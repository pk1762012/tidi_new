/**
 * Clean REST client for `tidi_Front_back` public & authenticated endpoints.
 *
 * SECURITY RULE:
 * - Zero API secrets or client-side HMAC/JWT signing in the browser bundle.
 * - Uses only public `VITE_TIDI_API_URL` and optional user session Bearer token.
 * - Automatically falls back to realistic, SEBI-compliant preview data when the
 *   backend is unreachable during local preview/staging, setting `isPreviewMode = true`.
 */

import {
  PREVIEW_APP_CONFIG,
  PREVIEW_BRIEFING,
  PREVIEW_FUNDAMENTAL_SCANS,
  PREVIEW_INSIGHT_CARDS,
  PREVIEW_MODEL_PORTFOLIOS,
  PREVIEW_RECOMMENDATIONS,
  PREVIEW_ACADEMY,
} from '../data/previewData';
import { getAttributionPayload } from './attribution';

export const API_BASE_URL = (
  import.meta.env?.VITE_TIDI_API_URL || 'https://api.tidistock.com/api'
).replace(/\/+$/, '');

export const PUBLIC_WEB_URL = (
  import.meta.env?.VITE_PUBLIC_WEB_URL ||
  (typeof window !== 'undefined' ? window.location.origin : 'https://tidistock.com')
).replace(/\/+$/, '');

function getAuthHeaders() {
  try {
    const token = typeof window !== 'undefined' ? window.localStorage.getItem('tidi_user_token') : null;
    if (token) {
      return { Authorization: `Bearer ${token}` };
    }
  } catch {
    // ignore
  }
  return {};
}

async function fetchJson(path, { method = 'GET', body, timeoutMs = 4500 } = {}) {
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
    const data = await fetchJson('/fundamental-scans');
    return { data: data?.data || data, isPreview: false };
  } catch {
    return { data: PREVIEW_FUNDAMENTAL_SCANS, isPreview: true };
  }
}

export async function fetchLatestInsightCards() {
  try {
    const data = await fetchJson('/insight-cards/latest');
    const cards = Array.isArray(data) ? data : data?.cards || data?.data;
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
    const data = await fetchJson('/model-portfolios');
    const items = Array.isArray(data) ? data : data?.portfolios || data?.data;
    if (Array.isArray(items) && items.length > 0) {
      return { data: items, isPreview: false };
    }
    return { data: PREVIEW_MODEL_PORTFOLIOS, isPreview: true };
  } catch {
    return { data: PREVIEW_MODEL_PORTFOLIOS, isPreview: true };
  }
}

export async function fetchRecommendations() {
  try {
    const data = await fetchJson('/recommendations');
    const items = Array.isArray(data) ? data : data?.recommendations || data?.data;
    if (Array.isArray(items) && items.length > 0) {
      return { data: items, isPreview: false };
    }
    return { data: PREVIEW_RECOMMENDATIONS, isPreview: true };
  } catch {
    return { data: PREVIEW_RECOMMENDATIONS, isPreview: true };
  }
}

export async function fetchAcademyData() {
  return { data: PREVIEW_ACADEMY, isPreview: true };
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
    // If server explicitly rejected coupon (400), surface server message
    if (err.status === 400 && err.message) {
      return { valid: false, error: err.message };
    }
    // Offline fallback against preview coupon catalog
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
  } catch {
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
    workshopId: formData.workshopId,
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
 * Register offline interest for Financial Planning Course (SEBI-compliant separation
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
