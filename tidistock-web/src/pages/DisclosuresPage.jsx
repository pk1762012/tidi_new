import React from 'react';
import {
  AlertTriangle,
  ExternalLink,
  FileCheck2,
  Scale,
  ShieldCheck,
  UserCheck,
} from 'lucide-react';
import { SEBI_IDENTITY } from '../data/previewData';
import { useLanguage } from '../context/LanguageContext';

export default function DisclosuresPage() {
  const { t } = useLanguage();

  return (
    <div className="mx-auto max-w-5xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="space-y-2">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
          <ShieldCheck className="h-3.5 w-3.5" />
          <span>SEBI (Research Analysts) Regulations, 2014</span>
        </span>
        <h1 className="text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          Mandatory SEBI Disclosures, Investor Charter &amp; Grievance Redressal
        </h1>
        <p className="text-sm sm:text-base text-slate-600">
          Complete regulatory identity, conflict-of-interest declarations, KYC &amp; consent terms,
          and escalation matrix for TIDI Wealth Research.
        </p>
      </div>

      {/* Registration Identity Block */}
      <section className="surface-card p-6 space-y-4">
        <h2 className="text-lg font-extrabold text-navy-900 flex items-center gap-2">
          <FileCheck2 className="h-5 w-5 text-trust-600" />
          <span>1. SEBI Research Analyst Registration Details</span>
        </h2>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-sm">
          <div className="rounded-xl border border-slate-200 bg-slate-50 p-4">
            <p className="text-xs font-bold uppercase text-slate-400">Registered Name &amp; Trade Name</p>
            <p className="mt-1 font-bold text-navy-900">{SEBI_IDENTITY.entityName}</p>
            <p className="text-xs text-slate-600 mt-0.5">Brand: {SEBI_IDENTITY.tradeName}</p>
          </div>

          <div className="rounded-xl border border-slate-200 bg-slate-50 p-4">
            <p className="text-xs font-bold uppercase text-slate-400">SEBI Reg No &amp; RAASB ID</p>
            <p className="mt-1 font-mono text-base font-extrabold text-navy-900">
              {SEBI_IDENTITY.sebiRegNo} · {SEBI_IDENTITY.raasbMembershipNo}
            </p>
            <p className="text-xs text-slate-600 mt-0.5">{SEBI_IDENTITY.validity}</p>
          </div>

          <div className="rounded-xl border border-slate-200 bg-slate-50 p-4">
            <p className="text-xs font-bold uppercase text-slate-400">Registration Category</p>
            <p className="mt-1 text-slate-800 font-medium">{SEBI_IDENTITY.registrationType}</p>
          </div>

          <div className="rounded-xl border border-slate-200 bg-slate-50 p-4">
            <p className="text-xs font-bold uppercase text-slate-400">Registered Correspondence Address</p>
            <p className="mt-1 text-slate-800">{SEBI_IDENTITY.registeredOffice}</p>
          </div>
        </div>
      </section>

      {/* Standard Risk Warning & Zero Assured Returns */}
      <section className="rounded-2xl border border-amber-300 bg-amber-50 p-6 space-y-2.5 text-amber-950">
        <h2 className="text-base font-extrabold flex items-center gap-2">
          <AlertTriangle className="h-5 w-5 text-amber-700" />
          <span>2. Mandatory Market Risk &amp; Zero-Guarantee Statement</span>
        </h2>
        <p className="text-sm font-semibold">{t.footer.standardWarning}</p>
        <p className="text-sm">{t.footer.sebiNoGuarantee}</p>
        <p className="text-xs leading-relaxed text-amber-900">
          TIDI Wealth does NOT offer profit-sharing, assured/fixed returns, account handling, demat
          credentials collection, or discretionary portfolio management. Fundamental Stock Scans are
          strictly rule-based screening tools and are NOT automatic buy or sell recommendations.
          Model Portfolio returns are theoretical and will differ from actual investor outcomes due
          to brokerage, taxes, STT, stamp duty, and execution timing.
        </p>
      </section>

      {/* KYC, Terms & Client Consent */}
      <section id="kyc-terms" className="surface-card p-6 space-y-3 scroll-mt-20">
        <h2 className="text-lg font-extrabold text-navy-900 flex items-center gap-2">
          <UserCheck className="h-5 w-5 text-trust-600" />
          <span>3. Mandatory KYC, Terms of Service &amp; Client Consent</span>
        </h2>
        <ul className="space-y-2 text-sm text-slate-700 list-disc pl-5">
          <li>
            All paid research subscribers must complete SEBI-mandated KYC verification and accept
            the Most Important Terms &amp; Conditions (MITC) prior to accessing paid research
            recommendations or Model Portfolio rebalance alerts.
          </li>
          <li>
            Research subscription fees are collected exclusively via authorized payment rails into
            the SEBI RA bank account with transparent GST invoicing. Educational courses and
            in-person investor workshops are billed and operated separately.
          </li>
          <li>
            First-party marketing attribution (<code className="font-mono text-xs">_rch_ads</code>)
            is strictly consent-gated; visitors may accept or decline measurement at any time.
          </li>
        </ul>
      </section>

      {/* Conflict of Interest Disclosures */}
      <section className="surface-card p-6 space-y-3">
        <h2 className="text-lg font-extrabold text-navy-900 flex items-center gap-2">
          <Scale className="h-5 w-5 text-trust-600" />
          <span>4. Conflict of Interest &amp; Material Disclosures</span>
        </h2>
        <ul className="space-y-2 text-sm text-slate-700 list-disc pl-5">
          <li>
            Neither the Research Analyst nor associates receive any compensation, brokerage
            commission, or distribution fees from any company covered in research reports or scans.
          </li>
          <li>
            Personal holdings (if any) in covered securities are explicitly disclosed inside each
            individual research recommendation along with trading blackout compliance under SEBI RA
            Regulations, 2014.
          </li>
          <li>
            No material disciplinary history or regulatory penalties have been levied against the
            Research Analyst by SEBI or any stock exchange.
          </li>
        </ul>
      </section>

      {/* Investor Charter & Grievance Escalation Matrix */}
      <section className="surface-card p-6 space-y-4">
        <h2 className="text-lg font-extrabold text-navy-900">
          5. Investor Charter &amp; Grievance Redressal Escalation Matrix
        </h2>

        <div className="overflow-x-auto rounded-xl border border-slate-200">
          <table className="w-full text-left text-xs sm:text-sm">
            <thead className="bg-slate-50 border-b border-slate-200 text-slate-600">
              <tr>
                <th className="px-4 py-3 font-bold">Escalation Level</th>
                <th className="px-4 py-3 font-bold">Contact / Authority</th>
                <th className="px-4 py-3 font-bold">Email / Portal</th>
                <th className="px-4 py-3 font-bold">Working Hours</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 text-slate-700">
              <tr>
                <td className="px-4 py-3 font-bold text-navy-900">Level 1 · Client Support</td>
                <td className="px-4 py-3">TIDI Wealth Support Desk</td>
                <td className="px-4 py-3 font-mono text-xs">{SEBI_IDENTITY.grievanceEmail}</td>
                <td className="px-4 py-3">Mon–Fri, 9:30 AM – 6:00 PM IST</td>
              </tr>
              <tr>
                <td className="px-4 py-3 font-bold text-navy-900">Level 2 · Compliance Officer</td>
                <td className="px-4 py-3">{SEBI_IDENTITY.complianceOfficer}</td>
                <td className="px-4 py-3 font-mono text-xs">{SEBI_IDENTITY.complianceEmail}</td>
                <td className="px-4 py-3">Mon–Fri, 9:30 AM – 6:00 PM IST</td>
              </tr>
              <tr>
                <td className="px-4 py-3 font-bold text-navy-900">Level 3 · SEBI SCORES 2.0</td>
                <td className="px-4 py-3">SEBI Investor Redressal Portal</td>
                <td className="px-4 py-3">
                  <a
                    href={SEBI_IDENTITY.scoresUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1 font-semibold text-trust-700 hover:underline"
                  >
                    <span>scores.sebi.gov.in</span>
                    <ExternalLink className="h-3.5 w-3.5" />
                  </a>
                </td>
                <td className="px-4 py-3">24×7 Online</td>
              </tr>
              <tr>
                <td className="px-4 py-3 font-bold text-navy-900">Level 4 · SMART ODR</td>
                <td className="px-4 py-3">Online Dispute Resolution Portal</td>
                <td className="px-4 py-3">
                  <a
                    href={SEBI_IDENTITY.smartOdrUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1 font-semibold text-trust-700 hover:underline"
                  >
                    <span>smartodr.in</span>
                    <ExternalLink className="h-3.5 w-3.5" />
                  </a>
                </td>
                <td className="px-4 py-3">24×7 Online</td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}
