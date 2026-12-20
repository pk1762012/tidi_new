/**
 * Razorpay Checkout web loader & orchestration helper.
 * Strictly uses server-returned `orderId` + public `keyId`; zero secrets client-side.
 */

let razorpayScriptPromise = null;

export function loadRazorpayCheckoutScript() {
  if (typeof window === 'undefined') return Promise.resolve(false);
  if (window.Razorpay) return Promise.resolve(true);

  if (!razorpayScriptPromise) {
    razorpayScriptPromise = new Promise((resolve) => {
      const script = document.createElement('script');
      script.src = 'https://checkout.razorpay.com/v1/checkout.js';
      script.async = true;
      script.onload = () => resolve(true);
      script.onerror = () => resolve(false);
      document.body.appendChild(script);
    });
  }
  return razorpayScriptPromise;
}

/**
 * Open Razorpay Checkout modal when live server order credentials exist.
 * In offline preview mode (no server keyId), returns a clean preview confirmation
 * object so the UI can demonstrate end-to-end Pro activation safely.
 */
export async function launchRazorpayCheckout({
  order,
  tierName,
  customer,
  couponCode,
  onSuccess,
  onDismiss,
}) {
  if (order.isPreview || !order.keyId) {
    return {
      mode: 'preview',
      paymentId: `pay_preview_${Date.now()}`,
      orderId: order.orderId,
      attributionAttached: order.attributionAttached,
    };
  }

  const loaded = await loadRazorpayCheckoutScript();
  if (!loaded || !window.Razorpay) {
    throw new Error('Unable to load Razorpay Checkout. Please check your network connection.');
  }

  return new Promise((resolve, reject) => {
    const rzp = new window.Razorpay({
      key: order.keyId,
      amount: order.amountPaise,
      currency: order.currency || 'INR',
      name: 'TIDI Wealth Research',
      description: `${tierName}${couponCode ? ` · Code ${couponCode}` : ''}`,
      order_id: order.orderId,
      prefill: {
        name: customer?.name || '',
        email: customer?.email || '',
        contact: customer?.phone || '',
      },
      notes: {
        coupon_code: couponCode || '',
        attribution_attached: String(Boolean(order.attributionAttached)),
      },
      theme: {
        color: '#0B1221',
      },
      handler: (response) => {
        const result = {
          mode: 'live',
          paymentId: response.razorpay_payment_id,
          orderId: response.razorpay_order_id,
          signature: response.razorpay_signature,
          attributionAttached: order.attributionAttached,
        };
        if (onSuccess) onSuccess(result);
        resolve(result);
      },
      modal: {
        ondismiss: () => {
          if (onDismiss) onDismiss();
          reject(new Error('Checkout dismissed by user.'));
        },
      },
    });
    rzp.open();
  });
}
