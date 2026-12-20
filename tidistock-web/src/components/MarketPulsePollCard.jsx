import React, { useEffect, useState } from 'react';
import { BarChart3, CheckCircle2, Flame, Snowflake, Users } from 'lucide-react';
import { useLanguage } from '../context/LanguageContext';
import { fetchTodayPoll, voteTodayPoll } from '../lib/api';

export default function MarketPulsePollCard({ compact = false }) {
  const { lang } = useLanguage();
  const [poll, setPoll] = useState(null);
  const [loading, setLoading] = useState(true);
  const [votingId, setVotingId] = useState(null);

  useEffect(() => {
    let mounted = true;
    fetchTodayPoll().then((res) => {
      if (!mounted) return;
      setPoll(res.data);
      setLoading(false);
    });
    return () => {
      mounted = false;
    };
  }, []);

  const handleVote = async (optionId) => {
    if (!poll || votingId || poll.userVoteOptionId) return;
    setVotingId(optionId);
    const res = await voteTodayPoll(poll.id, optionId);
    setPoll(res.data);
    setVotingId(null);
  };

  if (loading) {
    return (
      <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
        {lang === 'kn' ? 'ಇಂದಿನ ಮಾರ್ಕೆಟ್ ಪಲ್ಸ್ ಪೋಲ್ ಲೋಡ್ ಆಗುತ್ತಿದೆ…' : 'Loading today’s Market Pulse Poll…'}
      </div>
    );
  }

  if (!poll) return null;

  const hasVoted = Boolean(poll.userVoteOptionId);
  const questionText = lang === 'kn' && poll.questionKn ? poll.questionKn : poll.question;
  const explanationText =
    lang === 'kn' && poll.explanationKn ? poll.explanationKn : poll.explanation;

  return (
    <section
      data-testid="market-pulse-poll-card"
      className="surface-card flex flex-col justify-between overflow-hidden"
    >
      <div className="border-b border-slate-200 bg-gradient-to-r from-navy-950 via-navy-900 to-navy-800 px-5 py-4 text-white">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="inline-flex items-center gap-1.5 rounded-full bg-trust-500/20 px-2.5 py-0.5 text-[11px] font-bold text-emerald-300">
            <BarChart3 className="h-3.5 w-3.5" />
            <span>{lang === 'kn' ? 'ದೈನಂದಿನ 1-ಟ್ಯಾಪ್ ಪೋಲ್' : 'Daily 1-Tap Market Pulse'}</span>
          </span>

          <div className="flex items-center gap-1.5">
            <span
              data-testid="poll-streak-badge"
              className="inline-flex items-center gap-1 rounded-full bg-amber-500/20 px-2.5 py-0.5 font-mono text-[11px] font-bold text-amber-300"
            >
              <Flame className="h-3.5 w-3.5 text-amber-400" />
              <span>
                {poll.streakCount || 1}d {lang === 'kn' ? 'ಸ್ಟ್ರೀಕ್' : 'Streak'}
              </span>
            </span>

            <span
              title="1 free streak freeze per month protects your daily learning streak if you miss a day"
              className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[10px] font-bold ${
                poll.freezeAvailable && !poll.freezeUsedThisMonth
                  ? 'bg-sky-500/20 text-sky-200'
                  : 'bg-white/10 text-slate-300'
              }`}
            >
              <Snowflake className="h-3 w-3" />
              <span>
                {poll.freezeAvailable && !poll.freezeUsedThisMonth
                  ? lang === 'kn'
                    ? '1/ತಿಂಗಳು ಫ್ರೀಜ್'
                    : '1/mo Freeze Ready'
                  : lang === 'kn'
                    ? 'ಫ್ರೀಜ್ ಬಳಸಲಾಗಿದೆ'
                    : 'Freeze Used'}
              </span>
            </span>
          </div>
        </div>

        <h3 className={`mt-3 font-extrabold leading-snug text-white ${compact ? 'text-base' : 'text-lg'}`}>
          {questionText}
        </h3>
      </div>

      <div className="flex-1 p-5 space-y-3">
        <div className="space-y-2.5">
          {poll.options.map((opt) => {
            const label = lang === 'kn' && opt.labelKn ? opt.labelKn : opt.label;
            const isSelected = poll.userVoteOptionId === opt.id;
            const pct = Number.isFinite(opt.pct) ? opt.pct : 0;

            return (
              <button
                key={opt.id}
                type="button"
                disabled={hasVoted || Boolean(votingId)}
                onClick={() => handleVote(opt.id)}
                data-testid={`poll-option-${opt.id}`}
                className={`relative w-full overflow-hidden rounded-xl border p-3 text-left transition-all ${
                  hasVoted
                    ? isSelected
                      ? 'border-trust-600 bg-trust-50/40'
                      : 'border-slate-200 bg-slate-50/60'
                    : 'border-slate-200 bg-white hover:border-trust-500 hover:bg-trust-50/30 cursor-pointer'
                }`}
              >
                {hasVoted && (
                  <div
                    aria-hidden="true"
                    style={{ width: `${Math.max(4, pct)}%` }}
                    className={`absolute inset-y-0 left-0 transition-all duration-500 ${
                      isSelected ? 'bg-trust-500/20' : 'bg-slate-200/60'
                    }`}
                  />
                )}

                <div className="relative flex items-center justify-between gap-3 text-xs sm:text-sm">
                  <span className="flex items-center gap-2 font-bold text-navy-900">
                    {isSelected && <CheckCircle2 className="h-4 w-4 shrink-0 text-trust-600" />}
                    <span>{label}</span>
                  </span>
                  {hasVoted ? (
                    <span className="shrink-0 font-mono text-xs font-extrabold text-navy-900 tabular-nums">
                      {pct}%
                    </span>
                  ) : (
                    <span className="shrink-0 rounded-md bg-slate-100 px-2 py-0.5 text-[10px] font-bold text-slate-500">
                      {votingId === opt.id ? '…' : lang === 'kn' ? 'ವೋಟ್' : 'Tap'}
                    </span>
                  )}
                </div>
              </button>
            );
          })}
        </div>

        {hasVoted && explanationText && (
          <p className="rounded-xl border border-trust-500/20 bg-trust-50/60 p-3 text-xs leading-relaxed text-slate-700">
            {explanationText}
          </p>
        )}
      </div>

      <div className="flex items-center justify-between border-t border-slate-100 bg-slate-50/70 px-5 py-3 text-[11px] text-slate-500">
        <span className="inline-flex items-center gap-1.5 font-semibold">
          <Users className="h-3.5 w-3.5 text-slate-400" />
          <span className="font-mono tabular-nums">
            {(poll.totalVotes || 0).toLocaleString('en-IN')}{' '}
            {lang === 'kn' ? 'ಮತಗಳು' : 'community votes'}
          </span>
        </span>
        <span className="font-mono">{poll.date}</span>
      </div>
    </section>
  );
}
