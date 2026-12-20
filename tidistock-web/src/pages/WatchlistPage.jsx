import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import {
  Bell,
  BellPlus,
  Bookmark,
  CandlestickChart,
  CheckCircle2,
  Cloud,
  HardDrive,
  Plus,
  SearchCode,
  Sparkles,
  Trash2,
} from 'lucide-react';
import { useApp } from '../context/AppContext';

const ALERT_TYPES = [
  { id: 'PRICE_ABOVE', label: 'Price Above', needsPrice: true },
  { id: 'PRICE_BELOW', label: 'Price Below', needsPrice: true },
  { id: 'QUARTERLY_RESULTS', label: 'Quarterly Results Filing', needsPrice: false },
  { id: 'RESEARCH_UPDATE', label: 'Research Update', needsPrice: false },
];

function getAlertTypeLabel(typeId) {
  return ALERT_TYPES.find((a) => a.id === typeId)?.label || typeId;
}

export default function WatchlistPage() {
  const {
    watchlistItems,
    upsertWatchlistItem,
    removeWatchlistItem,
    alerts,
    addSmartAlert,
    removeSmartAlert,
    openStockChart,
    isUserAuthenticated,
  } = useApp();

  const [newSymbol, setNewSymbol] = useState('');
  const [noteDrafts, setNoteDrafts] = useState({});
  const [savedNoteSym, setSavedNoteSym] = useState(null);

  // Smart Alert composer state
  const [alertSymbol, setAlertSymbol] = useState('');
  const [alertType, setAlertType] = useState('PRICE_ABOVE');
  const [alertTargetPrice, setAlertTargetPrice] = useState('');
  const [alertNote, setAlertNote] = useState('');
  const [alertFeedback, setAlertFeedback] = useState('');
  const [alertSubmitting, setAlertSubmitting] = useState(false);

  useEffect(() => {
    if (!alertSymbol && watchlistItems.length > 0) {
      setAlertSymbol(watchlistItems[0].symbol);
    }
  }, [watchlistItems, alertSymbol]);

  const activeAlertMeta = ALERT_TYPES.find((t) => t.id === alertType) || ALERT_TYPES[0];

  const handleQuickAddStock = async (e) => {
    e.preventDefault();
    const sym = newSymbol.trim().toUpperCase().replace(/[^A-Z0-9&-]/g, '');
    if (!sym) return;
    await upsertWatchlistItem({
      symbol: sym,
      companyName: sym,
      scanOrigin: 'Manual Watchlist',
      notes: '',
    });
    setNewSymbol('');
    if (!alertSymbol) setAlertSymbol(sym);
  };

  const handleSaveNote = async (item) => {
    const nextNote = noteDrafts[item.symbol] !== undefined ? noteDrafts[item.symbol] : item.notes;
    await upsertWatchlistItem({ ...item, notes: nextNote });
    setSavedNoteSym(item.symbol);
    setTimeout(() => setSavedNoteSym(null), 1500);
  };

  const handleCreateAlert = async (e) => {
    e.preventDefault();
    setAlertFeedback('');
    const sym = alertSymbol.trim().toUpperCase();
    if (!sym) {
      setAlertFeedback('Select or enter a stock symbol first.');
      return;
    }
    if (activeAlertMeta.needsPrice && (!alertTargetPrice || Number(alertTargetPrice) <= 0)) {
      setAlertFeedback('Enter a valid target price in ₹.');
      return;
    }

    setAlertSubmitting(true);
    const res = await addSmartAlert({
      symbol: sym,
      alertType,
      targetValue: activeAlertMeta.needsPrice ? Number(alertTargetPrice) : null,
      note: alertNote.trim(),
    });
    setAlertSubmitting(false);

    if (res.ok) {
      setAlertTargetPrice('');
      setAlertNote('');
      setAlertFeedback(
        isUserAuthenticated
          ? `Alert saved for ${sym} and synced to your account.`
          : `Alert created for ${sym} (saved locally in browser preview).`,
      );
    } else {
      setAlertFeedback(res.error || 'Could not create alert.');
    }
  };

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="flex flex-col gap-4 md:flex-row md:items-end md:justify-between">
        <div>
          <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-emerald-400">
            <Bookmark className="h-3.5 w-3.5" />
            <span>
              {watchlistItems.length} Saved Stocks · {alerts.length} Smart Alerts
            </span>
          </span>
          <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
            Watchlist &amp; Smart Alerts
          </h1>
          <p className="mt-1.5 text-sm text-slate-600 max-w-2xl">
            Track stocks shortlisted from Fundamental Scans, capture personal thesis notes, open
            instant XBRL charts, and set price or filing alerts.
          </p>
        </div>

        <div className="flex items-center gap-2 self-start">
          <span
            className={`inline-flex items-center gap-1.5 rounded-full border px-3 py-1.5 text-xs font-bold ${
              isUserAuthenticated
                ? 'border-trust-500/30 bg-trust-50 text-trust-700'
                : 'border-slate-200 bg-white text-slate-600'
            }`}
          >
            {isUserAuthenticated ? (
              <>
                <Cloud className="h-3.5 w-3.5" />
                <span>Synced to Account</span>
              </>
            ) : (
              <>
                <HardDrive className="h-3.5 w-3.5" />
                <span>Guest Local Storage</span>
              </>
            )}
          </span>
        </div>
      </div>

      <div className="grid grid-cols-1 gap-8 lg:grid-cols-12">
        {/* Left: Watchlisted Stocks (7 cols) */}
        <section className="lg:col-span-7 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h2 className="text-xl font-extrabold text-navy-900">
              Saved Stocks ({watchlistItems.length})
            </h2>
            <form onSubmit={handleQuickAddStock} className="flex items-center gap-2">
              <input
                type="text"
                aria-label="Add NSE symbol to watchlist"
                value={newSymbol}
                onChange={(e) => setNewSymbol(e.target.value)}
                placeholder="Add NSE symbol (e.g. TCS)"
                className="w-44 rounded-xl border border-slate-300 bg-white px-3 py-1.5 font-mono text-xs font-bold uppercase text-navy-900 placeholder:font-sans placeholder:normal-case placeholder:font-normal focus:border-trust-600 focus:outline-none"
              />
              <button
                type="submit"
                className="inline-flex items-center gap-1 rounded-xl bg-navy-900 px-3 py-1.5 text-xs font-bold text-white hover:bg-navy-800"
              >
                <Plus className="h-3.5 w-3.5" />
                <span>Add</span>
              </button>
            </form>
          </div>

          {watchlistItems.length === 0 ? (
            <div className="surface-card p-8 text-center space-y-4">
              <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-slate-100 text-slate-500">
                <Bookmark className="h-6 w-6" />
              </div>
              <div className="space-y-1">
                <h3 className="text-base font-extrabold text-navy-900">
                  Your Watchlist is Empty
                </h3>
                <p className="mx-auto max-w-md text-xs sm:text-sm text-slate-600">
                  Bookmark any qualifying stock across our 10 live Fundamental Scans or add a symbol
                  above to track notes, XBRL charts, and alerts here.
                </p>
              </div>
              <Link
                to="/scans"
                className="inline-flex items-center gap-1.5 rounded-xl bg-trust-600 px-4 py-2.5 text-xs font-bold text-white hover:bg-trust-700"
              >
                <SearchCode className="h-4 w-4" />
                <span>Explore 10 Fundamental Scans</span>
              </Link>
            </div>
          ) : (
            <div className="space-y-3">
              {watchlistItems.map((item) => {
                const draftVal =
                  noteDrafts[item.symbol] !== undefined ? noteDrafts[item.symbol] : item.notes;
                return (
                  <article
                    key={item.symbol}
                    data-testid={`watchlist-card-${item.symbol}`}
                    className="surface-card p-4 sm:p-5 space-y-3"
                  >
                    <div className="flex flex-wrap items-start justify-between gap-3">
                      <div className="min-w-0 space-y-1">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="font-mono text-lg font-extrabold text-navy-900">
                            {item.symbol}
                          </span>
                          {item.companyName && item.companyName !== item.symbol && (
                            <span className="text-sm font-semibold text-slate-700">
                              {item.companyName}
                            </span>
                          )}
                          {item.scanOrigin && (
                            <span className="inline-flex items-center gap-1 rounded-full bg-trust-50 border border-trust-500/20 px-2.5 py-0.5 text-[10px] font-bold text-trust-700">
                              <Sparkles className="h-2.5 w-2.5" />
                              <span>{item.scanOrigin}</span>
                            </span>
                          )}
                          {item.sector && (
                            <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-semibold text-slate-600">
                              {item.sector}
                            </span>
                          )}
                        </div>
                        <p className="text-[11px] text-slate-400">
                          Added {item.addedAt || 'recently'} · {item.exchange || 'NSE'}
                        </p>
                      </div>

                      <div className="flex items-center gap-1.5 shrink-0">
                        <button
                          type="button"
                          onClick={() =>
                            openStockChart({ symbol: item.symbol, exchange: item.exchange || 'NSE' })
                          }
                          aria-label={`View chart for ${item.symbol}`}
                          className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-white px-3 py-1.5 text-xs font-bold text-navy-900 hover:border-trust-500 hover:bg-trust-50 hover:text-trust-700"
                        >
                          <CandlestickChart className="h-3.5 w-3.5 text-trust-600" />
                          <span>Chart &amp; XBRL</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setAlertSymbol(item.symbol)}
                          title={`Create smart alert for ${item.symbol}`}
                          className="inline-flex items-center gap-1 rounded-xl border border-slate-200 bg-slate-50 px-2.5 py-1.5 text-xs font-bold text-slate-700 hover:border-navy-900 hover:text-navy-900"
                        >
                          <BellPlus className="h-3.5 w-3.5" />
                          <span className="hidden sm:inline">Alert</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => removeWatchlistItem(item.symbol)}
                          aria-label={`Remove ${item.symbol} from watchlist`}
                          className="inline-flex items-center justify-center rounded-xl border border-slate-200 p-1.5 text-slate-400 hover:border-red-200 hover:bg-red-50 hover:text-red-600"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                        </button>
                      </div>
                    </div>

                    {/* Personal Research Note */}
                    <div className="flex items-center gap-2">
                      <input
                        type="text"
                        aria-label={`Research notes for ${item.symbol}`}
                        value={draftVal}
                        onChange={(e) =>
                          setNoteDrafts((prev) => ({ ...prev, [item.symbol]: e.target.value }))
                        }
                        onBlur={() => handleSaveNote(item)}
                        placeholder="Add personal valuation or quarterly tracking notes…"
                        className="flex-1 rounded-xl border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs text-slate-800 placeholder:text-slate-400 focus:border-trust-600 focus:bg-white focus:outline-none"
                      />
                      <button
                        type="button"
                        onClick={() => handleSaveNote(item)}
                        className="rounded-xl bg-slate-100 px-3 py-1.5 text-[11px] font-bold text-navy-900 hover:bg-slate-200"
                      >
                        {savedNoteSym === item.symbol ? 'Saved ✓' : 'Save Note'}
                      </button>
                    </div>
                  </article>
                );
              })}
            </div>
          )}
        </section>

        {/* Right: Smart Alerts Panel (5 cols) */}
        <aside className="lg:col-span-5 space-y-4">
          <div className="surface-card p-5 sm:p-6 space-y-5">
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-navy-900 text-gold-400">
                  <Bell className="h-4 w-4" />
                </div>
                <div>
                  <h2 className="text-lg font-extrabold text-navy-900">Smart Alerts</h2>
                  <p className="text-[11px] text-slate-500">
                    Price triggers, XBRL results filings &amp; research updates
                  </p>
                </div>
              </div>
              <span className="rounded-full bg-slate-100 px-2.5 py-0.5 font-mono text-xs font-bold text-navy-900">
                {alerts.length} active
              </span>
            </div>

            <form onSubmit={handleCreateAlert} className="space-y-3" data-testid="smart-alert-form">
              <div>
                <label htmlFor="alert-symbol" className="block text-xs font-bold text-slate-700 mb-1">
                  Stock Symbol
                </label>
                {watchlistItems.length > 0 ? (
                  <div className="flex gap-2">
                    <select
                      id="alert-symbol"
                      value={alertSymbol}
                      onChange={(e) => setAlertSymbol(e.target.value)}
                      className="flex-1 rounded-xl border border-slate-300 bg-white px-3 py-2 font-mono text-xs font-bold text-navy-900 focus:border-trust-600 focus:outline-none"
                    >
                      {watchlistItems.map((w) => (
                        <option key={w.symbol} value={w.symbol}>
                          {w.symbol}
                          {w.companyName && w.companyName !== w.symbol ? ` — ${w.companyName}` : ''}
                        </option>
                      ))}
                    </select>
                  </div>
                ) : (
                  <input
                    id="alert-symbol"
                    type="text"
                    value={alertSymbol}
                    onChange={(e) => setAlertSymbol(e.target.value)}
                    placeholder="e.g. INFY"
                    className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2 font-mono text-xs font-bold uppercase text-navy-900 focus:border-trust-600 focus:outline-none"
                  />
                )}
              </div>

              <div>
                <label htmlFor="alert-type" className="block text-xs font-bold text-slate-700 mb-1">
                  Alert Trigger
                </label>
                <select
                  id="alert-type"
                  value={alertType}
                  onChange={(e) => setAlertType(e.target.value)}
                  className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs font-semibold text-navy-900 focus:border-trust-600 focus:outline-none"
                >
                  {ALERT_TYPES.map((opt) => (
                    <option key={opt.id} value={opt.id}>
                      {opt.label}
                    </option>
                  ))}
                </select>
              </div>

              {activeAlertMeta.needsPrice && (
                <div>
                  <label
                    htmlFor="alert-target-price"
                    className="block text-xs font-bold text-slate-700 mb-1"
                  >
                    Target Price (₹)
                  </label>
                  <input
                    id="alert-target-price"
                    type="number"
                    min="1"
                    step="0.05"
                    value={alertTargetPrice}
                    onChange={(e) => setAlertTargetPrice(e.target.value)}
                    placeholder="e.g. 1650"
                    className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2 font-mono text-xs font-bold text-navy-900 focus:border-trust-600 focus:outline-none"
                  />
                </div>
              )}

              <div>
                <label htmlFor="alert-note" className="block text-xs font-bold text-slate-700 mb-1">
                  Optional Reminder Note
                </label>
                <input
                  id="alert-note"
                  type="text"
                  value={alertNote}
                  onChange={(e) => setAlertNote(e.target.value)}
                  placeholder="e.g. Review Q3 margin before acting"
                  className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs text-slate-800 focus:border-trust-600 focus:outline-none"
                />
              </div>

              {alertFeedback && (
                <p className="flex items-center gap-1.5 rounded-xl bg-trust-50 px-3 py-2 text-xs font-semibold text-trust-800">
                  <CheckCircle2 className="h-3.5 w-3.5 shrink-0 text-trust-600" />
                  <span>{alertFeedback}</span>
                </p>
              )}

              <button
                type="submit"
                disabled={alertSubmitting}
                className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-600 px-4 py-2.5 text-xs font-bold text-white shadow-sm hover:bg-trust-700 disabled:opacity-60"
              >
                <BellPlus className="h-4 w-4" />
                <span>{alertSubmitting ? 'Creating Alert…' : 'Create Smart Alert'}</span>
              </button>
            </form>

            {/* Active Alerts List */}
            <div className="border-t border-slate-200 pt-4 space-y-2.5">
              <p className="text-xs font-extrabold uppercase tracking-wider text-slate-500">
                Active Alerts ({alerts.length})
              </p>

              {alerts.length === 0 ? (
                <p className="rounded-xl border border-dashed border-slate-200 bg-slate-50 p-4 text-center text-xs text-slate-500">
                  No alerts configured yet. Create your first price or quarterly-results alert above.
                </p>
              ) : (
                <div className="space-y-2">
                  {alerts.map((al) => (
                    <div
                      key={al.id}
                      data-testid={`alert-item-${al.id}`}
                      className="flex items-start justify-between gap-2 rounded-xl border border-slate-200 bg-slate-50 p-3"
                    >
                      <div className="min-w-0 space-y-0.5">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="font-mono text-xs font-extrabold text-navy-900">
                            {al.symbol}
                          </span>
                          <span className="rounded-full bg-navy-900 px-2 py-0.5 text-[10px] font-bold text-emerald-300">
                            {getAlertTypeLabel(al.alertType)}
                          </span>
                          {al.targetValue !== null && al.targetValue !== undefined && (
                            <span className="font-mono text-xs font-bold text-trust-700">
                              ₹{Number(al.targetValue).toLocaleString('en-IN')}
                            </span>
                          )}
                        </div>
                        {al.note && <p className="text-[11px] text-slate-600">{al.note}</p>}
                        <p className="text-[10px] text-slate-400">
                          Status: {al.status} · {al.createdAt}
                        </p>
                      </div>

                      <button
                        type="button"
                        onClick={() => removeSmartAlert(al.id)}
                        aria-label={`Delete alert for ${al.symbol}`}
                        className="rounded-lg p-1 text-slate-400 hover:bg-red-50 hover:text-red-600"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        </aside>
      </div>
    </div>
  );
}
