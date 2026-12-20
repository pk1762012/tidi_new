import React from 'react';
import {
  AlertTriangle,
  Building2,
  CandlestickChart,
  CheckCircle2,
  Landmark,
  Scale,
  Trash2,
  X,
} from 'lucide-react';
import { useApp } from '../context/AppContext';

function fmtNum(val, digits = 1, suffix = '') {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `${Number(val).toFixed(digits)}${suffix}`;
}

function fmtInr(val, digits = 2) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  return `₹${Number(val).toLocaleString('en-IN', {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  })}`;
}

function fmtMcapCr(val) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return '—';
  const n = Number(val);
  const bucket = n >= 20000 ? 'Large Cap' : n >= 5000 ? 'Mid Cap' : 'Small Cap';
  return `₹${Math.round(n).toLocaleString('en-IN')} Cr (${bucket})`;
}

function getBestIndex(stocks, getter, mode = 'max') {
  let bestIdx = -1;
  let bestVal = null;
  stocks.forEach((st, idx) => {
    const v = getter(st);
    if (v === null || v === undefined || !Number.isFinite(Number(v))) return;
    const num = Number(v);
    if (mode === 'minPositive' && num <= 0) return;
    if (
      bestVal === null ||
      (mode === 'max' && num > bestVal) ||
      ((mode === 'min' || mode === 'minPositive') && num < bestVal)
    ) {
      bestVal = num;
      bestIdx = idx;
    }
  });
  return bestIdx;
}

