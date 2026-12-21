import React, { useState } from 'react';
import { Link, NavLink } from 'react-router-dom';
import {
  Bookmark,
  Crown,
  GraduationCap,
  LogIn,
  Home,
  LineChart,
  Menu,
  MessageSquareText,
  PieChart,
  SearchCode,
  ShieldCheck,
  X,
} from 'lucide-react';
import { useLanguage } from '../context/LanguageContext';
import { useApp } from '../context/AppContext';

// The TIDI white-label platform (customer login, dashboards) shares this origin
// on tidiwealth.in; /user is its customer sign-in. Full page load, not a router
// link: it is a different app.
const PLATFORM_LOGIN_URL = import.meta.env.VITE_PLATFORM_LOGIN_URL || '/user';

export default function Navbar() {
  const { lang, setLang, t } = useLanguage();
  const { isPro, setProActive, watchlist, openUpgradeModal, isPreviewMode } = useApp();
  const [mobileOpen, setMobileOpen] = useState(false);

  const desktopNavItems = [
    { to: '/', label: t.nav.home, icon: Home, end: true },
    { to: '/portfolios', label: t.nav.portfolios, icon: PieChart },
    { to: '/recommendations', label: t.nav.recommendations, icon: LineChart },
    { to: '/scans', label: t.nav.scans, icon: SearchCode },
    { to: '/community', label: t.nav.community, icon: MessageSquareText },
    { to: '/academy', label: t.nav.academy, icon: GraduationCap },
  ];

  const mobileNavItems = [
    ...desktopNavItems,
    { to: '/watchlist', label: `${t.nav.watchlist} (${watchlist.length})`, icon: Bookmark },
    { to: '/disclosures', label: t.nav.disclosures, icon: ShieldCheck },
  ];

  return (
    <header className="sticky top-0 z-40 border-b border-slate-200/80 bg-white/95 backdrop-blur-md">
      <div className="mx-auto flex h-16 max-w-7xl items-center justify-between gap-2 px-4 sm:px-6 lg:px-8">
        {/* Brand */}
        <Link to="/" className="flex items-center gap-2 shrink-0">
          <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-navy-900 text-white shadow-sm ring-1 ring-trust-500/30">
            <span className="font-mono text-sm font-bold tracking-tight text-trust-500">TW</span>
          </div>
          <div className="leading-tight">
            <div className="flex items-center gap-1.5">
              <span className="text-base font-extrabold tracking-tight text-navy-900 whitespace-nowrap">
                {t.brandName}
              </span>
              <span className="hidden sm:inline-flex items-center rounded-full bg-trust-50 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider text-trust-700 border border-trust-500/20 whitespace-nowrap">
                SEBI RA
              </span>
            </div>
            <p className="hidden 2xl:block text-[11px] font-medium text-slate-500 whitespace-nowrap">
              {t.brandTag}
            </p>
          </div>
        </Link>

        {/* Desktop Single-Row Nav (never wraps to 2 lines) */}
        <nav aria-label="Primary navigation" className="hidden xl:flex items-center gap-0.5">
          {desktopNavItems.map(({ to, label, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                `rounded-lg px-2.5 py-2 text-[13px] font-semibold whitespace-nowrap transition-colors ${
                  isActive
                    ? 'bg-navy-900 text-white shadow-sm'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-navy-900'
                }`
              }
            >
              {label}
            </NavLink>
          ))}
        </nav>

        {/* Right Controls: Bilingual Toggle + Watchlist + Pro CTA */}
        <div className="flex items-center gap-2 shrink-0">
          {/* Bilingual EN / ಕನ್ನಡ Switch */}
          <div
            role="group"
            aria-label="Language switcher"
            className="inline-flex items-center rounded-lg border border-slate-200 bg-slate-100 p-0.5 text-xs font-bold shrink-0"
          >
            <button
              type="button"
              onClick={() => setLang('en')}
              className={`rounded-md px-2 py-1 transition-all whitespace-nowrap ${
                lang === 'en'
                  ? 'bg-navy-900 text-white shadow-sm'
                  : 'text-slate-600 hover:text-navy-900'
              }`}
            >
              EN
            </button>
            <button
              type="button"
              onClick={() => setLang('kn')}
              className={`rounded-md px-2 py-1 font-kannada transition-all whitespace-nowrap ${
                lang === 'kn'
                  ? 'bg-navy-900 text-white shadow-sm'
                  : 'text-slate-600 hover:text-navy-900'
              }`}
            >
              ಕನ್ನಡ
            </button>
          </div>

          {/* Watchlist Pill -> /watchlist */}
          <Link
            to="/watchlist"
            aria-label={`Watchlist (${watchlist.length} saved stocks)`}
            title="Watchlist & Smart Alerts"
            className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-xs font-semibold text-slate-700 hover:border-trust-500 hover:bg-trust-50/40 hover:text-navy-900 whitespace-nowrap"
          >
            <Bookmark className="h-3.5 w-3.5 text-trust-600" />
            <span className="tabular-nums font-mono">{watchlist.length}</span>
          </Link>

          {/* Login -> TIDI platform sign-in */}
          <a
            href={PLATFORM_LOGIN_URL}
            className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-xs font-semibold text-slate-700 hover:border-trust-500 hover:bg-trust-50/40 hover:text-navy-900 whitespace-nowrap"
          >
            <LogIn className="h-3.5 w-3.5 text-trust-600" />
            <span className="hidden sm:inline">{t.cta.login}</span>
          </a>

          {/* Pro CTA or Active Badge */}
          {isPro ? (
            <button
              type="button"
              onClick={() => (isPreviewMode ? setProActive(false) : openUpgradeModal())}
              title={isPreviewMode ? 'Click to preview Free user experience' : 'Manage Pro Plan'}
              className="inline-flex items-center gap-1.5 rounded-lg border border-gold-400/60 bg-gold-50 px-3 py-1.5 text-xs font-bold text-gold-700 hover:bg-gold-100 whitespace-nowrap"
            >
              <Crown className="h-3.5 w-3.5 text-gold-600" />
              <span>{t.cta.proMember}</span>
            </button>
          ) : (
            <button
              type="button"
              onClick={() => openUpgradeModal('YTKANNADA', 'navbar_cta')}
              className="inline-flex items-center gap-1.5 rounded-lg bg-trust-600 px-3 py-2 text-xs font-bold text-white shadow-sm transition hover:bg-trust-700 whitespace-nowrap"
            >
              <Crown className="h-3.5 w-3.5 text-gold-400" />
              <span className="hidden sm:inline">{t.cta.upgradePro}</span>
              <span className="sm:hidden">Pro</span>
            </button>
          )}

          {/* Mobile Hamburger */}
          <button
            type="button"
            onClick={() => setMobileOpen((v) => !v)}
            aria-label="Toggle navigation menu"
            className="xl:hidden inline-flex h-9 w-9 items-center justify-center rounded-lg border border-slate-200 text-slate-700 hover:bg-slate-100"
          >
            {mobileOpen ? <X className="h-5 w-5" /> : <Menu className="h-5 w-5" />}
          </button>
        </div>
      </div>

      {/* Mobile & Tablet Nav Drawer */}
      {mobileOpen && (
        <div className="xl:hidden border-t border-slate-200 bg-white px-4 pb-4 pt-2 shadow-lg">
          <div className="grid grid-cols-2 gap-2">
            {mobileNavItems.map(({ to, label, icon: Icon, end }) => (
              <NavLink
                key={to}
                to={to}
                end={end}
                onClick={() => setMobileOpen(false)}
                className={({ isActive }) =>
                  `flex items-center gap-2 rounded-xl px-3 py-2.5 text-sm font-semibold ${
                    isActive
                      ? 'bg-navy-900 text-white'
                      : 'bg-slate-50 text-slate-700 hover:bg-slate-100'
                  }`
                }
              >
                <Icon className="h-4 w-4 shrink-0" />
                <span className="truncate">{label}</span>
              </NavLink>
            ))}
          </div>
        </div>
      )}
    </header>
  );
}
