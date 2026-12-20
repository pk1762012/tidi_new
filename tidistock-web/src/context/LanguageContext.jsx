import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import { TRANSLATIONS, pickLang } from '../data/translations';

const LanguageContext = createContext(null);
const LANG_KEY = 'tidi_web_lang_v1';

export function LanguageProvider({ children }) {
  const [lang, setLangState] = useState(() => {
    try {
      const saved = window.localStorage.getItem(LANG_KEY);
      if (saved === 'en' || saved === 'kn') return saved;
    } catch {
      // ignore
    }
    return 'en';
  });

  useEffect(() => {
    try {
      window.localStorage.setItem(LANG_KEY, lang);
    } catch {
      // ignore
    }
    if (typeof document !== 'undefined') {
      document.documentElement.lang = lang === 'kn' ? 'kn' : 'en';
    }
  }, [lang]);

  const value = useMemo(
    () => ({
      lang,
      isKannada: lang === 'kn',
      setLang: (next) => setLangState(next === 'kn' ? 'kn' : 'en'),
      toggleLang: () => setLangState((prev) => (prev === 'en' ? 'kn' : 'en')),
      t: TRANSLATIONS[lang] || TRANSLATIONS.en,
      L: (obj) => pickLang(obj, lang),
    }),
    [lang],
  );

  return <LanguageContext.Provider value={value}>{children}</LanguageContext.Provider>;
}

export function useLanguage() {
  const ctx = useContext(LanguageContext);
  if (!ctx) throw new Error('useLanguage must be used within LanguageProvider');
  return ctx;
}