export default function StockCompareModal({ open, stocks = [], onClose, onRemove }) {
  const { openStockChart } = useApp();

  if (!open || stocks.length === 0) return null;

  const metricRows = [
    {
      label: 'Sector',
      render: (st) => st.sector || '—',
      bestIdx: -1,
    },
    {
      label: 'Sector Group',
      render: (st) => (
        <span
          className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-bold ${
            st.sectorGroup === 'BANK_NBFC_INSURER'
              ? 'bg-amber-100 text-amber-800'
              : 'bg-slate-100 text-slate-700'
          }`}
        >
          {st.sectorGroup === 'BANK_NBFC_INSURER' ? (
            <Landmark className="h-3 w-3" />
          ) : (
            <Building2 className="h-3 w-3" />
          )}
          <span>{st.sectorGroup === 'BANK_NBFC_INSURER' ? 'BFSI' : 'Non-Financial'}</span>
        </span>
      ),
      bestIdx: -1,
    },
    {
      label: 'Market Cap',
      render: (st) => fmtMcapCr(st.metrics?.marketCapCr),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.marketCapCr, 'max'),
    },
    {
      label: 'Trailing P/E',
      render: (st) => fmtNum(st.metrics?.peRatio, 1, 'x'),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.peRatio, 'minPositive'),
    },
    {
      label: 'Price / Book (P/B)',
      render: (st) => fmtNum(st.metrics?.pbRatio, 2, 'x'),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.pbRatio, 'minPositive'),
    },
    {
      label: 'Trailing EPS',
      render: (st) => fmtInr(st.metrics?.eps, 2),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.eps, 'max'),
    },
    {
      label: 'Beta',
      render: (st) => fmtNum(st.metrics?.beta, 2),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.beta, 'minPositive'),
    },
    {
      label: 'Dividend Yield',
      render: (st) => fmtNum(st.metrics?.dividendYieldPct, 2, '%'),
      bestIdx: getBestIndex(stocks, (st) => st.metrics?.dividendYieldPct, 'max'),
    },
    {
      label: 'Earnings Yield',
      render: (st) => {
        const ey =
          st.metrics?.earningsYieldPct ??
          (st.metrics?.peRatio > 0 ? Math.round((100 / st.metrics.peRatio) * 100) / 100 : null);
        return fmtNum(ey, 2, '%');
      },
      bestIdx: getBestIndex(
        stocks,
        (st) =>
          st.metrics?.earningsYieldPct ??
          (st.metrics?.peRatio > 0 ? 100 / st.metrics.peRatio : null),
        'max',
      ),
    },
    {
      label: '52-Week Low / High',
      render: (st) =>
        `${fmtInr(st.metrics?.yearLow, 0)} – ${fmtInr(st.metrics?.yearHigh, 0)}`,
      bestIdx: -1,
    },
  ];

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Side-by-Side Stock Comparison"
      data-testid="stock-compare-modal"
      className="fixed inset-0 z-50 flex items-center justify-center bg-navy-950/75 p-4 backdrop-blur-sm"
    >
      <div className="relative flex max-h-[90vh] w-full max-w-5xl flex-col overflow-hidden rounded-3xl border border-slate-200 bg-white shadow-2xl">
        {/* Header */}
        <div className="flex items-center justify-between gap-3 border-b border-slate-200 bg-navy-900 px-6 py-4 text-white">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-trust-500/20 text-emerald-300">
              <Scale className="h-5 w-5" />
            </div>
            <div>
              <h2 className="text-lg font-extrabold tracking-tight">
                Side-by-Side Fundamental Comparison ({stocks.length}/3)
              </h2>
              <p className="text-xs text-slate-300">
                Compare ratios, qualification drivers, key risks, and launch XBRL charts
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            aria-label="Close stock comparison modal"
            className="inline-flex h-9 w-9 items-center justify-center rounded-xl bg-white/10 text-white hover:bg-white/20"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Comparison Table Body */}
        <div className="flex-1 overflow-auto p-5 sm:p-6">
          <div className="overflow-x-auto">
            <table className="w-full min-w-[640px] border-collapse text-left">
              <thead>
                <tr className="border-b border-slate-200">
                  <th className="w-44 pb-4 pr-4 align-bottom text-xs font-extrabold uppercase tracking-wider text-slate-500">
                    Metric
                  </th>
                  {stocks.map((st) => {
                    const sym = st.displaySymbol || st.symbol;
                    return (
                      <th key={st.symbol} className="pb-4 px-3 align-top">
                        <div className="rounded-2xl border border-slate-200 bg-slate-50 p-3.5 space-y-2">
                          <div className="flex items-start justify-between gap-2">
                            <div className="min-w-0">
                              <p className="font-mono text-base font-extrabold text-navy-900">
                                {sym}
                              </p>
                              <p className="truncate text-xs font-medium text-slate-600">
                                {st.companyName}
                              </p>
                            </div>
                            {onRemove && (
                              <button
                                type="button"
                                onClick={() => onRemove(sym)}
                                aria-label={`Remove ${sym} from comparison`}
                                className="rounded-lg p-1 text-slate-400 hover:bg-red-50 hover:text-red-600"
                              >
                                <Trash2 className="h-3.5 w-3.5" />
                              </button>
                            )}
                          </div>
                          <button
                            type="button"
                            onClick={() => {
                              onClose();
                              openStockChart({ symbol: sym, exchange: 'NSE' });
                            }}
                            className="inline-flex w-full items-center justify-center gap-1.5 rounded-xl bg-navy-900 px-3 py-1.5 text-xs font-bold text-white hover:bg-trust-600 transition"
                          >
                            <CandlestickChart className="h-3.5 w-3.5 text-emerald-300" />
                            <span>View Chart &amp; XBRL</span>
                          </button>
                        </div>
                      </th>
                    );
                  })}
                </tr>
              </thead>

              <tbody className="divide-y divide-slate-100 text-xs sm:text-sm">
                {metricRows.map((row) => (
                  <tr key={row.label} className="hover:bg-slate-50/70">
                    <td className="py-3 pr-4 font-bold text-slate-600">{row.label}</td>
                    {stocks.map((st, idx) => {
                      const isBest = row.bestIdx === idx && stocks.length > 1;
                      return (
                        <td
                          key={`${row.label}-${st.symbol}`}
                          className={`py-3 px-3 font-mono tabular-nums ${
                            isBest
                              ? 'font-extrabold text-trust-700 bg-trust-50/40'
                              : 'font-semibold text-navy-900'
                          }`}
                        >
                          {row.render(st)}
                        </td>
                      );
                    })}
                  </tr>
                ))}

                {/* Why Qualified */}
                <tr className="align-top">
                  <td className="py-4 pr-4 font-bold text-trust-700">Why Qualified</td>
                  {stocks.map((st) => (
                    <td key={`why-${st.symbol}`} className="py-4 px-3">
                      <ul className="space-y-1.5 text-xs text-slate-700">
                        {(st.whyQualified?.length
                          ? st.whyQualified
                          : ['Passed quantitative rules for active scan']
                        ).map((reason, idx) => (
                          <li key={idx} className="flex items-start gap-1.5">
                            <CheckCircle2 className="mt-0.5 h-3.5 w-3.5 shrink-0 text-trust-600" />
                            <span>{reason}</span>
                          </li>
                        ))}
                      </ul>
                    </td>
                  ))}
                </tr>

                {/* Key Risks */}
                <tr className="align-top">
                  <td className="py-4 pr-4 font-bold text-red-700">Key Risks</td>
                  {stocks.map((st) => (
                    <td key={`risk-${st.symbol}`} className="py-4 px-3">
                      <div className="rounded-xl border border-red-200/70 bg-red-50/60 p-3">
                        <ul className="space-y-1.5 text-xs text-red-900">
                          {(st.risks?.length
                            ? st.risks
                            : ['Review latest quarterly disclosures and governance checks.']
                          ).map((risk, idx) => (
                            <li key={idx} className="flex items-start gap-1.5">
                              <AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0 text-red-600" />
                              <span>{risk}</span>
                            </li>
                          ))}
                        </ul>
                      </div>
                    </td>
                  ))}
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        {/* Footer SEBI Notice */}
        <div className="border-t border-slate-200 bg-slate-50 px-6 py-3 text-[11px] text-slate-600 flex flex-wrap items-center justify-between gap-2">
          <span>
            Educational ratio comparison only — not a buy, sell, or hold recommendation.
          </span>
          <button
            type="button"
            onClick={onClose}
            className="rounded-xl bg-navy-900 px-4 py-1.5 text-xs font-bold text-white hover:bg-navy-800"
          >
            Done
          </button>
        </div>
      </div>
    </div>
  );
}
