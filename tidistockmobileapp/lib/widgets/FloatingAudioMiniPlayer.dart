import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/components/home/profile/SubscriptionPlanScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/BriefingAudioController.dart';

/// Persistent floating mini-player mounted in [HomeScreen] above the bottom
/// navigation bar so Manoj's 8:30 AM Morning Voice Note and 60s "Why I Picked
/// This" clips continue playing across tabs and lock-screen.
class FloatingAudioMiniPlayer extends StatelessWidget {
  final VoidCallback? onUpgradeTap;

  const FloatingAudioMiniPlayer({
    super.key,
    this.onUpgradeTap,
  });

  static String formatDuration(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 359999);
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = BriefingAudioController.instance;
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        return ValueListenableBuilder<BriefingPlaybackState>(
          valueListenable: controller.stateNotifier,
          builder: (context, state, _) {
            final briefing = state.currentBriefing;
            if (!state.isVisible || briefing == null) {
              return const SizedBox.shrink();
            }

            final totalMs = state.duration.inMilliseconds > 0
                ? state.duration.inMilliseconds
                : (briefing.durationSec * 1000).clamp(1, 3600000);
            final progress = (state.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
            final clipBadge = briefing.clipType == 'why_i_picked'
                ? (lang == 'kn' ? '60s • ಏಕೆ ಆಯ್ಕೆ ಮಾಡಿದೆ' : '60s • Why I Picked This')
                : (lang == 'kn' ? '8:30 AM ವಾಯ್ಸ್ ನೋಟ್' : '8:30 AM Voice Note');

            return Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                      onTap: () => _openExpandedSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                        child: Row(
                          children: [
                            // Play / Pause / Buffering button
                            InkWell(
                              onTap: state.cutoffTriggered
                                  ? () => _handleUpgrade(context)
                                  : () => controller.togglePlayPause(),
                              borderRadius: BorderRadius.circular(24),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: state.cutoffTriggered
                                      ? const Color(0xFFF59E0B)
                                      : const Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                                child: state.isBuffering
                                    ? const Padding(
                                        padding: EdgeInsets.all(10),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        state.cutoffTriggered
                                            ? Icons.lock_open_rounded
                                            : (state.isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded),
                                        color: Colors.white,
                                        size: 24,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            // Title + metadata
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          clipBadge,
                                          style: const TextStyle(
                                            color: Color(0xFF34D399),
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      if (state.isPreviewLimited && state.previewCutoffSec != null)
                                        Text(
                                          lang == 'kn'
                                              ? 'ಉಚಿತ ಭಾಗ ${formatDuration(state.position)} / ${formatDuration(Duration(seconds: state.previewCutoffSec!))}'
                                              : 'Free part ${formatDuration(state.position)} / ${formatDuration(Duration(seconds: state.previewCutoffSec!))}',
                                          style: const TextStyle(
                                            color: Color(0xFFFBBF24),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        )
                                      else
                                        Text(
                                          '${formatDuration(state.position)} / ${formatDuration(state.duration)}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 10,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    state.errorMessage ?? briefing.titleFor(lang),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: state.errorMessage != null
                                          ? const Color(0xFFFCA5A5)
                                          : Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (state.cutoffTriggered)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: TextButton(
                                  onPressed: () => _handleUpgrade(context),
                                  style: TextButton.styleFrom(
                                    backgroundColor: const Color(0xFFF59E0B),
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: Text(
                                    lang == 'kn' ? 'ಅನ್‌ಲಾಕ್' : 'Unlock',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              )
                            else
                              // Speed pill
                              InkWell(
                                onTap: () => controller.cycleSpeed(),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${state.speed}x',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            IconButton(
                              onPressed: () => controller.stopAndHide(),
                              icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                              padding: const EdgeInsets.all(6),
                              constraints: const BoxConstraints(),
                              tooltip: 'Dismiss player',
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Thin progress bar at bottom edge
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: Colors.white.withValues(alpha: 0.15),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          state.cutoffTriggered
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _handleUpgrade(BuildContext context) {
    if (onUpgradeTap != null) {
      onUpgradeTap!();
    } else {
      showSubscriptionBottomCurtain(context);
    }
  }

  void _openExpandedSheet(BuildContext context) {
    final controller = BriefingAudioController.instance;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return ValueListenableBuilder<String>(
          valueListenable: AppConfigService.instance.languageNotifier,
          builder: (_, lang, __) {
            return ValueListenableBuilder<BriefingPlaybackState>(
              valueListenable: controller.stateNotifier,
              builder: (_, state, __) {
                final briefing = state.currentBriefing;
                if (briefing == null) return const SizedBox.shrink();

                final maxSec = state.duration.inSeconds > 0
                    ? state.duration.inSeconds.toDouble()
                    : briefing.durationSec.toDouble().clamp(1.0, 3600.0);
                final posSec = state.position.inSeconds.toDouble().clamp(0.0, maxSec);

                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 44,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          briefing.speaker,
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          briefing.titleFor(lang),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (briefing.summaryFor(lang).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            briefing.summaryFor(lang),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SliderTheme(
                          data: SliderTheme.of(sheetCtx).copyWith(
                            activeTrackColor: const Color(0xFF10B981),
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                            trackHeight: 4,
                          ),
                          child: Slider(
                            value: posSec,
                            min: 0,
                            max: maxSec,
                            onChanged: (v) => controller.seek(Duration(seconds: v.round())),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              formatDuration(state.position),
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            Text(
                              formatDuration(Duration(seconds: maxSec.round())),
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              onPressed: () => controller.skipBy(const Duration(seconds: -15)),
                              icon: const Icon(Icons.replay_10_rounded, color: Colors.white, size: 28),
                              tooltip: 'Back 15s',
                            ),
                            ElevatedButton(
                              onPressed: state.cutoffTriggered
                                  ? () {
                                      Navigator.pop(sheetCtx);
                                      _handleUpgrade(context);
                                    }
                                  : () => controller.togglePlayPause(),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: state.cutoffTriggered
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                shape: const CircleBorder(),
                                padding: const EdgeInsets.all(16),
                              ),
                              child: Icon(
                                state.cutoffTriggered
                                    ? Icons.lock_open_rounded
                                    : (state.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded),
                                size: 30,
                              ),
                            ),
                            IconButton(
                              onPressed: () => controller.skipBy(const Duration(seconds: 15)),
                              icon: const Icon(Icons.forward_10_rounded, color: Colors.white, size: 28),
                              tooltip: 'Forward 15s',
                            ),
                            TextButton(
                              onPressed: () => controller.cycleSpeed(),
                              child: Text(
                                '${state.speed}x',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (state.cutoffTriggered) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFF59E0B)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.workspace_premium, color: Color(0xFFFBBF24)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    AppConfigService.instance.config.briefingEntitlement
                                        .headlineFor(lang),
                                    style: const TextStyle(color: Colors.white, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
