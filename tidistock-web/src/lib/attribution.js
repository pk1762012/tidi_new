/**
 * Consent-gated 90-day first-party attribution store compatible with ReachOva's
 * `_rch_ads` schema (Bridge C -> Meta CAPI & Google Ads offline/server conversions).
 *
 * PRIVACY RULE:
 * - No tracking parameters are persisted to cookies or localStorage until the user
 *   explicitly accepts cookie/ad attribution consent (`accepted`).
 * - While consent is `pending`, URL params are held ONLY in-memory for the current
 *   page view so accepting consent immediately commits them without losing the click ID.
 * - Declining or revoking consent clears `_rch_ads` from both cookie and localStorage.
 */

export const CONSENT_STORAGE_KEY = 'tidi_attribution_consent_v1';
export const RCH_ADS_KEY = '_rch_ads';
export const ATTRIBUTION_TTL_DAYS = 90;
export const ATTRIBUTION_TTL_MS = ATTRIBUTION_TTL_DAYS * 24 * 60 * 60 * 1000;

export const TRACKED_PARAMS = [
  'utm_source',
  'utm_medium',
  'utm_campaign',
  'utm_content',
  'utm_term',
  'fbclid',
  'gclid',
  'gbraid',
  'wbraid',
  'ref',
];

let inMemoryPendingTouch = null;

function safeStorage() {
  try {
    if (typeof window !== 'undefined' && window.localStorage) {
      return window.localStorage;
    }
  } catch {
    // Storage disabled / blocked
  }
  return null;
}

