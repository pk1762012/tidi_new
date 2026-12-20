import React, { useEffect, useState } from 'react';
import {
  CheckCircle2,
  Crown,
  Headphones,
  HelpCircle,
  Lock,
  MapPin,
  MessageSquarePlus,
  Pause,
  Play,
  Send,
  ShieldCheck,
  ThumbsUp,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useAudioPlayer } from '../context/AudioContext';
import { useLanguage } from '../context/LanguageContext';
import {
  fetchCommunityQa,
  submitCommunityQuestion,
  upvoteCommunityQuestion,
} from '../lib/api';
import MarketPulsePollCard from '../components/MarketPulsePollCard';

const QA_CATEGORIES = [
  'Fundamentals',
  'Financial Planning',
  'BFSI Analysis',
  'Risk Discipline',
  'Portfolio Allocation',
];

export default function CommunityPage() {
  const { isPro, openUpgradeModal } = useApp();
  const { currentTrack, isPlaying, playTrack } = useAudioPlayer();
  const { lang } = useLanguage();

  const [qaItems, setQaItems] = useState([]);
  const [weeklyFreeLimit, setWeeklyFreeLimit] = useState(3);
  const [loading, setLoading] = useState(true);

  // Composer state (Pro users)
  const [questionText, setQuestionText] = useState('');
  const [category, setCategory] = useState(QA_CATEGORIES[0]);
  const [city, setCity] = useState('Bengaluru');
  const [submitting, setSubmitting] = useState(false);
  const [submitMessage, setSubmitMessage] = useState('');
  const [submitError, setSubmitError] = useState('');

  useEffect(() => {
    let mounted = true;
    fetchCommunityQa().then((res) => {
      if (!mounted) return;
      setQaItems(res.data?.items || []);
      setWeeklyFreeLimit(res.data?.weeklyFreeLimit || 3);
      setLoading(false);
    });
    return () => {
      mounted = false;
    };
  }, []);

  const visibleItems = isPro ? qaItems : qaItems.slice(0, weeklyFreeLimit);
  const hiddenCount = isPro ? 0 : Math.max(0, qaItems.length - weeklyFreeLimit);

  const handleUpvote = async (item) => {
    if (item.userUpvoted) return;
    setQaItems((prev) =>
      prev.map((q) =>
        q.id === item.id ? { ...q, upvotes: (q.upvotes || 0) + 1, userUpvoted: true } : q,
      ),
    );
    const res = await upvoteCommunityQuestion(item.id);
    if (res.upvotes !== null && res.upvotes !== undefined) {
      setQaItems((prev) =>
        prev.map((q) => (q.id === item.id ? { ...q, upvotes: res.upvotes } : q)),
      );
    }
  };

  const handlePlayAnswerAudio = (item) => {
    const title = lang === 'kn' && item.questionKn ? item.questionKn : item.question;
    playTrack({
      id: `qa-audio-${item.id}`,
      title: `Ask Manoj: ${title}`,
      speaker: 'Manoj Kumar · SEBI RA',
      audioUrl:
        item.answerAudioUrl && item.answerAudioUrl.startsWith('http')
          ? item.answerAudioUrl
          : null,
      durationSeconds: item.answerDurationSec || 65,
      requiresPro: false,
    });
  };

  const handleSubmitQuestion = async (e) => {
    e.preventDefault();
    setSubmitError('');
    setSubmitMessage('');
    if (!questionText.trim()) {
      setSubmitError('Please write your investing or financial-planning question.');
      return;
    }

    setSubmitting(true);
    const res = await submitCommunityQuestion({
      question: questionText.trim(),
      category,
      city: city.trim() || 'Karnataka',
    });
    setSubmitting(false);

    if (!res.ok) {
      if (res.requiresPro) {
        openUpgradeModal('YTKANNADA', 'community_ask_manoj');
      }
      setSubmitError(res.error || 'Could not submit question.');
      return;
    }

    if (res.item) {
      setQaItems((prev) => [res.item, ...prev]);
    }
    setQuestionText('');
    setSubmitMessage('Question submitted to Manoj’s weekly Q&A queue!');
  };

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6 lg:px-8">
      {/* Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-gold-400">
          <HelpCircle className="h-3.5 w-3.5" />
          <span>
            {lang === 'kn'
              ? 'ಮನೋಜ್ ಅವರನ್ನು ಕೇಳಿ · ಕನ್ನಡ + ಇಂಗ್ಲಿಷ್ ಹೂಡಿಕೆದಾರರ ಸಮುದಾಯ'
              : 'Ask Manoj · Bilingual Kannada + English Investor Hub'}
          </span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {lang === 'kn'
            ? '“ಮನೋಜ್ ಅವರನ್ನು ಕೇಳಿ” ಪ್ರಶ್ನೋತ್ತರ & ಸಮುದಾಯ'
            : '“Ask Manoj” Q&A & Community Hub'}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">
          {lang === 'kn'
            ? 'ವಾರದ ಟಾಪ್ 3 ಉತ್ತರಿಸಿದ ಹೂಡಿಕೆದಾರರ ಪ್ರಶ್ನೆಗಳು (ಕನ್ನಡ + ಇಂಗ್ಲಿಷ್ ಆಡಿಯೋ ಸಹಿತ) ಮತ್ತು ದೈನಂದಿನ ಮಾರ್ಕೆಟ್ ಪಲ್ಸ್ ಪೋಲ್.'
            : 'Read & listen to the top 3 answered Kannada + English investor Q&As every week, upvote community questions, and vote in today’s Market Pulse Poll.'}
        </p>
      </div>

      {/* Educational SEBI Notice */}
      <div className="rounded-2xl border border-slate-200 bg-white p-4 text-xs text-slate-600 flex items-start gap-2.5">
        <ShieldCheck className="h-4 w-4 shrink-0 text-trust-600 mt-0.5" />
        <span>
          Community Q&amp;A responses are general educational discussions on financial planning,
          ratios, and risk discipline — not personalised investment advice or individual buy/sell
          recommendations.
        </span>
      </div>

      <div className="grid grid-cols-1 gap-8 lg:grid-cols-12">
        {/* Left: Weekly Q&A Feed + Ask Composer (7 cols) */}
        <div className="lg:col-span-7 space-y-6">
          {/* Ask Manoj Question Composer */}
          <section
            data-testid="ask-manoj-composer"
            className="surface-card overflow-hidden"
          >
            <div className="border-b border-slate-200 bg-slate-50 px-5 py-3.5 flex items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <MessageSquarePlus className="h-4 w-4 text-trust-600" />
                <h2 className="text-sm font-extrabold text-navy-900">
                  {lang === 'kn' ? 'ಮನೋಜ್ ಅವರಿಗೆ ಪ್ರಶ್ನೆ ಕೇಳಿ' : 'Ask a Question to Manoj'}
                </h2>
              </div>
              <span className="rounded-full bg-gold-50 border border-gold-400/50 px-2.5 py-0.5 text-[10px] font-bold uppercase text-gold-700">
                Pro Subscribers
              </span>
            </div>

            {isPro ? (
              <form onSubmit={handleSubmitQuestion} className="p-5 space-y-3">
                <textarea
                  rows={3}
                  aria-label="Your question for Manoj"
                  value={questionText}
                  onChange={(e) => setQuestionText(e.target.value)}
                  placeholder="Ask about fundamental ratios, BFSI metrics, asset allocation, or portfolio discipline…"
                  className="w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-navy-900 focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                />

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <select
                    aria-label="Question category"
                    value={category}
                    onChange={(e) => setCategory(e.target.value)}
                    className="rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs font-semibold text-navy-900 focus:border-trust-600 focus:outline-none"
                  >
                    {QA_CATEGORIES.map((cat) => (
                      <option key={cat} value={cat}>
                        {cat}
                      </option>
                    ))}
                  </select>

                  <input
                    type="text"
                    aria-label="Your city"
                    value={city}
                    onChange={(e) => setCity(e.target.value)}
                    placeholder="City (e.g. Mysuru, Bengaluru)"
                    className="rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs text-navy-900 focus:border-trust-600 focus:outline-none"
                  />
                </div>

                {submitError && (
                  <p className="rounded-xl bg-red-50 px-3 py-2 text-xs font-semibold text-red-700">
                    {submitError}
                  </p>
                )}
                {submitMessage && (
                  <p className="flex items-center gap-1.5 rounded-xl bg-trust-50 px-3 py-2 text-xs font-semibold text-trust-800">
                    <CheckCircle2 className="h-4 w-4 text-trust-600" />
                    <span>{submitMessage}</span>
                  </p>
                )}

                <button
                  type="submit"
                  disabled={submitting}
                  className="inline-flex items-center gap-2 rounded-xl bg-navy-900 px-4 py-2.5 text-xs font-bold text-white hover:bg-navy-800 disabled:opacity-60"
                >
                  <Send className="h-3.5 w-3.5 text-emerald-400" />
                  <span>{submitting ? 'Submitting…' : 'Submit Question to Manoj'}</span>
                </button>
              </form>
            ) : (
              <div className="p-5 flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                <div className="space-y-1">
                  <p className="flex items-center gap-1.5 text-sm font-extrabold text-navy-900">
                    <Lock className="h-4 w-4 text-gold-600" />
                    <span>Direct Question Submissions Are Open for TIDI Pro</span>
                  </p>
                  <p className="text-xs text-slate-600">
                    Free readers get the top {weeklyFreeLimit} answered Kannada + English Q&amp;As
                    each week. Upgrade to TIDI Pro to submit your own questions to Manoj.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => openUpgradeModal('YTKANNADA', 'community_ask_manoj')}
                  className="inline-flex shrink-0 items-center gap-1.5 rounded-xl bg-trust-600 px-4 py-2.5 text-xs font-bold text-white hover:bg-trust-700"
                >
                  <Crown className="h-3.5 w-3.5 text-gold-400" />
                  <span>Unlock with Pro</span>
                </button>
              </div>
            )}
          </section>

          {/* Top Weekly Answered Q&As */}
          <section className="space-y-4">
            <div className="flex items-center justify-between">
              <h2 className="text-xl font-extrabold text-navy-900">
                {lang === 'kn'
                  ? `ವಾರದ ಟಾಪ್ ${weeklyFreeLimit} ಉತ್ತರಿಸಿದ ಪ್ರಶ್ನೆಗಳು`
                  : `Top ${weeklyFreeLimit} Answered Investor Q&As This Week`}
              </h2>
              <span className="font-mono text-xs text-slate-500">
                {visibleItems.length} shown
              </span>
            </div>

            {loading ? (
              <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
                Loading community Q&amp;As…
              </div>
            ) : (
              <div className="space-y-4">
                {visibleItems.map((item) => {
                  const qText = lang === 'kn' && item.questionKn ? item.questionKn : item.question;
                  const aText =
                    lang === 'kn' && item.answerTextKn ? item.answerTextKn : item.answerText;
                  const isThisPlaying =
                    isPlaying && currentTrack?.id === `qa-audio-${item.id}`;

                  return (
                    <article
                      key={item.id}
                      data-testid={`qa-card-${item.id}`}
                      className="surface-card p-5 space-y-3.5"
                    >
                      <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="rounded-full bg-navy-900/5 px-2.5 py-0.5 text-[11px] font-bold text-navy-900">
                            {item.category}
                          </span>
                          <span className="inline-flex items-center gap-1 text-slate-500">
                            <MapPin className="h-3 w-3 text-slate-400" />
                            <span>
                              {item.askedBy} · {item.city}
                            </span>
                          </span>
                        </div>
                        {item.answeredAt && (
                          <span className="font-mono text-[11px] text-slate-400">
                            {String(item.answeredAt).slice(0, 10)}
                          </span>
                        )}
                      </div>

                      <h3 className="text-base font-extrabold text-navy-900 leading-snug">
                        {qText}
                      </h3>

                      {aText ? (
                        <div className="rounded-xl border border-trust-500/20 bg-trust-50/50 p-4 space-y-2.5">
                          <div className="flex items-center justify-between gap-2">
                            <span className="text-[11px] font-extrabold uppercase tracking-wider text-trust-700">
                              Manoj Kumar (SEBI RA) · Answer
                            </span>
                            {item.answerAudioUrl && (
                              <button
                                type="button"
                                onClick={() => handlePlayAnswerAudio(item)}
                                aria-label={`Listen to Manoj audio answer for ${item.id}`}
                                className={`inline-flex items-center gap-1.5 rounded-lg px-2.5 py-1 text-[11px] font-bold transition ${
                                  isThisPlaying
                                    ? 'bg-trust-600 text-white'
                                    : 'bg-navy-900 text-white hover:bg-trust-600'
                                }`}
                              >
                                {isThisPlaying ? (
                                  <Pause className="h-3 w-3" />
                                ) : (
                                  <Play className="h-3 w-3" />
                                )}
                                <Headphones className="h-3 w-3 text-emerald-300" />
                                <span>
                                  {isThisPlaying
                                    ? 'Pause Audio'
                                    : `Listen (${item.answerDurationSec || 65}s)`}
                                </span>
                              </button>
                            )}
                          </div>
                          <p className="text-xs sm:text-sm leading-relaxed text-slate-700">
                            {aText}
                          </p>
                        </div>
                      ) : (
                        <p className="rounded-xl border border-dashed border-slate-200 bg-slate-50 px-3.5 py-2.5 text-xs text-slate-500">
                          Queued for Manoj’s weekly Q&amp;A review — upvote to prioritise!
                        </p>
                      )}

                      <div className="flex items-center justify-between border-t border-slate-100 pt-2.5">
                        <button
                          type="button"
                          onClick={() => handleUpvote(item)}
                          data-testid={`qa-upvote-${item.id}`}
                          className={`inline-flex items-center gap-1.5 rounded-xl border px-3 py-1.5 text-xs font-bold transition ${
                            item.userUpvoted
                              ? 'border-trust-600 bg-trust-50 text-trust-700'
                              : 'border-slate-200 bg-white text-slate-700 hover:border-trust-500 hover:text-trust-700'
                          }`}
                        >
                          <ThumbsUp className="h-3.5 w-3.5" />
                          <span>{item.userUpvoted ? 'Upvoted' : 'Upvote'}</span>
                          <span className="font-mono tabular-nums">({item.upvotes || 0})</span>
                        </button>

                        <span className="text-[11px] text-slate-400">
                          Bilingual EN / ಕನ್ನಡ
                        </span>
                      </div>
                    </article>
                  );
                })}

                {hiddenCount > 0 && (
                  <div className="surface-card p-5 text-center space-y-2.5">
                    <p className="text-sm font-extrabold text-navy-900">
                      +{hiddenCount} more archived Q&amp;As available in TIDI Pro
                    </p>
                    <button
                      type="button"
                      onClick={() => openUpgradeModal('YTKANNADA', 'community_archive')}
                      className="inline-flex items-center gap-1.5 rounded-xl bg-trust-600 px-4 py-2 text-xs font-bold text-white hover:bg-trust-700"
                    >
                      <Crown className="h-3.5 w-3.5 text-gold-400" />
                      <span>Unlock Full Q&amp;A Archive</span>
                    </button>
                  </div>
                )}
              </div>
            )}
          </section>
        </div>

        {/* Right: Embedded Daily Market Pulse Poll (5 cols) */}
        <aside className="lg:col-span-5 space-y-5">
          <MarketPulsePollCard compact />
        </aside>
      </div>
    </div>
  );
}
