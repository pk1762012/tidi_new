import React, { useEffect, useRef, useState } from 'react';
import { Check, Copy, Download, MessageCircle, Share2, X } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { renderInsightCardToCanvas } from '../lib/insightCanvas';

export default function ShareInsightModal() {
  const { shareModal, closeShareModal } = useApp();
  const { lang } = useLanguage();
  const canvasRef = useRef(null);

  const [cardLang, setCardLang] = useState(lang);
  const [aspect, setAspect] = useState('portrait');
  const [referralCode, setReferralCode] = useState('TIDIWEB');
  const [shareUrl, setShareUrl] = useState('');
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    setCardLang(lang);
  }, [lang, shareModal.open]);

  useEffect(() => {
    if (!shareModal.open || !shareModal.card || !canvasRef.current) return;
    const url = renderInsightCardToCanvas(canvasRef.current, {
      card: shareModal.card,
      lang: cardLang,
      aspect,
      referralCode: referralCode.trim().toUpperCase() || 'TIDIWEB',
    });
    setShareUrl(url);
  }, [shareModal.open, shareModal.card, cardLang, aspect, referralCode]);

  if (!shareModal.open || !shareModal.card) return null;

  const handleDownloadPng = () => {
    if (!canvasRef.current) return;
    const dataUrl = canvasRef.current.toDataURL('image/png');
    const a = document.createElement('a');
    a.href = dataUrl;
    a.download = `tidi-insight-${shareModal.card.id}-${cardLang}-${aspect}.png`;
    a.click();
  };

  const handleWebShare = async () => {
    const headline =
      shareModal.card.headline?.[cardLang] || shareModal.card.headline?.en || 'TIDI Wealth Insight';
    const text = `${headline}\n\nExplore daily Morning Pulse & Fundamental Stock Scans on TIDI Wealth:\n${shareUrl}`;

    if (navigator.share && canvasRef.current) {
      try {
        const blob = await new Promise((resolve) =>
          canvasRef.current.toBlob(resolve, 'image/png'),
        );
        if (blob && navigator.canShare) {
          const file = new File([blob], `tidi-insight-${cardLang}.png`, { type: 'image/png' });
          if (navigator.canShare({ files: [file] })) {
            await navigator.share({ title: 'TIDI Wealth Insight', text, files: [file] });
            return;
          }
        }
        await navigator.share({ title: 'TIDI Wealth Insight', text, url: shareUrl });
        return;
      } catch {
        // User cancelled or fallback to WhatsApp link
      }
    }
    const waUrl = `https://wa.me/?text=${encodeURIComponent(text)}`;
    window.open(waUrl, '_blank', 'noopener,noreferrer');
  };

  const handleCopyLink = async () => {
    try {
      await navigator.clipboard.writeText(shareUrl);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      // ignore
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Shareable Insight Card Studio"
      className="fixed inset-0 z-50 flex items-center justify-center bg-navy-950/75 p-4 backdrop-blur-sm"
    >
      <div className="flex max-h-[92vh] w-full max-w-4xl flex-col overflow-hidden rounded-3xl bg-white shadow-2xl">
        {/* Header */}
        <div className="flex items-center justify-between border-b border-slate-200 bg-navy-900 px-6 py-4 text-white">
          <div>
            <h2 className="text-base sm:text-lg font-extrabold">
              1-Tap Shareable Insight Card Studio
            </h2>
            <p className="text-xs text-slate-300">
              SEBI-compliant PNG with Manoj/TIDI branding, UTM referral QR &amp; RA disclaimer
            </p>
          </div>
          <button
            type="button"
            onClick={closeShareModal}
            aria-label="Close insight card studio"
            className="rounded-lg p-1.5 text-slate-300 hover:bg-white/10 hover:text-white"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="grid flex-1 grid-cols-1 lg:grid-cols-12 overflow-y-auto">
          {/* Live Canvas Preview */}
          <div className="lg:col-span-7 flex items-center justify-center bg-slate-100 p-5">
            <canvas
              ref={canvasRef}
              className="max-h-[62vh] w-auto rounded-2xl shadow-elevated border border-slate-200"
            />
          </div>

          {/* Studio Controls */}
          <div className="lg:col-span-5 flex flex-col justify-between p-6 space-y-5">
            <div className="space-y-4">
              <div>
                <label className="block text-xs font-bold uppercase tracking-wider text-slate-500 mb-2">
                  Card Language
                </label>
                <div className="grid grid-cols-2 gap-2">
                  <button
                    type="button"
                    onClick={() => setCardLang('kn')}
                    className={`rounded-xl border px-3 py-2.5 text-sm font-bold font-kannada ${
                      cardLang === 'kn'
                        ? 'border-navy-900 bg-navy-900 text-white'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    ಕನ್ನಡ (Kannada)
                  </button>
                  <button
                    type="button"
                    onClick={() => setCardLang('en')}
                    className={`rounded-xl border px-3 py-2.5 text-sm font-bold ${
                      cardLang === 'en'
                        ? 'border-navy-900 bg-navy-900 text-white'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    English
                  </button>
                </div>
              </div>

              <div>
                <label className="block text-xs font-bold uppercase tracking-wider text-slate-500 mb-2">
                  Aspect Ratio
                </label>
                <div className="grid grid-cols-2 gap-2">
                  <button
                    type="button"
                    onClick={() => setAspect('portrait')}
                    className={`rounded-xl border px-3 py-2 text-xs font-bold ${
                      aspect === 'portrait'
                        ? 'border-trust-600 bg-trust-50 text-trust-700'
                        : 'border-slate-200 bg-white text-slate-700'
                    }`}
                  >
                    1080×1350 · Portrait
                  </button>
                  <button
                    type="button"
                    onClick={() => setAspect('square')}
                    className={`rounded-xl border px-3 py-2 text-xs font-bold ${
                      aspect === 'square'
                        ? 'border-trust-600 bg-trust-50 text-trust-700'
                        : 'border-slate-200 bg-white text-slate-700'
                    }`}
                  >
                    1080×1080 · Square
                  </button>
                </div>
              </div>

              <div>
                <label className="block text-xs font-bold uppercase tracking-wider text-slate-500 mb-2">
                  Referral / Partner Tag (embedded in QR + UTM)
                </label>
                <input
                  type="text"
                  maxLength={20}
                  value={referralCode}
                  onChange={(e) => setReferralCode(e.target.value.toUpperCase().replace(/[^A-Z0-9_-]/g, ''))}
                  className="w-full rounded-xl border border-slate-300 px-3.5 py-2 font-mono text-sm uppercase text-navy-900 focus:border-trust-600 focus:outline-none"
                />
              </div>

              <div className="rounded-xl border border-slate-200 bg-slate-50 p-3">
                <div className="flex items-center justify-between gap-2 mb-1">
                  <span className="text-[11px] font-bold uppercase text-slate-500">
                    Tracked Share URL
                  </span>
                  <button
                    type="button"
                    onClick={handleCopyLink}
                    className="inline-flex items-center gap-1 text-xs font-bold text-trust-700 hover:underline"
                  >
                    {copied ? <Check className="h-3.5 w-3.5" /> : <Copy className="h-3.5 w-3.5" />}
                    <span>{copied ? 'Copied' : 'Copy'}</span>
                  </button>
                </div>
                <p className="break-all font-mono text-[11px] text-slate-600">{shareUrl}</p>
              </div>
            </div>

            <div className="space-y-2.5 pt-2">
              <button
                type="button"
                onClick={handleDownloadPng}
                className="flex w-full items-center justify-center gap-2 rounded-xl bg-navy-900 px-4 py-3 text-sm font-bold text-white hover:bg-navy-800"
              >
                <Download className="h-4 w-4" />
                <span>Download High-Res PNG</span>
              </button>

              <button
                type="button"
                onClick={handleWebShare}
                className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-600 px-4 py-3 text-sm font-bold text-white hover:bg-trust-700"
              >
                <MessageCircle className="h-4 w-4" />
                <span>Share via WhatsApp / System Share</span>
                <Share2 className="h-3.5 w-3.5 opacity-80" />
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
