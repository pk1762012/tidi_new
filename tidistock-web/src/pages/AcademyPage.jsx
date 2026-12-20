import React, { useEffect, useRef, useState } from 'react';
import {
  BookOpen,
  Building2,
  CheckCircle2,
  Clock,
  ExternalLink,
  GraduationCap,
  Info,
  Languages,
  MapPin,
  Phone,
  PictureInPicture2,
  PlayCircle,
  RefreshCw,
  ShieldCheck,
  Sparkles,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { useLanguage } from '../context/LanguageContext';
import { registerCourseLead, registerWorkshopLead } from '../lib/api';
import { getAttributionPayload } from '../lib/attribution';

function formatInr(val) {
  if (val === null || val === undefined || !Number.isFinite(Number(val))) return null;
  return `₹${Math.round(Number(val)).toLocaleString('en-IN')}`;
}

export default function AcademyPage() {
  const { academy, unavailable, isLoading, refreshData } = useApp();
  const { L, t } = useLanguage();
  const videoRef = useRef(null);

  const coursePreview = academy?.coursePreview;
  const courses = academy?.courses || [];
  const branches = academy?.branches || [];

  const [pipSupported, setPipSupported] = useState(false);
  const [isPipActive, setIsPipActive] = useState(false);
  const [pipNotice, setPipNotice] = useState('');

  const [selectedCourseId, setSelectedCourseId] = useState('');
  const [selectedBranchId, setSelectedBranchId] = useState('');

  useEffect(() => {
    if (!selectedCourseId && courses.length > 0) {
      setSelectedCourseId(courses[0].id);
    }
  }, [courses, selectedCourseId]);

  useEffect(() => {
    if (!selectedBranchId && branches.length > 0) {
      setSelectedBranchId(branches[0].id);
    }
  }, [branches, selectedBranchId]);

  const selectedCourse = courses.find((c) => c.id === selectedCourseId) || courses[0] || null;
  const selectedBranch = branches.find((b) => b.id === selectedBranchId) || branches[0] || null;

  // Workshop / branch visit native registration state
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

  const handleWorkshopSubmit = async (e) => {
    e.preventDefault();
    setWsError('');
    if (!wsForm.name.trim() || !wsForm.phone.trim()) {
      setWsError('Please enter your full name and WhatsApp / mobile number.');
      return;
    }
    if (!wsForm.consentAccepted) {
      setWsError('Please check the consent box to receive branch & workshop confirmation updates.');
      return;
    }

    setWsSubmitting(true);
    const res = await registerWorkshopLead({
      branchId: selectedBranch?.id,
      workshopId: selectedBranch?.id,
      city: selectedBranch?.name || 'Karnataka',
      ...wsForm,
    });
    setWsSubmitting(false);
    setWsResult(res);
  };

  const handleCourseLeadSubmit = async (e) => {
    e.preventDefault();
    if (!courseLead.name.trim() || !courseLead.phone.trim()) return;
    const res = await registerCourseLead({
      courseId: selectedCourse?.id || coursePreview?.id,
      branchId: selectedBranch?.id || 'online-karnataka',
      name: courseLead.name.trim(),
      phone: courseLead.phone.trim(),
    });
    setCourseSaved(res);
  };

  const attr = getAttributionPayload();

  return (
    <div className="mx-auto max-w-7xl space-y-12 px-4 py-8 sm:px-6 lg:px-8">
      {/* Page Header */}
      <div className="max-w-3xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-navy-900 px-3 py-1 text-xs font-bold text-gold-400">
          <GraduationCap className="h-3.5 w-3.5" />
          <span>
            Investor Education · Kannada &amp; English
            {branches.length > 0 ? ` · ${branches.length} Karnataka Branches` : ''}
          </span>
        </span>
        <h1 className="mt-3 text-3xl sm:text-4xl font-extrabold tracking-tight text-navy-900">
          {t.academy.title}
        </h1>
        <p className="mt-2 text-sm sm:text-base text-slate-600">{t.academy.subtitle}</p>
      </div>

      {/* Real Courses Catalog from /api/academy/catalog */}
      <section id="courses" className="scroll-mt-20 space-y-4">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
              TIDI Academy Courses
            </h2>
            <p className="mt-1 text-sm text-slate-600">
              Live course catalog from TIDI Academy with offline team-assisted enrolment.
            </p>
          </div>
          {unavailable?.academy && (
            <button
              type="button"
              onClick={refreshData}
              className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-3.5 py-2 text-xs font-bold text-white hover:bg-navy-800"
            >
              <RefreshCw className="h-3.5 w-3.5" />
              <span>Retry Catalog</span>
            </button>
          )}
        </div>

        {isLoading && courses.length === 0 ? (
          <div className="surface-card p-6 text-center text-xs font-semibold text-slate-500">
            Loading Academy courses…
          </div>
        ) : courses.length === 0 ? (
          <div className="surface-card p-6 text-center space-y-2">
            <p className="text-sm font-bold text-navy-900">
              {unavailable?.academy
                ? 'Course catalog temporarily unavailable'
                : 'No active courses published right now'}
            </p>
            <p className="text-xs text-slate-600">
              Use the callback form below or retry to fetch the live course catalog.
            </p>
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-3">
            {courses.map((course) => {
              const selected = course.id === selectedCourse?.id;
              const priceStr = formatInr(course.price);
              const actualStr = formatInr(course.actualPrice);
              const bookingStr = formatInr(course.bookingPrice);

              return (
                <button
                  key={course.id}
                  type="button"
                  onClick={() => {
                    setSelectedCourseId(course.id);
                    setCourseSaved(null);
                  }}
                  className={`rounded-2xl border p-5 text-left transition-all ${
                    selected
                      ? 'border-trust-600 bg-trust-50/40 ring-2 ring-trust-600/20 shadow-card'
                      : 'border-slate-200 bg-white hover:border-slate-300'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-1.5 rounded-full bg-gold-50 border border-gold-400/50 px-2.5 py-0.5 text-[11px] font-bold text-gold-700">
                      <GraduationCap className="h-3.5 w-3.5" />
                      <span>TIDI Course</span>
                    </span>
                    {selected && (
                      <span className="rounded-full bg-trust-600 px-2 py-0.5 text-[10px] font-bold text-white">
                        Selected
                      </span>
                    )}
                  </div>

                  <h3 className="mt-3 text-xl font-extrabold text-navy-900">{course.name}</h3>
                  {course.description && (
                    <p className="mt-1 text-xs leading-relaxed text-slate-600">
                      {course.description}
                    </p>
                  )}

                  <div className="mt-4 flex flex-wrap items-baseline gap-2">
                    {priceStr && (
                      <span className="font-mono text-2xl font-extrabold text-navy-900 tabular-nums">
                        {priceStr}
                      </span>
                    )}
                    {actualStr && course.actualPrice > (course.price ?? 0) && (
                      <span className="font-mono text-xs text-slate-400 line-through tabular-nums">
                        {actualStr}
                      </span>
                    )}
                  </div>

                  {bookingStr && (
                    <p className="mt-1 text-xs font-semibold text-trust-700">
                      Seat booking amount: <span className="font-mono">{bookingStr}</span>
                    </p>
                  )}
                </button>
              );
            })}
          </div>
        )}
      </section>

      {/* Featured Financial Planning Course Preview with In-App HTML5 Video + Native PiP */}
      {coursePreview && (
        <section id="course-video" className="scroll-mt-20 surface-card overflow-hidden">
          <div className="grid grid-cols-1 lg:grid-cols-12">
            {/* Video Player Column */}
            <div className="lg:col-span-7 bg-navy-950 p-5 sm:p-6 flex flex-col justify-between text-white space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="inline-flex items-center gap-1.5 rounded-full border border-gold-400/40 bg-gold-500/15 px-3 py-1 text-xs font-bold text-amber-200">
                  <Sparkles className="h-3.5 w-3.5 text-gold-400" />
                  <span>{L(coursePreview.proBonusBadge)}</span>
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

              <div className="relative overflow-hidden rounded-2xl border border-white/10 bg-black aspect-video">
                <video
                  ref={videoRef}
                  controls
                  playsInline
                  preload="metadata"
                  crossOrigin="anonymous"
                  className="h-full w-full object-cover"
                >
                  <source src={coursePreview.previewVideoUrl} type="video/mp4" />
                  Your browser does not support HTML5 video playback.
                </video>
              </div>

              {pipNotice && <p className="text-xs text-amber-300">{pipNotice}</p>}

              <div className="flex flex-wrap items-center justify-between gap-3 text-xs text-slate-300">
                <span className="inline-flex items-center gap-1.5">
                  <Clock className="h-3.5 w-3.5 text-trust-500" />
                  <span>{coursePreview.totalDuration}</span>
                </span>
                <span className="inline-flex items-center gap-1.5">
                  <Languages className="h-3.5 w-3.5 text-gold-400" />
                  <span>{coursePreview.languages}</span>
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
                  {L(coursePreview.title)}
                </h2>
                <p className="text-xs sm:text-sm leading-relaxed text-slate-600">
                  {L(coursePreview.subtitle)}
                </p>

                <div className="pt-2 space-y-2">
                  <p className="flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-navy-900">
                    <BookOpen className="h-3.5 w-3.5 text-trust-600" />
                    <span>Course Syllabus</span>
                  </p>
                  <div className="max-h-60 space-y-1.5 overflow-y-auto pr-1 thin-scroll">
                    {coursePreview.modules.map((mod) => (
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

              {/* Offline Course Enrolment Request (SEBI-compliant separation) */}
              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4 space-y-3">
                <p className="text-xs font-extrabold text-navy-900">
                  Request Enrolment Callback
                  {selectedCourse ? ` — ${selectedCourse.name}` : ''}
                </p>
                {courseSaved ? (
                  <div className="flex items-center gap-2 text-xs font-bold text-trust-700">
                    <CheckCircle2 className="h-4 w-4 shrink-0" />
                    <span>
                      Saved (Ref {courseSaved.ref}). Our Kannada/English academic desk will reach
                      out on WhatsApp shortly.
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
      )}

      {/* Real Karnataka Branches & Native Workshop Registration */}
      <section id="branches" className="scroll-mt-20 space-y-6">
        <div id="workshops" className="max-w-3xl">
          <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-navy-900">
            TIDI Karnataka Branches &amp; Investor Workshops
          </h2>
          <p className="mt-1.5 text-sm text-slate-600">
            Select any of our {branches.length || ''} Karnataka branches below to inspect address,
            phone numbers, directions, or reserve a seat for the next investor workshop.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Branches List (7 cols) */}
          <div className="lg:col-span-7 space-y-4">
            {isLoading && branches.length === 0 ? (
              <div className="surface-card p-8 text-center text-xs font-semibold text-slate-500">
                Loading Karnataka branches…
              </div>
            ) : branches.length === 0 ? (
              <div className="surface-card p-8 text-center space-y-3">
                <p className="text-sm font-bold text-navy-900">
                  {unavailable?.academy
                    ? 'Branch directory temporarily unavailable'
                    : 'No branches listed right now'}
                </p>
                <button
                  type="button"
                  onClick={refreshData}
                  className="inline-flex items-center gap-1.5 rounded-xl bg-navy-900 px-4 py-2 text-xs font-bold text-white hover:bg-navy-800"
                >
                  <RefreshCw className="h-3.5 w-3.5" />
                  <span>Retry</span>
                </button>
              </div>
            ) : (
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                {branches.map((branch) => {
                  const selected = branch.id === selectedBranch?.id;
                  return (
                    <div
                      key={branch.id}
                      className={`rounded-2xl border p-4 text-left transition-all flex flex-col justify-between space-y-3 ${
                        selected
                          ? 'border-trust-600 bg-trust-50/40 ring-2 ring-trust-600/20 shadow-card'
                          : 'border-slate-200 bg-white hover:border-slate-300'
                      }`}
                    >
                      <button
                        type="button"
                        onClick={() => {
                          setSelectedBranchId(branch.id);
                          setWsResult(null);
                        }}
                        className="w-full text-left space-y-1.5"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="inline-flex items-center gap-1.5 text-sm font-extrabold text-navy-900">
                            <MapPin className="h-4 w-4 shrink-0 text-trust-600" />
                            <span>{branch.name}</span>
                          </span>
                          {selected && (
                            <span className="rounded-full bg-trust-600 px-2 py-0.5 text-[10px] font-bold text-white">
                              Selected
                            </span>
                          )}
                        </div>
                        {branch.address && (
                          <p className="text-xs leading-relaxed text-slate-600">{branch.address}</p>
                        )}
                      </button>

                      <div className="flex flex-wrap items-center justify-between gap-2 border-t border-slate-100 pt-2.5 text-xs">
                        <div className="flex flex-wrap items-center gap-2">
                          {branch.phoneNumbers.map((phone) => (
                            <a
                              key={phone}
                              href={`tel:${phone.replace(/\s+/g, '')}`}
                              className="inline-flex items-center gap-1 rounded-lg bg-slate-100 px-2 py-1 font-mono text-[11px] font-semibold text-navy-900 hover:bg-trust-50 hover:text-trust-700"
                            >
                              <Phone className="h-3 w-3 text-trust-600" />
                              <span>{phone}</span>
                            </a>
                          ))}
                        </div>

                        {branch.mapLink && (
                          <a
                            href={branch.mapLink}
                            target="_blank"
                            rel="noopener noreferrer"
                            className="inline-flex items-center gap-1 font-bold text-trust-700 hover:underline"
                          >
                            <span>Map</span>
                            <ExternalLink className="h-3 w-3" />
                          </a>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            )}

            <div className="rounded-xl border border-slate-200 bg-slate-50 p-3.5 text-xs text-slate-600 flex items-start gap-2.5">
              <Info className="h-4 w-4 shrink-0 text-slate-500 mt-0.5" />
              <span>{t.academy.offlineNote}</span>
            </div>
          </div>

          {/* Native Workshop / Branch Inquiry Form (5 cols) */}
          <div className="lg:col-span-5">
            <div className="surface-card p-6 space-y-5">
              <div>
                <span className="inline-flex items-center gap-1 text-[11px] font-bold uppercase tracking-wider text-trust-700">
                  <Building2 className="h-3.5 w-3.5" />
                  <span>Native Workshop &amp; Branch Registration</span>
                </span>
                <h3 className="mt-1 text-xl font-extrabold text-navy-900">
                  Reserve Seat{selectedBranch ? `: ${selectedBranch.name}` : ''}
                </h3>
                {selectedBranch?.address && (
                  <p className="mt-0.5 text-xs text-slate-500">{selectedBranch.address}</p>
                )}
              </div>

              {wsResult ? (
                <div className="rounded-2xl border border-trust-500/30 bg-trust-50 p-5 space-y-3 text-center">
                  <CheckCircle2 className="mx-auto h-10 w-10 text-trust-600" />
                  <h4 className="text-lg font-extrabold text-navy-900">
                    Workshop Seat Reserved!
                  </h4>
                  <p className="text-xs text-slate-700">
                    Reference <strong className="font-mono">{wsResult.registrationRef}</strong> for{' '}
                    <strong>{selectedBranch?.name || 'TIDI Karnataka'}</strong>. Our branch
                    coordinator will confirm your hall pass on WhatsApp.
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
                      I consent to TIDI Wealth contacting me via WhatsApp/Phone regarding branch
                      workshop logistics and educational materials.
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
