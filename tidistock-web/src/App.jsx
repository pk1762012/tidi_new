import React, { useEffect } from 'react';
import { BrowserRouter, Navigate, Route, Routes, useLocation } from 'react-router-dom';
import { LanguageProvider } from './context/LanguageContext';
import { AppProvider, useApp } from './context/AppContext';
import { AudioProvider } from './context/AudioContext';

import Navbar from './components/Navbar';
import PreviewModeBanner from './components/PreviewModeBanner';
import SebiFooter from './components/SebiFooter';
import AudioPlayerBar from './components/AudioPlayerBar';
import ConsentBar from './components/ConsentBar';
import PromoOverlayModal from './components/PromoOverlayModal';
import SubscriptionModal from './components/SubscriptionModal';
import ShareInsightModal from './components/ShareInsightModal';
import StockChartDrawer from './components/StockChartDrawer';

import HomePage from './pages/HomePage';
import ScansPage from './pages/ScansPage';
import PortfoliosPage from './pages/PortfoliosPage';
import RecommendationsPage from './pages/RecommendationsPage';
import AcademyPage from './pages/AcademyPage';
import DisclosuresPage from './pages/DisclosuresPage';
import WatchlistPage from './pages/WatchlistPage';
import CommunityPage from './pages/CommunityPage';

function ScrollManager() {
  const { pathname, hash } = useLocation();

  useEffect(() => {
    if (hash) {
      const target = document.getElementById(hash.slice(1));
      if (target) {
        target.scrollIntoView({ behavior: 'smooth' });
        return;
      }
    }
    window.scrollTo({ top: 0, behavior: 'auto' });
  }, [pathname, hash]);

  return null;
}

function AppShell() {
  const { isPro, openUpgradeModal } = useApp();

  return (
    <AudioProvider isPro={isPro} onCutoffUpgrade={openUpgradeModal}>
      <ScrollManager />
      <div className="flex min-h-screen flex-col bg-slate-50 text-slate-900">
        <PreviewModeBanner />
        <Navbar />
        <main className="flex-1">
          <Routes>
            <Route path="/" element={<HomePage />} />
            <Route path="/scans" element={<ScansPage />} />
            <Route path="/portfolios" element={<PortfoliosPage />} />
            <Route path="/recommendations" element={<RecommendationsPage />} />
            <Route path="/community" element={<CommunityPage />} />
            <Route path="/watchlist" element={<WatchlistPage />} />
            <Route path="/academy" element={<AcademyPage />} />
            <Route path="/disclosures" element={<DisclosuresPage />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </main>
        <SebiFooter />
        <AudioPlayerBar />
        <ConsentBar />
        <PromoOverlayModal />
        <SubscriptionModal />
        <ShareInsightModal />
        <StockChartDrawer />
      </div>
    </AudioProvider>
  );
}

export default function App() {
  return (
    <BrowserRouter basename={import.meta.env.BASE_URL}>
      <LanguageProvider>
        <AppProvider>
          <AppShell />
        </AppProvider>
      </LanguageProvider>
    </BrowserRouter>
  );
}
