/**
 * Server-driven layout resolver & promo bottom-sheet frequency capping.
 * Controlled remotely via `/api/app-config` so TIDI can reorder Home modules,
 * toggle feature cards, or schedule conversion promos without redeploying.
 */

export const DEFAULT_HOME_SECTIONS = [
  { id: 'banner_carousel', enabled: true, order: 1 },
  { id: 'pinned_research', enabled: true, order: 2 },
  { id: 'morning_pulse', enabled: true, order: 3 },
  { id: 'daily_engagement', enabled: true, order: 4 },
  { id: 'fundamental_scans_preview', enabled: true, order: 5 },
  { id: 'insight_cards_strip', enabled: true, order: 6 },
  { id: 'academy_workshops_banner', enabled: true, order: 7 },
];

export const PROMO_HISTORY_STORAGE_KEY = 'tidi_promo_overlay_history_v1';

/**
 * Resolve ordered, enabled Home sections from `/api/app-config`.
 * Unknown section IDs are ignored safely; missing config falls back to defaults.
 */
export function resolveHomeSections(appConfig, allowedIds = DEFAULT_HOME_SECTIONS.map((s) => s.id)) {
  const allowedSet = new Set(allowedIds);
  const rawSections = Array.isArray(appConfig?.homeSections) && appConfig.homeSections.length > 0
    ? appConfig.homeSections
    : DEFAULT_HOME_SECTIONS;

  const deduped = new Map();
  for (const item of rawSections) {
    if (!item || typeof item.id !== 'string' || !allowedSet.has(item.id)) continue;
    deduped.set(item.id, {
      id: item.id,
      enabled: item.enabled !== false,
      order: typeof item.order === 'number' ? item.order : 999,
      badge: item.badge || null,
      titleOverride: item.titleOverride || null,
    });
  }

  return Array.from(deduped.values())
    .filter((section) => section.enabled)
    .sort((a, b) => a.order - b.order);
}

/**
 * Evaluate whether a server-driven Promo Overlay should be displayed based on
 * active dates, Pro status targeting, max impression cap, and cooldown hours.
 */
export function shouldShowPromoOverlay(promo, historyMap = {}, { isPro = false, now = Date.now() } = {}) {
  if (!promo || !promo.id || promo.active === false) return false;
  if (promo.hideForPro !== false && isPro) return false;

  if (promo.startsAt && now < new Date(promo.startsAt).getTime()) return false;
  if (promo.endsAt && now > new Date(promo.endsAt).getTime()) return false;

  const entry = historyMap?.[promo.id] || { count: 0, lastShownAt: 0, dismissedPermanently: false };
  if (entry.dismissedPermanently) return false;

  const maxShows = typeof promo.maxShows === 'number' ? promo.maxShows : 3;
  if (entry.count >= maxShows) return false;

  const cooldownHours = typeof promo.cooldownHours === 'number' ? promo.cooldownHours : 24;
  if (entry.lastShownAt > 0 && now - entry.lastShownAt < cooldownHours * 60 * 60 * 1000) {
    return false;
  }

  return true;
}

/**
 * Record an impression or permanent dismissal for a promo ID.
 */
export function recordPromoEvent(historyMap = {}, promoId, { permanent = false, now = Date.now() } = {}) {
  const prev = historyMap?.[promoId] || { count: 0, lastShownAt: 0, dismissedPermanently: false };
  return {
    ...historyMap,
    [promoId]: {
      count: permanent ? prev.count : prev.count + 1,
      lastShownAt: now,
      dismissedPermanently: permanent ? true : prev.dismissedPermanently,
    },
  };
}

export function readPromoHistory(storage = typeof window !== 'undefined' ? window.localStorage : null) {
  if (!storage) return {};
  try {
    const raw = storage.getItem(PROMO_HISTORY_STORAGE_KEY);
    return raw ? JSON.parse(raw) : {};
  } catch {
    return {};
  }
}

export function writePromoHistory(historyMap, storage = typeof window !== 'undefined' ? window.localStorage : null) {
  if (!storage) return;
  try {
    storage.setItem(PROMO_HISTORY_STORAGE_KEY, JSON.stringify(historyMap));
  } catch {
    // ignore storage quota errors
  }
}
