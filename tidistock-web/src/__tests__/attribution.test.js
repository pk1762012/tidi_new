import { beforeEach, describe, expect, it } from 'vitest';
import {
  ATTRIBUTION_TTL_MS,
  RCH_ADS_KEY,
  _resetAttributionMemoryForTests,
  captureAttributionFromUrl,
  getAttributionPayload,
  getConsentStatus,
  parseAttributionParams,
  setConsentStatus,
} from '../lib/attribution';

function clearAllCookies() {
  document.cookie.split(';').forEach((c) => {
    const eqPos = c.indexOf('=');
    const name = eqPos > -1 ? c.slice(0, eqPos).trim() : c.trim();
    if (name) {
      document.cookie = `${name}=; Path=/; Max-Age=0`;
    }
  });
}

describe('attribution.js — consent-gated _rch_ads store', () => {
  beforeEach(() => {
    window.localStorage.clear();
    clearAllCookies();
    _resetAttributionMemoryForTests();
  });

  it('parses UTM, Meta fbclid, Google gclid/gbraid/wbraid, and ref parameters', () => {
    const parsed = parseAttributionParams(
      '?utm_source=meta&utm_medium=paid_social&utm_campaign=kalaburagi_ws&utm_content=kn_reel_1&fbclid=fb.1.12345&gclid=Cj0KCQ&gbraid=gb_99&wbraid=wb_77&ref=YTKANNADA&ignored=foo',
    );
    expect(parsed).toEqual({
      utm_source: 'meta',
      utm_medium: 'paid_social',
      utm_campaign: 'kalaburagi_ws',
      utm_content: 'kn_reel_1',
      fbclid: 'fb.1.12345',
      gclid: 'Cj0KCQ',
      gbraid: 'gb_99',
      wbraid: 'wb_77',
      ref: 'YTKANNADA',
    });
  });

  it('does NOT persist anything to localStorage or cookies before consent is accepted', () => {
    const now = 1_766_000_000_000;
    const res = captureAttributionFromUrl(
      '?utm_source=youtube&utm_campaign=kannada_launch&fbclid=IwAR0123&ref=MANOJ',
      { landingPage: '/academy' },
      now,
    );

    expect(res).toBeNull();
    expect(getConsentStatus()).toBe('pending');
    expect(window.localStorage.getItem(RCH_ADS_KEY)).toBeNull();
    expect(document.cookie).not.toContain(RCH_ADS_KEY);
    expect(getAttributionPayload(now)).toEqual({
      consent_granted: false,
      consent_status: 'pending',
      store_key: '_rch_ads',
      attribution: null,
    });
  });

  it('commits buffered landing params into _rch_ads (90-day TTL) once user accepts consent', () => {
    const now = 1_766_000_000_000;
    captureAttributionFromUrl(
      '?utm_source=google&utm_medium=cpc&utm_campaign=tidi_pro&gclid=GCLID_TEST_999&ref=ECITY',
      { landingPage: '/portfolios', referrer: 'https://google.com' },
      now,
    );

    // User clicks Accept on ConsentBar
    const stored = setConsentStatus('accepted', now + 5000);
    expect(stored).not.toBeNull();
    expect(stored.schema).toBe('_rch_ads_v1');
    expect(stored.gclid).toBe('GCLID_TEST_999');
    expect(stored.click_id).toBe('GCLID_TEST_999');
    expect(stored.click_platform).toBe('google');
    expect(stored.utm_campaign).toBe('tidi_pro');
    expect(stored.ref).toBe('ECITY');
    expect(stored.expires_at).toBe(now + 5000 + ATTRIBUTION_TTL_MS);

    expect(window.localStorage.getItem(RCH_ADS_KEY)).toBeTruthy();
    expect(document.cookie).toContain(`${RCH_ADS_KEY}=`);

    const payload = getAttributionPayload(now + 10_000);
    expect(payload.consent_granted).toBe(true);
    expect(payload.attribution.gclid).toBe('GCLID_TEST_999');
    expect(payload.attribution.landing_page).toBe('/portfolios');
  });

  it('purges stored _rch_ads immediately when consent is declined or revoked', () => {
    const now = 1_766_000_000_000;
    setConsentStatus('accepted', now);
    captureAttributionFromUrl('?utm_source=meta&fbclid=FB_CLICK_1', {}, now);
    expect(getAttributionPayload(now).attribution.fbclid).toBe('FB_CLICK_1');

    setConsentStatus('declined', now + 1000);
    expect(window.localStorage.getItem(RCH_ADS_KEY)).toBeNull();
    expect(getAttributionPayload(now + 2000)).toEqual({
      consent_granted: false,
      consent_status: 'declined',
      store_key: '_rch_ads',
      attribution: null,
    });

    // Subsequent URL params remain dropped while declined
    captureAttributionFromUrl('?gclid=SHOULD_NOT_STORE', {}, now + 3000);
    expect(window.localStorage.getItem(RCH_ADS_KEY)).toBeNull();
  });

  it('expires and clears _rch_ads after 90 days', () => {
    const start = 1_766_000_000_000;
    setConsentStatus('accepted', start);
    captureAttributionFromUrl('?utm_source=meta&fbclid=OLD_CLICK', {}, start);

    const day89 = start + 89 * 24 * 60 * 60 * 1000;
    expect(getAttributionPayload(day89).attribution.fbclid).toBe('OLD_CLICK');

    const day91 = start + 91 * 24 * 60 * 60 * 1000;
    expect(getAttributionPayload(day91).attribution).toBeNull();
    expect(window.localStorage.getItem(RCH_ADS_KEY)).toBeNull();
  });
});
