import React, { useEffect, useMemo, useState } from 'react';
import {
  Check,
  CheckCircle2,
  Crown,
  Lock,
  ShieldCheck,
  Sparkles,
  Tag,
  X,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { createSubscriptionOrder, validateSubscriptionCoupon } from '../lib/api';
import { launchRazorpayCheckout } from '../lib/razorpay';
import { getAttributionPayload } from '../lib/attribution';
import { SEBI_IDENTITY } from '../data/previewData';

export default function SubscriptionModal() {
  const {
    upgradeModal,
    closeUpgradeModal,
    subscriptionTiers,
    setProActive,
    isPreviewMode,
  } = useApp();
  const { L, t } = useLanguage();

  const defaultTier = useMemo(
    () => subscriptionTiers.find((tier) => tier.popular) || subscriptionTiers[0],
    [subscriptionTiers],
  );

  const [selectedTierId, setSelectedTierId] = useState(defaultTier?.id || 'half_yearly');
  const [couponInput, setCouponInput] = useState('');
  const [appliedCoupon, setAppliedCoupon] = useState(null);
  const [couponError, setCouponError] = useState('');
  const [validatingCoupon, setValidatingCoupon] = useState(false);

  const [customer, setCustomer] = useState({ name: '', email: '', phone: '' });
  // Consent must be an explicit act: never pre-ticked.
  const [sebiConsent, setSebiConsent] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [checkoutError, setCheckoutError] = useState('');
  const [checkoutNeedsApp, setCheckoutNeedsApp] = useState(false);
  const [confirmation, setConfirmation] = useState(null);

  const selectedTier =
    subscriptionTiers.find((tier) => tier.id === selectedTierId) || defaultTier;

  // Reset state & apply prefilled coupon whenever drawer opens
  useEffect(() => {
    if (!upgradeModal.open) return;
    setConfirmation(null);
    setCheckoutError('');
    setCouponError('');
    const prefill = (upgradeModal.couponCode || '').trim().toUpperCase();
    setCouponInput(prefill);
    setAppliedCoupon(null);

    if (prefill && selectedTier) {
      validateSubscriptionCoupon({
        type: selectedTier.code,
        couponCode: prefill,
        baseAmount: selectedTier.priceInr,
      }).then((res) => {
        if (res.valid) {
          setAppliedCoupon(res);
        }
      });
    }
  }, [upgradeModal.open, upgradeModal.couponCode]);

  // Re-validate applied coupon when user switches tier
  const handleSelectTier = async (tier) => {
    setSelectedTierId(tier.id);
    setCheckoutError('');
    if (appliedCoupon?.couponCode) {
      const res = await validateSubscriptionCoupon({
        type: tier.code,
        couponCode: appliedCoupon.couponCode,
        baseAmount: tier.priceInr,
      });
      if (res.valid) {
        setAppliedCoupon(res);
        setCouponError('');
      } else {
        setAppliedCoupon(null);
        setCouponError(res.error || '');
      }
    }
  };

  const handleApplyCoupon = async (codeOverride) => {
    const code = (codeOverride ?? couponInput).trim().toUpperCase();
    setCouponInput(code);
    setCouponError('');
    if (!code || !selectedTier) return;
    setValidatingCoupon(true);
    const res = await validateSubscriptionCoupon({
      type: selectedTier.code,
      couponCode: code,
      baseAmount: selectedTier.priceInr,
    });
    setValidatingCoupon(false);
    if (res.valid) {
      setAppliedCoupon(res);
    } else {
      setAppliedCoupon(null);
      setCouponError(res.error || 'Invalid coupon code.');
    }
  };

  if (!upgradeModal.open || !selectedTier) return null;

  const finalPrice = appliedCoupon?.valid ? appliedCoupon.discountedAmount : selectedTier.priceInr;
  const totalSavings = Math.max(0, (selectedTier.mrpInr || selectedTier.priceInr) - finalPrice);
  const attrPayload = getAttributionPayload();

  const handleCheckout = async (e) => {
    e.preventDefault();
    setCheckoutError('');
    setCheckoutNeedsApp(false);
    if (!customer.name.trim() || !customer.phone.trim()) {
      setCheckoutError('Please enter your full name and mobile number to proceed.');
      return;
    }
    if (!sebiConsent) {
      setCheckoutError('Please confirm SEBI Research Analyst Terms & KYC acknowledgment.');
      return;
    }

    setSubmitting(true);
    try {
      const order = await createSubscriptionOrder({
        tierCode: selectedTier.code,
        couponCode: appliedCoupon?.couponCode || undefined,
        customerName: customer.name.trim(),
        customerEmail: customer.email.trim(),
        customerPhone: customer.phone.trim(),
        expectedAmountInr: finalPrice,
      });

      const result = await launchRazorpayCheckout({
        order,
        tierName: L(selectedTier.name),
        customer,
        couponCode: appliedCoupon?.couponCode || '',
      });

      setProActive(true);
      setConfirmation({
        ...result,
        amountInr: finalPrice,
        tierName: L(selectedTier.name),
        couponCode: appliedCoupon?.couponCode || null,
      });
    } catch (err) {
      setCheckoutError(err.message || 'Unable to initiate Razorpay checkout.');
      setCheckoutNeedsApp(err.code === 'SIGN_IN_REQUIRED');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="TIDI Pro Subscription Plans"
      className="fixed inset-0 z-50 flex justify-end bg-navy-950/65 backdrop-blur-sm"
    >
      <div className="relative flex h-full w-full max-w-2xl flex-col overflow-y-auto bg-white shadow-2xl">
        {/* Header */}
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-slate-200 bg-navy-900 px-6 py-4 text-white">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-gold-500/20 text-gold-400">
              <Crown className="h-5 w-5" />
            </div>
            <div>
              <h2 className="text-lg font-extrabold tracking-tight">TIDI Wealth Pro Research</h2>
              <p className="text-xs text-slate-300">
                SEBI RA ({SEBI_IDENTITY.sebiRegNo}) · Transparent Pricing, Zero Auto-Debit Traps
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={closeUpgradeModal}
            aria-label="Close subscription drawer"
            className="rounded-lg p-1.5 text-slate-300 hover:bg-white/10 hover:text-white"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 p-6 space-y-6">
          {confirmation ? (
            <div className="rounded-2xl border border-trust-500/30 bg-trust-50 p-6 text-center space-y-4">
              <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-full bg-trust-600 text-white">
                <CheckCircle2 className="h-8 w-8" />
              </div>
              <h3 className="text-2xl font-extrabold text-navy-900">
                TIDI Pro Research Activated!
              </h3>
              <p className="text-sm text-slate-700 max-w-md mx-auto">
                {confirmation.mode === 'preview'
                  ? 'Preview checkout completed safely (no real charge). All Pro scans, Model Portfolio weights, and unlimited Morning Pulse audio are now unlocked.'
                  : 'Thank you for subscribing to TIDI Wealth Pro Research. Your Razorpay payment is confirmed.'}
              </p>
              <div className="mx-auto max-w-sm rounded-xl border border-slate-200 bg-white p-4 text-left text-xs space-y-1.5 font-mono text-slate-700">
                <div className="flex justify-between">
                  <span className="text-slate-500">Plan:</span>
                  <span className="font-bold">{confirmation.tierName}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">Amount:</span>
                  <span className="font-bold">₹{confirmation.amountInr.toLocaleString('en-IN')}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">Order Ref:</span>
                  <span>{confirmation.orderId}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">Bridge C Attribution:</span>
                  <span className="text-trust-700 font-bold">
                    {confirmation.attributionAttached ? 'Attached (_rch_ads)' : 'Consent Not Granted'}
                  </span>
                </div>
              </div>
              <button
                type="button"
                onClick={closeUpgradeModal}
                className="rounded-xl bg-navy-900 px-6 py-3 text-sm font-bold text-white hover:bg-navy-800"
              >
                Explore Pro Research
              </button>
            </div>
          ) : (
            <>
              {upgradeModal.triggerReason === 'audio_preview_cutoff' && (
                <div className="rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-xs font-medium text-amber-950 flex items-center gap-2.5">
                  <Lock className="h-4 w-4 text-amber-700 shrink-0" />
                  <span>{t.audio.cutoffDesc}</span>
                </div>
              )}

              {/* Plan Tier Grid */}
              <div>
                <h3 className="text-xs font-bold uppercase tracking-wider text-slate-500 mb-3">
                  1. Choose Your Research Plan (Inclusive of GST)
                </h3>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  {subscriptionTiers.map((tier) => {
                    const active = tier.id === selectedTier.id;
                    return (
                      <button
                        key={tier.id}
                        type="button"
                        onClick={() => handleSelectTier(tier)}
                        className={`relative rounded-2xl border p-4 text-left transition-all ${
                          active
                            ? 'border-trust-600 bg-trust-50/50 ring-2 ring-trust-600/20'
                            : 'border-slate-200 bg-white hover:border-slate-300'
                        }`}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-sm font-extrabold text-navy-900">
                            {L(tier.name)}
                          </span>
                          {tier.popular ? (
                            <span className="rounded-full bg-gold-500 px-2 py-0.5 text-[10px] font-extrabold uppercase text-navy-950">
                              Most Popular
                            </span>
                          ) : (
                            <span className="rounded-full bg-emerald-100 px-2 py-0.5 text-[10px] font-bold text-emerald-800">
                              {tier.discountBadge}
                            </span>
                          )}
                        </div>
                        <div className="mt-2 flex items-baseline gap-2">
                          <span className="font-mono text-2xl font-extrabold text-navy-900 tabular-nums">
                            ₹{tier.priceInr.toLocaleString('en-IN')}
                          </span>
                          {tier.mrpInr && tier.mrpInr > tier.priceInr && (
                            <span className="font-mono text-xs text-slate-400 line-through tabular-nums">
                              ₹{tier.mrpInr.toLocaleString('en-IN')}
                            </span>
                          )}
                        </div>
                        <p className="mt-1 text-xs font-medium text-slate-500">
                          {L(tier.durationLabel)} · ₹{Math.round(tier.priceInr / (tier.id === 'annual' ? 12 : tier.id === 'half_yearly' ? 6 : tier.id === 'quarterly' ? 3 : 1))}/mo effective
                        </p>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Included Features */}
              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                <p className="text-xs font-bold uppercase tracking-wider text-slate-500 mb-2.5">
                  Included in {L(selectedTier.name)}
                </p>
                <ul className="space-y-2">
                  {(selectedTier.features || []).map((f, idx) => (
                    <li key={idx} className="flex items-start gap-2 text-xs sm:text-sm text-slate-700">
                      <Check className="h-4 w-4 text-trust-600 shrink-0 mt-0.5" />
                      <span>{L(f)}</span>
                    </li>
                  ))}
                </ul>
              </div>

              {/* Channel Coupon Input */}
              <div>
                <h3 className="text-xs font-bold uppercase tracking-wider text-slate-500 mb-2">
                  2. Community or Workshop Coupon
                </h3>
                <div className="flex gap-2">
                  <div className="relative flex-1">
                    <Tag className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-slate-400" />
                    <input
                      type="text"
                      value={couponInput}
                      onChange={(e) => setCouponInput(e.target.value.toUpperCase())}
                      placeholder="e.g. YTKANNADA, KALABURAGI"
                      className="w-full rounded-xl border border-slate-300 bg-white pl-9 pr-3 py-2.5 font-mono text-sm uppercase tracking-wider text-navy-900 focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                    />
                  </div>
                  <button
                    type="button"
                    disabled={validatingCoupon}
                    onClick={() => handleApplyCoupon()}
                    className="rounded-xl bg-navy-900 px-4 py-2.5 text-sm font-bold text-white hover:bg-navy-800 disabled:opacity-60"
                  >
                    {validatingCoupon ? '...' : t.cta.apply}
                  </button>
                </div>

                {/* Quick clickable community codes */}
                <div className="mt-2 flex flex-wrap items-center gap-1.5 text-[11px]">
                  <span className="text-slate-500">Channel codes:</span>
                  {['YTKANNADA', 'KALABURAGI', 'TIDI50'].map((code) => (
                    <button
                      key={code}
                      type="button"
                      onClick={() => handleApplyCoupon(code)}
                      className="rounded-md border border-slate-200 bg-slate-50 px-2 py-0.5 font-mono font-semibold text-navy-800 hover:border-trust-500 hover:bg-trust-50"
                    >
                      {code}
                    </button>
                  ))}
                </div>

                {appliedCoupon?.valid && (
                  <p className="mt-2 flex items-center gap-1.5 text-xs font-semibold text-trust-700">
                    <Sparkles className="h-3.5 w-3.5" />
                    <span>
                      {L(appliedCoupon.label)} — saved ₹
                      {(selectedTier.priceInr - finalPrice).toLocaleString('en-IN')} extra!
                    </span>
                  </p>
                )}
                {couponError && (
                  <p className="mt-2 text-xs font-semibold text-red-600">{couponError}</p>
                )}
              </div>

              {/* Subscriber Details & Razorpay Form */}
              <form onSubmit={handleCheckout} className="space-y-3">
                <h3 className="text-xs font-bold uppercase tracking-wider text-slate-500">
                  3. Subscriber Details &amp; Checkout
                </h3>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <input
                    type="text"
                    required
                    value={customer.name}
                    onChange={(e) => setCustomer((c) => ({ ...c, name: e.target.value }))}
                    placeholder="Full Name (as per PAN/KYC)"
                    className="rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                  />
                  <input
                    type="tel"
                    required
                    value={customer.phone}
                    onChange={(e) => setCustomer((c) => ({ ...c, phone: e.target.value }))}
                    placeholder="WhatsApp / Mobile (+91)"
                    className="rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                  />
                </div>
                <input
                  type="email"
                  value={customer.email}
                  onChange={(e) => setCustomer((c) => ({ ...c, email: e.target.value }))}
                  placeholder="Email Address (for GST Invoice & Research Alerts)"
                  className="w-full rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                />

                <label className="flex items-start gap-2.5 rounded-xl border border-slate-200 bg-slate-50 p-3 text-xs text-slate-600 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={sebiConsent}
                    onChange={(e) => setSebiConsent(e.target.checked)}
                    className="mt-0.5 rounded border-slate-300 text-trust-600 focus:ring-trust-600"
                  />
                  <span>
                    I acknowledge SEBI Research Analyst Terms &amp; Conditions, mandatory KYC
                    compliance, and that equity research carries market risk with no assured returns.
                  </span>
                </label>

                {checkoutError && (
                  <p className="rounded-xl bg-red-50 border border-red-200 px-3.5 py-2 text-xs font-semibold text-red-700">
                    {checkoutError}
                    {checkoutNeedsApp && (
                      <>
                        {' '}
                        <a
                          href="https://play.google.com/store/apps/details?id=com.tidi.tidistockmobileapp"
                          target="_blank"
                          rel="noopener noreferrer"
                          className="underline"
                        >
                          Get the app on Google Play
                        </a>
                      </>
                    )}
                  </p>
                )}

                {/* Order Summary & Pay CTA */}
                <div className="rounded-2xl bg-navy-900 p-4 text-white space-y-3">
                  <div className="flex items-center justify-between text-sm">
                    <span className="text-slate-300">Payable Total ({L(selectedTier.name)})</span>
                    <div className="text-right">
                      <span className="font-mono text-2xl font-extrabold text-white tabular-nums">
                        ₹{finalPrice.toLocaleString('en-IN')}
                      </span>
                      {totalSavings > 0 && (
                        <p className="text-[11px] font-semibold text-emerald-400">
                          You save ₹{totalSavings.toLocaleString('en-IN')} vs MRP
                        </p>
                      )}
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={submitting}
                    className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-500 px-5 py-3.5 text-sm font-extrabold text-navy-950 shadow-md transition hover:bg-emerald-400 disabled:opacity-60"
                  >
                    <ShieldCheck className="h-4 w-4" />
                    <span>
                      {submitting
                        ? 'Creating Order...'
                        : isPreviewMode
                          ? `${t.cta.continueCheckout} (Preview Demo)`
                          : `${t.cta.continueCheckout} · ₹${finalPrice.toLocaleString('en-IN')}`}
                    </span>
                  </button>

                  <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-slate-400">
                    <span>UPI · Cards · NetBanking via Razorpay</span>
                    <span>
                      Attribution:{' '}
                      <strong className={attrPayload.consent_granted ? 'text-emerald-400' : 'text-slate-400'}>
                        {attrPayload.consent_granted ? '_rch_ads active' : 'no tracking'}
                      </strong>
                    </span>
                  </div>
                </div>
              </form>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
