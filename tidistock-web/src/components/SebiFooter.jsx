import React from 'react';
import { Link } from 'react-router-dom';
import { ExternalLink, ShieldCheck } from 'lucide-react';
import { SEBI_IDENTITY } from '../data/previewData';
import { useLanguage } from '../context/LanguageContext';
import { useAudioPlayer } from '../context/AudioContext';

export default function SebiFooter() {
  const { t } = useLanguage();
  const { currentTrack } = useAudioPlayer();

  return (
    <footer
      className={`mt-16 border-t border-slate-200 bg-navy-950 text-slate-300 ${
        currentTrack ? 'pb-28' : 'pb-10'
      }`}
    >
      <div className="mx-auto max-w-7xl px-4 pt-12 sm:px-6 lg:px-8">
        {/* Top Row: Registration Identity + Quick Compliance Links */}
        <div className="grid grid-cols-1 gap-8 border-b border-white/10 pb-8 lg:grid-cols-12">
          <div className="lg:col-span-5 space-y-3">
            <div className="flex items-center gap-2.5">
              <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-trust-500/15 text-trust-500 ring-1 ring-trust-500/30">
                <ShieldCheck className="h-5 w-5" />
              </div>
              <div>
                <p className="text-base font-extrabold text-white">{SEBI_IDENTITY.tradeName}</p>
                <p className="text-xs text-slate-400">{SEBI_IDENTITY.entityName}</p>
              </div>
            </div>

            <div className="rounded-xl border border-white/10 bg-white/5 p-3.5 text-xs space-y-1">
              <p>
                <span className="text-slate-400">SEBI Registration No: </span>
                <strong className="font-mono text-white">{SEBI_IDENTITY.sebiRegNo}</strong>
                <span className="mx-2 text-slate-600">|</span>
                <span className="text-slate-400">RAASB ID: </span>
                <strong className="font-mono text-white">{SEBI_IDENTITY.raasbMembershipNo}</strong>
              </p>
              <p className="text-slate-400">
                Type: <span className="text-slate-200">{SEBI_IDENTITY.registrationType}</span>
              </p>
              <p className="text-slate-400">
                Office: <span className="text-slate-200">{SEBI_IDENTITY.registeredOffice}</span>
              </p>
            </div>
          </div>

          <div className="lg:col-span-3 space-y-2.5 text-xs">
            <p className="font-bold uppercase tracking-wider text-slate-400">Platform</p>
            <ul className="space-y-2">
              <li><Link to="/portfolios" className="hover:text-white">Model Portfolios</Link></li>
              <li><Link to="/recommendations" className="hover:text-white">Research Recommendations</Link></li>
              <li><Link to="/scans" className="hover:text-white">Fundamental Stock Scans</Link></li>
              <li><Link to="/academy" className="hover:text-white">Financial Planning &amp; Workshops</Link></li>
            </ul>
          </div>

          <div className="lg:col-span-4 space-y-2.5 text-xs">
            <p className="font-bold uppercase tracking-wider text-slate-400">
              Compliance, KYC &amp; Grievance Escalation
            </p>
            <ul className="space-y-2">
              <li>
                <Link to="/disclosures" className="text-trust-400 text-emerald-400 font-semibold hover:underline">
                  Full SEBI Disclosures, Investor Charter &amp; Conflict Policy →
                </Link>
              </li>
              <li>
                <Link to="/disclosures#kyc-terms" className="hover:text-white">
                  Mandatory KYC, Terms &amp; Client Consent
                </Link>
              </li>
              <li className="flex flex-wrap items-center gap-3 pt-1">
                <a
                  href={SEBI_IDENTITY.scoresUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 rounded-lg border border-white/15 px-2.5 py-1 text-slate-200 hover:bg-white/10"
                >
                  <span>SEBI SCORES 2.0</span>
                  <ExternalLink className="h-3 w-3" />
                </a>
                <a
                  href={SEBI_IDENTITY.smartOdrUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 rounded-lg border border-white/15 px-2.5 py-1 text-slate-200 hover:bg-white/10"
                >
                  <span>SMART ODR</span>
                  <ExternalLink className="h-3 w-3" />
                </a>
              </li>
              <li className="text-slate-400">
                Grievance Desk: <span className="text-slate-200">{SEBI_IDENTITY.grievanceEmail}</span> · {SEBI_IDENTITY.supportPhone}
              </li>
            </ul>
          </div>
        </div>

        {/* Mandatory SEBI Risk & No-Guarantee Warning */}
        <div className="mt-6 space-y-2 text-[11px] leading-relaxed text-slate-400">
          <p className="font-bold text-slate-200">{t.footer.sebiHeading}</p>
          <p>{t.footer.standardWarning}</p>
          <p>{t.footer.sebiNoGuarantee}</p>
          <p className="pt-2 text-slate-500">
            © {new Date().getFullYear()} {SEBI_IDENTITY.tradeName}. Educational workshops &amp;
            financial planning courses are operated separately from SEBI RA research subscriptions.
            No assured or guaranteed returns are ever offered.
          </p>
        </div>
      </div>
    </footer>
  );
}
