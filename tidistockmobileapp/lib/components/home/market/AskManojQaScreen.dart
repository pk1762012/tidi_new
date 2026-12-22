import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/components/home/profile/SubscriptionPlanScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/BriefingAudioController.dart';
import 'package:tidistockmobileapp/service/SubscriptionService.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

/// Bilingual "Ask Manoj" Q&A queue:
/// - Free users read the top 3 answered questions + can listen to Manoj's audio
///   reply via [BriefingAudioController].
/// - Pro users see the entire queue, submit new questions, and upvote questions.
class AskManojQaScreen extends StatefulWidget {
  const AskManojQaScreen({super.key});

  @override
  State<AskManojQaScreen> createState() => _AskManojQaScreenState();
}

class _AskManojQaScreenState extends State<AskManojQaScreen> {
  List<CommunityQaItem> _allItems = [];
  int _freeVisibleLimit = AskManojQaGate.defaultFreeAnsweredLimit;
  bool _loading = true;
  bool _isPro = false;

  static const List<String> _categories = [
    'Portfolio',
    'Fundamentals',
    'SIP & Planning',
    'Market Outlook',
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      AppConfigService.instance.fetchCommunityQa(),
      SubscriptionService.hasPaidAccess(),
    ]);
    if (!mounted) return;
    final qaResp = results[0] as CommunityQaResponse;
    final isPro = results[1] as bool;
    setState(() {
      _allItems = qaResp.items;
      _freeVisibleLimit = qaResp.freeVisibleLimit;
      _isPro = isPro;
      _loading = false;
    });
  }

  Future<void> _handleUpvote(CommunityQaItem item, bool isKn) async {
    if (!AskManojQaGate.canUpvoteQuestion(isPro: _isPro)) {
      showSubscriptionBottomCurtain(context);
      return;
    }
    final updated = await AppConfigService.instance.upvoteCommunityQuestion(item.id);
    if (!mounted || updated == null) return;
    setState(() {
      _allItems = _allItems
          .map((q) => q.id == item.id ? updated : q)
          .toList();
    });
  }

  Future<void> _openAskQuestionSheet(String lang) async {
    final isKn = lang == 'kn';
    if (!AskManojQaGate.canSubmitQuestion(isPro: _isPro)) {
      showSubscriptionBottomCurtain(context);
      return;
    }

    final questionCtrl = TextEditingController();
    String selectedCategory = _categories.first;
    bool submitting = false;

    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isKn ? 'ಮನೋಜ್ ಅವರಿಗೆ ನಿಮ್ಮ ಪ್ರಶ್ನೆ ಕೇಳಿ' : 'Ask Manoj a Question',
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isKn
                        ? 'ಹೆಚ್ಚು ಅಪ್‌ವೋಟ್ ಪಡೆದ ಪ್ರಶ್ನೆಗಳಿಗೆ ಮನೋಜ್ ವಾಯ್ಸ್ ನೋಟ್ ಮೂಲಕ ಉತ್ತರಿಸುತ್ತಾರೆ.'
                        : 'Manoj answers the most upvoted questions. Answers are educational, not buy/sell advice.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _categories.map((cat) {
                      final selected = cat == selectedCategory;
                      return ChoiceChip(
                        label: Text(
                          cat,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : const Color(0xFF334155),
                          ),
                        ),
                        selected: selected,
                        selectedColor: const Color(0xFF0F172A),
                        backgroundColor: const Color(0xFFF1F5F9),
                        onSelected: (_) =>
                            setSheetState(() => selectedCategory = cat),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: questionCtrl,
                    maxLines: 3,
                    maxLength: 280,
                    decoration: InputDecoration(
                      hintText: isKn
                          ? 'ನಿಮ್ಮ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ಅಥವಾ ಫಂಡಮೆಂಟಲ್ ಪ್ರಶ್ನೆ ಬರೆಯಿರಿ...'
                          : 'Type your portfolio, SIP, or fundamental question...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: submitting
                          ? null
                          : () async {
                              final text = questionCtrl.text.trim();
                              if (text.isEmpty) return;
                              setSheetState(() => submitting = true);
                              final created = await AppConfigService.instance
                                  .submitCommunityQuestion(text, selectedCategory);
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              if (created != null && mounted) {
                                setState(() {
                                  _allItems = [created, ..._allItems];
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    behavior: SnackBarBehavior.floating,
                                    content: Text(
                                      isKn
                                          ? 'ನಿಮ್ಮ ಪ್ರಶ್ನೆ ಕ್ಯೂಗೆ ಸೇರಿಸಲಾಗಿದೆ!'
                                          : 'Your question has been added to the Ask Manoj queue!',
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.send_rounded, size: 17),
                      label: Text(
                        isKn ? 'ಪ್ರಶ್ನೆ ಸಲ್ಲಿಸಿ' : 'Submit Question',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    questionCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final visible = AskManojQaGate.visibleItems(
          _allItems,
          isPro: _isPro,
          freeLimit: _freeVisibleLimit,
        );
        final lockedCount = AskManojQaGate.lockedItemCount(
          _allItems,
          isPro: _isPro,
          freeLimit: _freeVisibleLimit,
        );

        return CustomScaffold(
          allowBackNavigation: true,
          displayActions: false,
          imageUrl: null,
          menu: isKn ? 'ಮನೋಜ್‌ಗೆ ಕೇಳಿ (Q&A)' : 'Ask Manoj Q&A',
          child: RefreshIndicator(
            onRefresh: _loadData,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                // Header card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              _isPro
                                  ? 'TIDI PRO • FULL Q&A ACCESS'
                                  : (isKn
                                      ? 'ಉಚಿತ: ಅಗ್ರ 3 ಉತ್ತರಗಳು'
                                      : 'FREE: TOP $_freeVisibleLimit ANSWERED'),
                              style: const TextStyle(
                                color: Color(0xFF93C5FD),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () =>
                                AppConfigService.instance.toggleLanguage(),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              isKn ? 'EN' : 'ಕನ್ನಡ',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isKn
                            ? 'ಮನೋಜ್ ಅವರಿಗೆ ನೇರವಾಗಿ ಕೇಳಿ'
                            : 'Ask Manoj — Community Q&A',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isKn
                            ? 'ಪ್ರಮುಖ ಹೂಡಿಕೆ ಪ್ರಶ್ನೆಗಳಿಗೆ ಕನ್ನಡ/ಇಂಗ್ಲಿಷ್ ಉತ್ತರ ಮತ್ತು ವಾಯ್ಸ್ ನೋಟ್ ಕೇಳಿ. Pro ಸದಸ್ಯರು ಹೊಸ ಪ್ರಶ್ನೆಗಳನ್ನು ಸಲ್ಲಿಸಬಹುದು ಮತ್ತು ಅಪ್‌ವೋಟ್ ಮಾಡಬಹುದು.'
                            : 'Read answered investor questions. TIDI Pro members can ask their own and upvote others; Manoj answers the most upvoted.',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => _openAskQuestionSheet(lang),
                          icon: Icon(
                            _isPro ? Icons.edit_note_rounded : Icons.lock_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _isPro
                                ? (isKn ? 'ಹೊಸ ಪ್ರಶ್ನೆ ಕೇಳಿ' : 'Ask a Question')
                                : (isKn
                                    ? 'ಪ್ರಶ್ನೆ ಕೇಳಲು TIDI Pro ಅನ್‌ಲಾಕ್ ಮಾಡಿ'
                                    : 'Unlock TIDI Pro to Ask & Upvote'),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  ...visible.map((item) => _buildQaCard(item, lang)),
                  if (visible.isEmpty && lockedCount == 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Text(
                        isKn
                            ? 'ಇನ್ನೂ ಪ್ರಶ್ನೆಗಳಿಲ್ಲ. ನಂತರ ಮತ್ತೆ ನೋಡಿ.'
                            : 'No questions yet. Check back soon.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                    ),
                  if (lockedCount > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 4, bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            color: Color(0xFFB45309),
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isKn
                                ? '+$lockedCount ಇನ್ನಷ್ಟು ಪ್ರಶ್ನೆಗಳು TIDI Pro ನಲ್ಲಿವೆ'
                                : '+$lockedCount more community questions in TIDI Pro',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF78350F),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isKn
                                ? 'ಪೂರ್ಣ Q&A ಆರ್ಕೈವ್, ಪ್ರಶ್ನೆ ಸಲ್ಲಿಕೆ ಮತ್ತು ಅಪ್‌ವೋಟ್ ಪಡೆಯಿರಿ.'
                                : 'Upgrade to read the full archive, submit your own question, and upvote the weekly queue.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => showSubscriptionBottomCurtain(context),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              isKn ? 'TIDI Pro ಅನ್‌ಲಾಕ್ ಮಾಡಿ' : 'Unlock TIDI Pro',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],

                const SebiComplianceFooter(padding: EdgeInsets.only(top: 8)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQaCard(CommunityQaItem item, String lang) {
    final isKn = lang == 'kn';
    final answer = item.answerFor(lang);
    final briefingClip = item.toAudioBriefing();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  item.category,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: item.isAnswered
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  item.isAnswered
                      ? (isKn ? 'ಉತ್ತರಿಸಲಾಗಿದೆ' : 'ANSWERED')
                      : (isKn ? 'ಕ್ಯೂನಲ್ಲಿದೆ' : 'IN QUEUE'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: item.isAnswered
                        ? const Color(0xFF166534)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () => _handleUpvote(item, isKn),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: item.hasUpvoted
                        ? const Color(0xFFDBEAFE)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: item.hasUpvoted
                          ? const Color(0xFF2563EB)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.thumb_up_alt_rounded,
                        size: 13,
                        color: item.hasUpvoted
                            ? const Color(0xFF1D4ED8)
                            : const Color(0xFF475569),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${item.upvotes}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: item.hasUpvoted
                              ? const Color(0xFF1D4ED8)
                              : const Color(0xFF334155),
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
            item.questionFor(lang),
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.authorName,
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
          if (answer.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 14,
                        color: Color(0xFF15803D),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        item.answeredBy,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    answer,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (item.isAnswered && item.hasAudioReply) ...[
            const SizedBox(height: 10),
            ValueListenableBuilder<BriefingPlaybackState>(
              valueListenable: BriefingAudioController.instance.stateNotifier,
              builder: (context, playback, _) {
                final isPlayingThis =
                    playback.currentBriefing?.id == briefingClip.id &&
                        playback.isPlaying;
                return OutlinedButton.icon(
                  onPressed: () => BriefingAudioController.instance
                      .playBriefing(briefingClip),
                  icon: Icon(
                    isPlayingThis
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_fill_rounded,
                    size: 18,
                    color: const Color(0xFF0F172A),
                  ),
                  label: Text(
                    isPlayingThis
                        ? (isKn ? 'ವಾಯ್ಸ್ ಉತ್ತರ ನಿಲ್ಲಿಸಿ' : 'Pause Audio Reply')
                        : (isKn
                            ? 'ಮನೋಜ್ ವಾಯ್ಸ್ ಉತ್ತರ ಕೇಳಿ'
                            : 'Listen to voice reply'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
