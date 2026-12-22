import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';

/// 1-tap bilingual EN/KN daily Market Pulse poll rendered right below the
/// Morning Briefing card on `MarketPage`. Shows live community vote percentages,
/// daily streak pill, and monthly Streak Freeze indicator.
class MarketPulsePollCard extends StatefulWidget {
  const MarketPulsePollCard({super.key});

  @override
  State<MarketPulsePollCard> createState() => _MarketPulsePollCardState();
}

class _MarketPulsePollCardState extends State<MarketPulsePollCard> {
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (AppConfigService.instance.todayPollNotifier.value == null) {
      AppConfigService.instance.fetchTodayPoll();
    }
  }

  Future<void> _vote(MarketPulsePoll poll, String optionId) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await AppConfigService.instance.voteTodayPoll(poll.id, optionId);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        return ValueListenableBuilder<MarketPulsePoll?>(
          valueListenable: AppConfigService.instance.todayPollNotifier,
          builder: (context, fetchedPoll, _) {
            final poll = fetchedPoll ?? MarketPulsePoll.fallback(DateTime.now());
            final streak = poll.streak;
            final showResults = poll.hasVoted;

            return Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: Daily Poll badge + Streak pill + Monthly Streak Freeze
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isKn ? '📊 ದೈನಂದಿನ ಮಾರುಕಟ್ಟೆ ಪೋಲ್' : '📊 DAILY MARKET PULSE',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ),
                      const Spacer(),
                      // Daily Streak Pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFED7AA)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.local_fire_department_rounded,
                              size: 13,
                              color: Color(0xFFEA580C),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              isKn
                                  ? '${streak.currentStreak} ದಿನ'
                                  : '${streak.currentStreak}d streak',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFC2410C),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Monthly Streak Freeze indicator
                      Tooltip(
                        message: isKn
                            ? 'ತಿಂಗಳ ಸ್ಟ್ರೀಕ್ ಫ್ರೀಜ್: 1 ದಿನ ತಪ್ಪಿದರೂ ಸ್ಟ್ರೀಕ್ ಉಳಿಯುತ್ತದೆ'
                            : 'Monthly Streak Freeze protects your streak if you miss a day',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: streak.monthlyFreezesRemaining > 0
                                ? const Color(0xFFE0F2FE)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.ac_unit_rounded,
                                size: 12,
                                color: streak.monthlyFreezesRemaining > 0
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFF64748B),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                streak.monthlyFreezesRemaining > 0
                                    ? '${streak.monthlyFreezesRemaining}'
                                    : '0',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: streak.monthlyFreezesRemaining > 0
                                      ? const Color(0xFF0369A1)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    poll.questionFor(lang),
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Poll Options
                  ...poll.options.map((opt) {
                    final isSelected = poll.userVotedOptionId == opt.id;
                    final pct = opt.percentage.clamp(0.0, 100.0);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: () => _vote(poll, opt.id),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFF0FDF4)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFFE2E8F0),
                              width: isSelected ? 1.4 : 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: Stack(
                              children: [
                                if (showResults)
                                  Positioned.fill(
                                    child: FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: pct / 100.0,
                                      child: Container(
                                        color: isSelected
                                            ? const Color(0xFFBBF7D0)
                                                .withValues(alpha: 0.6)
                                            : const Color(0xFFE2E8F0)
                                                .withValues(alpha: 0.65),
                                      ),
                                    ),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isSelected
                                            ? Icons.check_circle_rounded
                                            : Icons.radio_button_unchecked_rounded,
                                        size: 17,
                                        color: isSelected
                                            ? const Color(0xFF15803D)
                                            : const Color(0xFF64748B),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          opt.labelFor(lang),
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: isSelected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: const Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                      if (showResults)
                                        Text(
                                          '${pct.toStringAsFixed(0)}%',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: isSelected
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFF334155),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),

                  // Footer row: total votes + freeze status
                  if (showResults)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        isKn
                            ? 'ಬೇರೆ ಆಯ್ಕೆಯನ್ನು ಟ್ಯಾಪ್ ಮಾಡಿ ನಿಮ್ಮ ಉತ್ತರ ಬದಲಿಸಬಹುದು'
                            : 'Changed your mind? Tap another answer.',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ),
                  Row(
                    children: [
                      Text(
                        showResults
                            ? (isKn
                                ? '${poll.totalVotes} ಮತಗಳು • ಸಮುದಾಯದ ಅಭಿಪ್ರಾಯ'
                                : '${poll.totalVotes} votes • Live community sentiment')
                            : poll.totalVotes > 0
                                ? (isKn
                                    ? '${poll.totalVotes} ಜನ ಉತ್ತರಿಸಿದ್ದಾರೆ • ನಿಮ್ಮ ಉತ್ತರ ನೀಡಿ'
                                    : '${poll.totalVotes} answered • tap yours to see the split')
                                : (isKn
                                    ? 'ಲೈವ್ ಫಲಿತಾಂಶ ನೋಡಲು 1-ಟ್ಯಾಪ್ ಮತ ನೀಡಿ'
                                    : '1-tap vote to see live community split'),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        streak.monthlyFreezesRemaining > 0
                            ? (isKn ? '❄️ ಫ್ರೀಜ್ ಸಿದ್ಧ' : '❄️ Freeze active')
                            : (isKn ? '❄️ ಫ್ರೀಜ್ ಬಳಸಲಾಗಿದೆ' : '❄️ Freeze used'),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF0369A1),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  // Server note: says the tally includes TIDI AI's starting
                  // estimate, and that the poll is educational.
                  if ((isKn ? poll.insightKn : poll.insightEn)?.isNotEmpty ?? false)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        (isKn ? poll.insightKn : poll.insightEn)!,
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