function readCookie(name) {
  if (typeof document === 'undefined') return null;
  const escaped = name.replace(/[-[\]{}()*+?.,\\^$|#\s]/g, '\\$&');
  const match = document.cookie.match(new RegExp(`(?:^|; )${escaped}=([^;]*)`));
  return match ? decodeURIComponent(match[1]) : null;
}

function writeCookie(name, value, maxAgeSeconds) {
  if (typeof document === 'undefined') return;
  const secure = typeof window !== 'undefined' && window.location?.protocol === 'https:' ? '; Secure' : '';
  document.cookie = `${name}=${encodeURIComponent(value)}; Path=/; Max-Age=${maxAgeSeconds}; SameSite=Lax${secure}`;
}

function deleteCookie(name) {
  if (typeof document === 'undefined') return;
  document.cookie = `${name}=; Path=/; Max-Age=0; SameSite=Lax`;
}

/**
 * Parse tracked attribution parameters from a URL search string or full URL.
 */
export function parseAttributionParams(searchOrUrl = '') {
  if (!searchOrUrl) return {};
  let queryString = searchOrUrl;
  if (searchOrUrl.includes('?')) {
    queryString = searchOrUrl.slice(searchOrUrl.indexOf('?'));
  }
  const params = new URLSearchParams(queryString);
  const parsed = {};
  for (const key of TRACKED_PARAMS) {
    const raw = params.get(key);
    if (raw && raw.trim()) {
      parsed[key] = raw.trim().slice(0, 256);
    }
  }
  return parsed;
}

/**
 * Get current consent status: 'accepted' | 'declined' | 'pending'
 */
export function getConsentStatus() {
  const storage = safeStorage();
  if (!storage) return 'pending';
  const raw = storage.getItem(CONSENT_STORAGE_KEY);
  if (!raw) return 'pending';
  try {
    const parsed = JSON.parse(raw);
    if (parsed?.status === 'accepted' || parsed?.status === 'declined') {
      return parsed.status;
    }
  } catch {
    if (raw === 'accepted' || raw === 'declined') return raw;
  }
  return 'pending';
}

function isExpired(record, now = Date.now()) {
  if (!record || typeof record !== 'object') return true;
  if (record.expires_at && now > Number(record.expires_at)) return true;
  if (record.captured_at && now - Number(record.captured_at) > ATTRIBUTION_TTL_MS) return true;
  return false;
}

function readStoredRecord(now = Date.now()) {
  if (getConsentStatus() !== 'accepted') return null;

  const storage = safeStorage();
  let raw = storage ? storage.getItem(RCH_ADS_KEY) : null;
  if (!raw) {
    raw = readCookie(RCH_ADS_KEY);
  }
  if (!raw) return null;

  try {
    const parsed = JSON.parse(raw);
    if (isExpired(parsed, now)) {
      clearStoredAttribution();
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

function persistRecord(record) {
  const serialized = JSON.stringify(record);
  const storage = safeStorage();
  if (storage) {
    storage.setItem(RCH_ADS_KEY, serialized);
  }
  writeCookie(RCH_ADS_KEY, serialized, Math.floor(ATTRIBUTION_TTL_MS / 1000));
}

export function clearStoredAttribution() {
  const storage = safeStorage();
  if (storage) {
    storage.removeItem(RCH_ADS_KEY);
  }
  deleteCookie(RCH_ADS_KEY);
}

/**
 * Generate a lightweight first-party event/session correlation ID (never PII).
 */
function createClickSessionId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return `tidi_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`;
  }
  return `tidi_${Math.random().toString(36).slice(2, 12)}${Date.now().toString(36)}`;
}

/**
 * Build a `_rch_ads` compatible record merging first-touch & latest click data.
 */
function mergeAttributionRecord(existing, incomingParams, context = {}, now = Date.now()) {
  const cleanIncoming = {};
  for (const key of TRACKED_PARAMS) {
    if (incomingParams?.[key]) {
      cleanIncoming[key] = incomingParams[key];
    }
  }

  const base = existing && !isExpired(existing, now) ? existing : null;
  const clickId =
    cleanIncoming.fbclid ||
    cleanIncoming.gclid ||
    cleanIncoming.gbraid ||
    cleanIncoming.wbraid ||
    base?.click_id ||
    null;

  const clickPlatform = cleanIncoming.fbclid
    ? 'meta'
    : cleanIncoming.gclid || cleanIncoming.gbraid || cleanIncoming.wbraid
      ? 'google'
      : base?.click_platform || (cleanIncoming.utm_source ? cleanIncoming.utm_source.toLowerCase() : null);

  return {
    schema: '_rch_ads_v1',
    session_id: base?.session_id || createClickSessionId(),
    utm_source: cleanIncoming.utm_source ?? base?.utm_source ?? null,
    utm_medium: cleanIncoming.utm_medium ?? base?.utm_medium ?? null,
    utm_campaign: cleanIncoming.utm_campaign ?? base?.utm_campaign ?? null,
    utm_content: cleanIncoming.utm_content ?? base?.utm_content ?? null,
    utm_term: cleanIncoming.utm_term ?? base?.utm_term ?? null,
    fbclid: cleanIncoming.fbclid ?? base?.fbclid ?? null,
    gclid: cleanIncoming.gclid ?? base?.gclid ?? null,
    gbraid: cleanIncoming.gbraid ?? base?.gbraid ?? null,
    wbraid: cleanIncoming.wbraid ?? base?.wbraid ?? null,
    ref: cleanIncoming.ref ?? base?.ref ?? null,
    click_id: clickId,
    click_platform: clickPlatform,
    landing_page: base?.landing_page || context.landingPage || (typeof window !== 'undefined' ? window.location.pathname : '/'),
    referrer: base?.referrer || context.referrer || (typeof document !== 'undefined' ? document.referrer || null : null),
    first_touch_at: base?.first_touch_at || now,
    captured_at: now,
    expires_at: now + ATTRIBUTION_TTL_MS,
  };
}

/**
 * Capture URL attribution params on route load.
 * - If consent === 'accepted', immediately persists to `_rch_ads` (90-day TTL).
 * - If consent === 'pending', buffers in-memory ONLY (zero storage writes).
 * - If consent === 'declined', drops params completely.
 */
export function captureAttributionFromUrl(
  searchOrUrl = typeof window !== 'undefined' ? window.location.search : '',
  context = {},
  now = Date.now(),
) {
  const params = parseAttributionParams(searchOrUrl);
  const hasParams = Object.keys(params).length > 0;
  const consent = getConsentStatus();

  if (consent === 'declined') {
    inMemoryPendingTouch = null;
    clearStoredAttribution();
    return null;
  }

  if (consent === 'pending') {
    if (hasParams) {
      inMemoryPendingTouch = {
        params,
        context: {
          landingPage: context.landingPage || (typeof window !== 'undefined' ? window.location.pathname : '/'),
          referrer: context.referrer || (typeof document !== 'undefined' ? document.referrer || null : null),
        },
        seenAt: now,
      };
    }
    return null;
  }

  // Consent accepted
  const existing = readStoredRecord(now);
  if (!hasParams && existing) {
    return existing;
  }
  if (!hasParams && !existing) {
    return null;
  }

  const merged = mergeAttributionRecord(existing, params, context, now);
  persistRecord(merged);
  return merged;
}

/**
 * Update cookie/attribution consent status.
 * Accepting commits any in-memory URL params captured during the landing session.
 * Declining purges all stored `_rch_ads` cookies and localStorage entries.
 */
export function setConsentStatus(status, now = Date.now()) {
  if (status !== 'accepted' && status !== 'declined') {
    throw new Error(`Invalid consent status: ${status}`);
  }
  const storage = safeStorage();
  if (storage) {
    storage.setItem(
      CONSENT_STORAGE_KEY,
      JSON.stringify({ status, updated_at: now, version: 'v1' }),
    );
  }

  if (status === 'declined') {
    inMemoryPendingTouch = null;
    clearStoredAttribution();
    return null;
  }

  // Accepted: flush in-memory pending touch if present
  const existing = readStoredRecord(now);
  if (inMemoryPendingTouch?.params && Object.keys(inMemoryPendingTouch.params).length > 0) {
    const merged = mergeAttributionRecord(
      existing,
      inMemoryPendingTouch.params,
      inMemoryPendingTouch.context,
      now,
    );
    persistRecord(merged);
    inMemoryPendingTouch = null;
    return merged;
  }
  return existing;
}

/**
 * Build the attribution payload attached to signup, workshop registration, and
 * Razorpay checkout calls so Bridge C feeds real INR purchases to ReachOva
 * Meta CAPI & Google Ads.
 *
 * Returns `{ consent_granted: false, attribution: null }` when consent is not accepted.
 */
export function getAttributionPayload(now = Date.now()) {
  const consent = getConsentStatus();
  if (consent !== 'accepted') {
    return {
      consent_granted: false,
      consent_status: consent,
      store_key: RCH_ADS_KEY,
      attribution: null,
    };
  }

  const record = readStoredRecord(now);
  return {
    consent_granted: true,
    consent_status: 'accepted',
    store_key: RCH_ADS_KEY,
    attribution: record
      ? {
          schema: record.schema,
          session_id: record.session_id,
          utm_source: record.utm_source,
          utm_medium: record.utm_medium,
          utm_campaign: record.utm_campaign,
          utm_content: record.utm_content,
          utm_term: record.utm_term,
          fbclid: record.fbclid,
          gclid: record.gclid,
          gbraid: record.gbraid,
          wbraid: record.wbraid,
          ref: record.ref,
          click_id: record.click_id,
          click_platform: record.click_platform,
          landing_page: record.landing_page,
          referrer: record.referrer,
          first_touch_at: record.first_touch_at,
          captured_at: record.captured_at,
          expires_at: record.expires_at,
        }
      : null,
  };
}

/**
 * Helper for tests to reset module-level memory state cleanly.
 */
export function _resetAttributionMemoryForTests() {
  inMemoryPendingTouch = null;
}
