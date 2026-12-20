import React from 'react';
import { Info } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';

export default function PreviewModeBanner() {
  const { isPreviewMode } = useApp();
  const { t } = useLanguage();

  if (!isPreviewMode) return null;

  return (
    <div className="border-b border-amber-200/80 bg-amber-50/90 text-amber-950">
      <div className="mx-auto flex max-w-7xl flex-wrap items-center justify-between gap-2 px-4 py-1.5 text-xs sm:px-6 lg:px-8">
        <div className="flex items-center gap-2">
          <Info className="h-3.5 w-3.5 shrink-0 text-amber-700" />
          <span className="rounded bg-amber-200/80 px-1.5 py-0.5 font-bold uppercase tracking-wider text-[10px] text-amber-950">
            {t.previewBanner.badge}
          </span>
          <span className="font-medium text-amber-900">{t.previewBanner.text}</span>
        </div>
      </div>
    </div>
  );
}
