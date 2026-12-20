import React, { useEffect, useRef, useState } from 'react';
import {
  BookOpen,
  Calendar,
  CheckCircle2,
  Clock,
  GraduationCap,
  Info,
  Languages,
  MapPin,
  PictureInPicture2,
  PlayCircle,
  ShieldCheck,
  Sparkles,
  Users,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { registerCourseLead, registerWorkshopLead } from '../lib/api';
import { getAttributionPayload } from '../lib/attribution';

export default function AcademyPage() {
  const { academy } = useApp();
  const { L, t } = useLanguage();
  const videoRef = useRef(null);

  const course = academy?.course;
  const workshops = academy?.workshops || [];

  const [pipSupported, setPipSupported] = useState(false);
  const [isPipActive, setIsPipActive] = useState(false);
  const [pipNotice, setPipNotice] = useState('');

  // Workshop native registration state
  const [selectedWorkshopId, setSelectedWorkshopId] = useState(workshops[0]?.id || '');
  const [wsForm, setWsForm] = useState({
    name: '',
    phone: '',
    email: '',
    preferredLanguage: 'kn',
    experienceLevel: 'beginner',
    consentAccepted: false,
  });
  const [wsSubmitting, setWsSubmitting] = useState(false);
  const [wsResult, setWsResult] = useState(null);
  const [wsError, setWsError] = useState('');

  // Course callback request state
  const [courseLead, setCourseLead] = useState({ name: '', phone: '' });
  const [courseSaved, setCourseSaved] = useState(null);

  useEffect(() => {
    setPipSupported(
      typeof document !== 'undefined' &&
        'pictureInPictureEnabled' in document &&
        Boolean(document.pictureInPictureEnabled),
    );
  }, []);

  useEffect(() => {
    const videoEl = videoRef.current;
    if (!videoEl) return undefined;
    const onEnter = () => setIsPipActive(true);
    const onLeave = () => setIsPipActive(false);
    videoEl.addEventListener('enterpictureinpicture', onEnter);
    videoEl.addEventListener('leavepictureinpicture', onLeave);
    return () => {
      videoEl.removeEventListener('enterpictureinpicture', onEnter);
      videoEl.removeEventListener('leavepictureinpicture', onLeave);
    };
  }, []);

  const handleTogglePiP = async () => {
    setPipNotice('');
    const videoEl = videoRef.current;
    if (!videoEl) return;
    try {
      if (document.pictureInPictureElement) {
        await document.exitPictureInPicture();
        return;
      }
      if (typeof videoEl.requestPictureInPicture === 'function') {
        if (videoEl.readyState < 1) {
          await videoEl.play().catch(() => {});
        }
        await videoEl.requestPictureInPicture();
      } else {
        setPipNotice('Picture-in-Picture is not supported in this browser.');
      }
    } catch {
      setPipNotice('Start video playback first, then tap Picture-in-Picture to float the lesson.');
    }
  };

  const selectedWorkshop = workshops.find((w) => w.id === selectedWorkshopId) || workshops[0];

  const handleWorkshopSubmit = async (e) => {
    e.preventDefault();
    setWsError('');
    if (!wsForm.name.trim() || !wsForm.phone.trim()) {
      setWsError('Please enter your full name and WhatsApp / mobile number.');
      return;
    }
    if (!wsForm.consentAccepted) {
      setWsError('Please check the consent box to receive workshop venue & confirmation updates.');
      return;
    }

    setWsSubmitting(true);
    const res = await registerWorkshopLead({
      workshopId: selectedWorkshop?.id,
      city: selectedWorkshop?.city,
      ...wsForm,
    });
    setWsSubmitting(false);
    setWsResult(res);
  };

  const handleCourseLeadSubmit = async (e) => {
    e.preventDefault();
    if (!courseLead.name.trim() || !courseLead.phone.trim()) return;
    const res = await registerCourseLead({
      courseId: course?.id,
      name: courseLead.name.trim(),
      phone: courseLead.phone.trim(),
    });
    setCourseSaved(res);
  };

  if (!course) return null;
  const attr = getAttributionPayload();

  return (
    <div className="mx-auto max-w-7xl space-y-12 px-4 py-8 sm:px-6 lg:px-8">
      {/* Page Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-gold-400">
          <GraduationCap className="h-3.5 w-3.5" />
          <span>Investor Education · Kannada &amp; English</span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {t.academy.title}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">{t.academy.subtitle}</p>
      </div>

      {/* Featured Financial Planning Course with In-App HTML5 Video + Native PiP */}
      <section className="surface-card overflow-hidden">
        <div className="grid grid-cols-1 lg:grid-cols-12">
          {/* Video Player Column */}
          <div className="lg:col-span-7 bg-navy-950 p-5 sm:p-6 flex flex-col justify-between text-white space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-full border border-gold-400/40 bg-gold-500/15 px-3 py-1 text-xs font-bold text-amber-200">
                <Sparkles className="h-3.5 w-3.5 text-gold-400" />
                <span>{L(course.proBonusBadge)}</span>
              </span>

              <button
                type="button"
                onClick={handleTogglePiP}
                disabled={!pipSupported}
                className="inline-flex items-center gap-1.5 rounded-xl border border-white/15 bg-white/10 px-3 py-1.5 text-xs font-bold text-white transition hover:bg-trust-500 hover:text-navy-950 disabled:opacity-50"
              >
                <PictureInPicture2 className="h-3.5 w-3.5" />
                <span>{isPipActive ? t.academy.pipActive : t.academy.pipButton}</span>
              </button>
            </div>

            {/* HTML5 Video Player supporting native requestPictureInPicture() */}
            <div className="relative overflow-hidden rounded-2xl border border-white/10 bg-black aspect-video">
              <video
                ref={videoRef}
                controls
                playsInline
                preload="metadata"
                crossOrigin="anonymous"
                className="h-full w-full object-cover"
              >
                <source src={course.previewVideoUrl} type="video/mp4" />
                Your browser does not support HTML5 video playback.
              </video>
            </div>

            {pipNotice && (
              <p className="text-xs text-amber-300">{pipNotice}</p>
            )}

            <div className="flex flex-wrap items-center justify-between gap-3 text-xs text-slate-300">
              <span className="inline-flex items-center gap-1.5">
                <Clock className="h-3.5 w-3.5 text-trust-500" />
                <span>{course.totalDuration}</span>
              </span>
              <span className="inline-flex items-center gap-1.5">
                <Languages className="h-3.5 w-3.5 text-gold-400" />
                <span>{course.languages}</span>
              </span>
              <span className="inline-flex items-center gap-1.5">
                <PlayCircle className="h-3.5 w-3.5 text-emerald-400" />
                <span>Keep watching in PiP while browsing Stock Scans</span>
              </span>
            </div>
          </div>

          {/* Course Details + Syllabus Column */}
          <div className="lg:col-span-5 p-6 flex flex-col justify-between space-y-5">
            <div className="space-y-3">
              <h2 className="text-xl sm:text-2xl font-extrabold text-navy-900 leading-snug">
                {L(course.title)}
              </h2>
              <p className="text-xs sm:text-sm leading-relaxed text-slate-600">
                {L(course.subtitle)}
              </p>

              <div className="pt-2 space-y-2">
                <p className="flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-navy-900">
                  <BookOpen className="h-3.5 w-3.5 text-trust-600" />
                  <span>Course Syllabus</span>
                </p>
                <div className="max-h-60 space-y-1.5 overflow-y-auto pr-1 thin-scroll">
                  {course.modules.map((mod) => (
                    <div
                      key={mod.num}
                      className="flex items-center justify-between gap-2 rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-xs"
                    >
                      <div className="flex items-center gap-2 min-w-0">
                        <span className="font-mono font-bold text-trust-700">{mod.num}</span>
                        <span className="truncate font-semibold text-slate-800">
                          {L(mod.title)}
                        </span>
                      </div>
                      <span className="shrink-0 font-mono text-[11px] text-slate-500">
                        {mod.duration}
                      </span>
                    </div>
                  ))}
                </div>
              </div>
            </div>

            {/* Course Offline Enrollment Request (SEBI-compliant separation) */}
            <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4 space-y-3">
              <p className="text-xs font-extrabold text-navy-900">
                Request Course Batch &amp; Pro Research Bundle Details
              </p>
              {courseSaved ? (
                <div className="flex items-center gap-2 text-xs font-bold text-trust-700">
                  <CheckCircle2 className="h-4 w-4 shrink-0" />
                  <span>
                    Saved (Ref {courseSaved.ref}). Our Kannada/English academic desk will reach out
                    on WhatsApp shortly.
                  </span>
                </div>
              ) : (
                <form onSubmit={handleCourseLeadSubmit} className="space-y-2">
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                    <input
                      type="text"
                      required
                      value={courseLead.name}
                      onChange={(e) => setCourseLead((c) => ({ ...c, name: e.target.value }))}
                      placeholder="Your Name"
                      className="rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs focus:border-trust-600 focus:outline-none"
                    />
                    <input
                      type="tel"
                      required
                      value={courseLead.phone}
                      onChange={(e) => setCourseLead((c) => ({ ...c, phone: e.target.value }))}
                      placeholder="WhatsApp Mobile"
                      className="rounded-xl border border-slate-300 bg-white px-3 py-2 text-xs focus:border-trust-600 focus:outline-none"
                    />
                  </div>
                  <button
                    type="submit"
                    className="w-full rounded-xl bg-navy-900 px-4 py-2.5 text-xs font-bold text-white hover:bg-navy-800"
                  >
                    Request Syllabus &amp; Next Batch Dates
                  </button>
                </form>
              )}
            </div>
          </div>
        </div>
      </section>

      {/* Karnataka Investor Meetings & Workshops — Native Registration Form */}
      <section id="workshops" className="scroll-mt-20 space-y-6">
        <div className="max-w-3xl">
          <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
            {t.academy.workshopsTitle}
          </h2>
          <p className="mt-1.5 text-sm text-slate-600">{t.academy.workshopsSubtitle}</p>
        </div>

        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Workshop Cards (7 cols) */}
          <div className="lg:col-span-7 space-y-4">
            {workshops.map((ws) => {
              const selected = ws.id === selectedWorkshop?.id;
              return (
                <button
                  key={ws.id}
                  type="button"
                  onClick={() => {
                    setSelectedWorkshopId(ws.id);
                    setWsResult(null);
                  }}
                  className={`w-full rounded-2xl border p-5 text-left transition-all ${
                    selected
                      ? 'border-trust-600 bg-trust-50/40 ring-2 ring-trust-600/20 shadow-card'
                      : 'border-slate-200 bg-white hover:border-slate-300'
                  }`}
                >
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-1.5 text-base font-extrabold text-navy-900">
                      <MapPin className="h-4 w-4 text-trust-600" />
                      <span>
                        {ws.city} ({ws.cityKn})
                      </span>
                    </span>
                    <span className="inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2.5 py-0.5 text-xs font-bold text-emerald-800">
                      <Users className="h-3 w-3" />
                      <span>{ws.seatsLeft} / {ws.totalSeats} seats left</span>
                    </span>
                  </div>

                  <p className="mt-2 text-sm font-bold text-slate-800">{L(ws.topic)}</p>
                  <p className="mt-1 text-xs text-slate-600">{ws.venue}</p>

                  <div className="mt-3 flex flex-wrap items-center gap-4 text-xs font-semibold text-slate-600">
                    <span className="inline-flex items-center gap-1">
                      <Calendar className="h-3.5 w-3.5 text-slate-400" />
                      <span>{ws.date}</span>
                    </span>
                    <span className="inline-flex items-center gap-1">
                      <Clock className="h-3.5 w-3.5 text-slate-400" />
                      <span>{ws.time}</span>
                    </span>
                    <span className="rounded bg-slate-100 px-2 py-0.5 font-kannada text-navy-900">
                      {ws.language}
                    </span>
                  </div>
                </button>
              );
            })}

            <div className="rounded-xl border border-slate-200 bg-slate-50 p-3.5 text-xs text-slate-600 flex items-start gap-2.5">
              <Info className="h-4 w-4 shrink-0 text-slate-500 mt-0.5" />
              <span>{t.academy.offlineNote}</span>
            </div>
          </div>

          {/* Native Workshop Registration Form (5 cols) */}
          <div className="lg:col-span-5">
            <div className="surface-card p-6 space-y-5">
              <div>
                <span className="text-[11px] font-bold uppercase tracking-wider text-trust-700">
                  Native Workshop Registration
                </span>
                <h3 className="mt-1 text-xl font-extrabold text-navy-900">
                  Reserve Seat: {selectedWorkshop?.city}
                </h3>
                <p className="mt-0.5 text-xs text-slate-500">
                  {selectedWorkshop?.date} · {selectedWorkshop?.time}
                </p>
              </div>

              {wsResult ? (
                <div className="rounded-2xl border border-trust-500/30 bg-trust-50 p-5 space-y-3 text-center">
                  <CheckCircle2 className="mx-auto h-10 w-10 text-trust-600" />
                  <h4 className="text-lg font-extrabold text-navy-900">
                    Workshop Seat Reserved!
                  </h4>
                  <p className="text-xs text-slate-700">
                    Reference <strong className="font-mono">{wsResult.registrationRef}</strong> for{' '}
                    <strong>{selectedWorkshop?.city}</strong>. Our Karnataka branch coordinator will
                    confirm your hall pass on WhatsApp.
                  </p>
                  <p className="text-[11px] font-mono text-trust-700">
                    Attribution ({attr.consent_granted ? '_rch_ads captured' : 'consent off'}) ·
                    Bonus Pro code: {selectedWorkshop?.couponPerk}
                  </p>
                  <button
                    type="button"
                    onClick={() => setWsResult(null)}
                    className="rounded-xl bg-navy-900 px-4 py-2 text-xs font-bold text-white"
                  >
                    Register Another Attendee
                  </button>
                </div>
              ) : (
                <form onSubmit={handleWorkshopSubmit} className="space-y-3.5">
                  <div>
                    <label className="block text-xs font-bold text-slate-700 mb-1">
                      Full Name *
                    </label>
                    <input
                      type="text"
                      required
                      value={wsForm.name}
                      onChange={(e) => setWsForm((f) => ({ ...f, name: e.target.value }))}
                      placeholder="e.g. Rajesh Kulkarni"
                      className="w-full rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-bold text-slate-700 mb-1">
                      WhatsApp Mobile Number *
                    </label>
                    <input
                      type="tel"
                      required
                      value={wsForm.phone}
                      onChange={(e) => setWsForm((f) => ({ ...f, phone: e.target.value }))}
                      placeholder="+91 98XXX XXXXX"
                      className="w-full rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-bold text-slate-700 mb-1">
                      Email Address
                    </label>
                    <input
                      type="email"
                      value={wsForm.email}
                      onChange={(e) => setWsForm((f) => ({ ...f, email: e.target.value }))}
                      placeholder="you@example.com"
                      className="w-full rounded-xl border border-slate-300 px-3.5 py-2.5 text-sm focus:border-trust-600 focus:outline-none focus:ring-2 focus:ring-trust-600/20"
                    />
                  </div>

                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <label className="block text-xs font-bold text-slate-700 mb-1">
                        Preferred Language
                      </label>
                      <select
                        value={wsForm.preferredLanguage}
                        onChange={(e) =>
                          setWsForm((f) => ({ ...f, preferredLanguage: e.target.value }))
                        }
                        className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2.5 text-sm focus:border-trust-600 focus:outline-none"
                      >
                        <option value="kn">ಕನ್ನಡ (Kannada)</option>
                        <option value="en">English</option>
                        <option value="both">Both</option>
                      </select>
                    </div>

                    <div>
                      <label className="block text-xs font-bold text-slate-700 mb-1">
                        Investing Experience
                      </label>
                      <select
                        value={wsForm.experienceLevel}
                        onChange={(e) =>
                          setWsForm((f) => ({ ...f, experienceLevel: e.target.value }))
                        }
                        className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2.5 text-sm focus:border-trust-600 focus:outline-none"
                      >
                        <option value="beginner">Beginner (&lt;1 yr)</option>
                        <option value="intermediate">1–3 Years</option>
                        <option value="experienced">3+ Years</option>
                      </select>
                    </div>
                  </div>

                  <label className="flex items-start gap-2.5 rounded-xl border border-slate-200 bg-slate-50 p-3 text-xs text-slate-600 cursor-pointer">
                    <input
                      type="checkbox"
                      checked={wsForm.consentAccepted}
                      onChange={(e) =>
                        setWsForm((f) => ({ ...f, consentAccepted: e.target.checked }))
                      }
                      className="mt-0.5 rounded border-slate-300 text-trust-600 focus:ring-trust-600"
                    />
                    <span>
                      I consent to TIDI Wealth contacting me via WhatsApp/Phone regarding workshop
                      venue logistics and educational materials.
                    </span>
                  </label>

                  {wsError && (
                    <p className="rounded-xl border border-red-200 bg-red-50 px-3 py-2 text-xs font-semibold text-red-700">
                      {wsError}
                    </p>
                  )}

                  <button
                    type="submit"
                    disabled={wsSubmitting}
                    className="flex w-full items-center justify-center gap-2 rounded-xl bg-trust-600 px-5 py-3 text-sm font-bold text-white shadow-sm transition hover:bg-trust-700 disabled:opacity-60"
                  >
                    <ShieldCheck className="h-4 w-4" />
                    <span>{wsSubmitting ? 'Reserving Seat...' : t.cta.registerNow}</span>
                  </button>

                  <p className="text-center text-[11px] text-slate-400">
                    Replaces Google Forms · Campaign attribution:{' '}
                    <span className="font-mono">
                      {attr.consent_granted ? '_rch_ads linked' : 'not tracked'}
                    </span>
                  </p>
                </form>
              )}
            </div>
          </div>
        </div>
      </section>
    </div>
  );
}
