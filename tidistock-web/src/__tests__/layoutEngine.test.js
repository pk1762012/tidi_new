import { describe, expect, it } from 'vitest';
import {
  DEFAULT_HOME_SECTIONS,
  recordPromoEvent,
  resolveHomeSections,
  shouldShowPromoOverlay,
} from '../lib/layoutEngine';

describe('layoutEngine.js — server-driven layout & promo frequency capping', () => {
  it('falls back to default ordered sections when appConfig is empty', () => {
    const sections = resolveHomeSections({});
    expect(sections.map((s) => s.id)).toEqual(DEFAULT_HOME_SECTIONS.map((s) => s.id));
  });

  it('reorders and filters home sections dynamically from /api/app-config', () => {
    const sections = resolveHomeSections({
      homeSections: [
        { id: 'morning_pulse', enabled: true, order: 1 },
        { id: 'pinned_research', enabled: true, order: 2 },
        { id: 'banner_carousel', enabled: false, order: 0 },
        { id: 'unknown_legacy_widget', enabled: true, order: 3 },
      ],
    });
    expect(sections.map((s) => s.id)).toEqual(['morning_pulse', 'pinned_research']);
  });

  it('enforces promo overlay maxShows, cooldownHours, Pro hiding, and permanent dismissal', () => {
    const promo = {
      id: 'promo-yt-1',
      active: true,
      hideForPro: true,
      maxShows: 2,
      cooldownHours: 24,
      startsAt: '2026-01-01T00:00:00Z',
      endsAt: '2027-01-01T00:00:00Z',
    };
    const t0 = new Date('2026-12-20T05:00:00Z').getTime();

    // Hidden for Pro users
    expect(shouldShowPromoOverlay(promo, {}, { isPro: true, now: t0 })).toBe(false);
    // Shown first time for free users
    expect(shouldShowPromoOverlay(promo, {}, { isPro: false, now: t0 })).toBe(true);

    // Record impression #1 -> blocked during 24h cooldown
    let history = recordPromoEvent({}, promo.id, { now: t0 });
    expect(shouldShowPromoOverlay(promo, history, { isPro: false, now: t0 + 12 * 3600 * 1000 })).toBe(false);

    // After 25h -> allowed for impression #2
    const t1 = t0 + 25 * 3600 * 1000;
    expect(shouldShowPromoOverlay(promo, history, { isPro: false, now: t1 })).toBe(true);

    // Record impression #2 -> hits maxShows (2), never shown again
    history = recordPromoEvent(history, promo.id, { now: t1 });
    expect(shouldShowPromoOverlay(promo, history, { isPro: false, now: t1 + 48 * 3600 * 1000 })).toBe(false);

    // Permanent dismiss blocks even at count 0
    const dismissedHistory = recordPromoEvent({}, promo.id, { permanent: true, now: t0 });
    expect(shouldShowPromoOverlay(promo, dismissedHistory, { isPro: false, now: t0 + 99 * 3600 * 1000 })).toBe(false);
  });
});
