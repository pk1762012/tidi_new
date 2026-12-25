import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'AppConfigService.dart';
import 'SubscriptionService.dart';

/// Immutable UI snapshot for [FloatingAudioMiniPlayer] and any Briefing cards.
class BriefingPlaybackState {
  final MorningBriefing? currentBriefing;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final double speed;
  final bool isVisible;
  final bool isPreviewLimited;
  final int? previewCutoffSec;
  final bool cutoffTriggered;
  final bool isFreeTrialWindow;
  final int trialDaysRemaining;
  final String? errorMessage;

  const BriefingPlaybackState({
    this.currentBriefing,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.isVisible = false,
    this.isPreviewLimited = false,
    this.previewCutoffSec,
    this.cutoffTriggered = false,
    this.isFreeTrialWindow = false,
    this.trialDaysRemaining = 0,
    this.errorMessage,
  });

  BriefingPlaybackState copyWith({
    MorningBriefing? currentBriefing,
    bool clearBriefing = false,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    double? speed,
    bool? isVisible,
    bool? isPreviewLimited,
    int? previewCutoffSec,
    bool clearCutoffSec = false,
    bool? cutoffTriggered,
    bool? isFreeTrialWindow,
    int? trialDaysRemaining,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BriefingPlaybackState(
      currentBriefing: clearBriefing ? null : (currentBriefing ?? this.currentBriefing),
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      isVisible: isVisible ?? this.isVisible,
      isPreviewLimited: isPreviewLimited ?? this.isPreviewLimited,
      previewCutoffSec: clearCutoffSec ? null : (previewCutoffSec ?? this.previewCutoffSec),
      cutoffTriggered: cutoffTriggered ?? this.cutoffTriggered,
      isFreeTrialWindow: isFreeTrialWindow ?? this.isFreeTrialWindow,
      trialDaysRemaining: trialDaysRemaining ?? this.trialDaysRemaining,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Pure helper to evaluate whether playback position has crossed the
/// server-configured preview cutoff (default 30s for non-subscribers after day 3).
bool shouldTriggerPreviewCutoff({
  required Duration position,
  required int? cutoffSec,
  required bool alreadyTriggered,
}) {
  if (alreadyTriggered || cutoffSec == null || cutoffSec <= 0) return false;
  return position >= Duration(seconds: cutoffSec);
}

/// Lock-screen / notification media handler bridging `just_audio` to
/// `audio_service` for background & lock-screen playback controls.
class _TidiBriefingAudioHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer player;
  final Future<void> Function(Duration position) onSeekRequested;
  final Future<void> Function() onPlayRequested;
  final Future<void> Function() onPauseRequested;
  final Future<void> Function() onStopRequested;

  _TidiBriefingAudioHandler({
    required this.player,
    required this.onSeekRequested,
    required this.onPlayRequested,
    required this.onPauseRequested,
    required this.onStopRequested,
  }) {
    player.playbackEventStream.listen(_broadcastPlaybackState);
  }

  void setBriefingMediaItem(MorningBriefing briefing, String lang) {
    mediaItem.add(
      MediaItem(
        id: briefing.id,
        album: briefing.clipType == 'why_i_picked'
            ? 'Why I Picked This'
            : 'TIDI Morning Briefing',
        title: briefing.titleFor(lang),
        artist: briefing.speaker,
        duration: Duration(seconds: briefing.durationSec),
        artUri: briefing.thumbnailUrl != null ? Uri.tryParse(briefing.thumbnailUrl!) : null,
      ),
    );
  }

  void _broadcastPlaybackState(PlaybackEvent event) {
    final playing = player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.rewind,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[player.processingState]!,
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
  }

  @override
  Future<void> play() => onPlayRequested();

  @override
  Future<void> pause() => onPauseRequested();

  @override
  Future<void> stop() => onStopRequested();

  @override
  Future<void> seek(Duration position) => onSeekRequested(position);
}

/// App-wide singleton controller managing Manoj's 8:30 AM Morning Voice Note
/// and 60s "Why I Picked This" clips across tabs and lock-screen.
class BriefingAudioController {
  BriefingAudioController._();
  static final BriefingAudioController instance = BriefingAudioController._();

  final ValueNotifier<BriefingPlaybackState> stateNotifier =
      ValueNotifier<BriefingPlaybackState>(const BriefingPlaybackState());

  AudioPlayer? _player;
  _TidiBriefingAudioHandler? _audioHandler;
  bool _audioServiceInitAttempted = false;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _playerStateSub;

  /// Registered by [HomeScreen] so reaching the 30s preview cutoff opens the
  /// subscription upgrade bottom curtain automatically.
  VoidCallback? onPreviewCutoffReached;

  BriefingPlaybackState get state => stateNotifier.value;

  static const List<double> supportedSpeeds = [1.0, 1.25, 1.5];

  Future<void> _ensurePlayerReady() async {
    if (_player != null) return;

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
    } catch (e) {
      debugPrint('[BriefingAudioController] AudioSession configure skipped: $e');
    }

    final player = AudioPlayer();
    _player = player;

    if (!_audioServiceInitAttempted) {
      _audioServiceInitAttempted = true;
      try {
        _audioHandler = await AudioService.init<_TidiBriefingAudioHandler>(
          builder: () => _TidiBriefingAudioHandler(
            player: player,
            onPlayRequested: resume,
            onPauseRequested: pause,
            onStopRequested: stopAndHide,
            onSeekRequested: seek,
          ),
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.tidi.tidistockmobileapp.audio',
            androidNotificationChannelName: 'TIDI Morning Briefing',
            androidNotificationOngoing: true,
            androidStopForegroundOnPause: true,
          ),
        );
      } catch (e) {
        // Fallback safely to foreground just_audio if AudioService cannot bind
        // (for example on simulators or unit tests).
        debugPrint('[BriefingAudioController] AudioService.init fallback to direct player: $e');
      }
    }

    _positionSub = player.positionStream.listen(_handlePositionUpdate);
    _durationSub = player.durationStream.listen((dur) {
      if (dur != null) {
        stateNotifier.value = state.copyWith(duration: dur);
      }
    });
    _playerStateSub = player.playerStateStream.listen((ps) {
      final buffering = ps.processingState == ProcessingState.loading ||
          ps.processingState == ProcessingState.buffering;
      if (ps.processingState == ProcessingState.completed) {
        player.seek(Duration.zero);
        player.pause();
        stateNotifier.value = state.copyWith(
          isPlaying: false,
          isBuffering: false,
          position: Duration.zero,
        );
        return;
      }
      stateNotifier.value = state.copyWith(
        isPlaying: ps.playing,
        isBuffering: buffering,
      );
    });
  }

  void _handlePositionUpdate(Duration pos) {
    final s = state;
    if (shouldTriggerPreviewCutoff(
      position: pos,
      cutoffSec: s.previewCutoffSec,
      alreadyTriggered: s.cutoffTriggered,
    )) {
      final cutoff = Duration(seconds: s.previewCutoffSec!);
      unawaited(_player?.pause());
      unawaited(_player?.seek(cutoff));
      stateNotifier.value = s.copyWith(
        position: cutoff,
        isPlaying: false,
        cutoffTriggered: true,
      );
      onPreviewCutoffReached?.call();
      return;
    }

    stateNotifier.value = s.copyWith(position: pos);
  }

  /// Resolves the user's current briefing entitlement (paid / 3-day free trial /
  /// 30s preview cutoff) and starts playback of [briefing].
  Future<void> playBriefing(MorningBriefing briefing) async {
    await AppConfigService.instance.init();
    final lang = AppConfigService.instance.language;
    final audioUrl = briefing.audioUrlFor(lang);

    final hasPaid = await SubscriptionService.hasPaidAccess();
    final decision = await AppConfigService.instance.claimBriefingAccess(
      hasPaidSubscription: hasPaid,
      briefingId: briefing.id,
      durationSec: briefing.durationSec,
    );

    // If same briefing is already loaded and playable, just toggle/resume.
    if (state.currentBriefing?.id == briefing.id &&
        _player != null &&
        audioUrl != null &&
        !state.cutoffTriggered) {
      stateNotifier.value = state.copyWith(
        isVisible: true,
        isPreviewLimited: !decision.fullAccess,
        previewCutoffSec: decision.cutoffSec,
        clearCutoffSec: decision.cutoffSec == null,
        isFreeTrialWindow: decision.isFreeTrialWindow,
        trialDaysRemaining: decision.trialDaysRemaining,
        clearError: true,
      );
      if (state.isPlaying) {
        await pause();
      } else {
        await resume();
      }
      return;
    }

    stateNotifier.value = BriefingPlaybackState(
      currentBriefing: briefing,
      isPlaying: false,
      isBuffering: audioUrl != null,
      position: Duration.zero,
      duration: Duration(seconds: briefing.durationSec),
      speed: state.speed,
      isVisible: true,
      isPreviewLimited: !decision.fullAccess,
      previewCutoffSec: decision.cutoffSec,
      cutoffTriggered: false,
      isFreeTrialWindow: decision.isFreeTrialWindow,
      trialDaysRemaining: decision.trialDaysRemaining,
      errorMessage: audioUrl == null
          ? (lang == 'kn'
              ? 'ಇಂದಿನ ಆಡಿಯೊ ಬ್ರೀಫಿಂಗ್ ಇನ್ನೂ ಅಪ್‌ಲೋಡ್ ಆಗಿಲ್ಲ.'
              : 'Today’s voice briefing will be live at 8:30 AM IST.')
          : null,
    );

    if (audioUrl == null || audioUrl.isEmpty) {
      return;
    }

    try {
      await _ensurePlayerReady();
      _audioHandler?.setBriefingMediaItem(briefing, lang);
      final dur = await _player!.setUrl(audioUrl);
      await _player!.setSpeed(state.speed);
      if (dur != null) {
        // The preview is a share of the real length, so set it from the file.
        final cutoff = state.isPreviewLimited && dur.inSeconds > 0
            ? AppConfigService.instance.previewCutoffFor(dur.inSeconds)
            : null;
        stateNotifier.value = state.copyWith(
          duration: dur,
          previewCutoffSec: cutoff,
          clearError: true,
        );
      }
      await _player!.play();
    } catch (e) {
      debugPrint('[BriefingAudioController] playback error: $e');
      stateNotifier.value = state.copyWith(
        isPlaying: false,
        isBuffering: false,
        errorMessage: lang == 'kn'
            ? 'ಆಡಿಯೊ ಪ್ಲೇ ಮಾಡಲು ಸಾಧ್ಯವಾಗಲಿಲ್ಲ. ದಯವಿಟ್ಟು ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ.'
            : 'Unable to stream audio right now. Please try again.',
      );
    }
  }

  /// Plays the latest fetched Morning Briefing (e.g., from Home widget deep link).
  Future<void> playLatestBriefing() async {
    final briefing = AppConfigService.instance.latestBriefingNotifier.value ??
        await AppConfigService.instance.fetchLatestBriefing();
    if (briefing != null) {
      await playBriefing(briefing);
    }
  }

  Future<void> togglePlayPause() async {
    if (state.cutoffTriggered) {
      onPreviewCutoffReached?.call();
      return;
    }
    if (state.isPlaying) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> resume() async {
    if (state.cutoffTriggered) {
      onPreviewCutoffReached?.call();
      return;
    }
    final player = _player;
    if (player == null) {
      final b = state.currentBriefing;
      if (b != null) await playBriefing(b);
      return;
    }
    await player.play();
  }

  Future<void> pause() async {
    await _player?.pause();
  }

  Future<void> seek(Duration position) async {
    final player = _player;
    if (player == null) return;
    var target = position;
    if (target < Duration.zero) target = Duration.zero;
    if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }
    if (state.previewCutoffSec != null) {
      final cap = Duration(seconds: state.previewCutoffSec!);
      if (target >= cap) {
        target = cap;
        await player.pause();
        await player.seek(cap);
        stateNotifier.value = state.copyWith(
          position: cap,
          isPlaying: false,
          cutoffTriggered: true,
        );
        onPreviewCutoffReached?.call();
        return;
      }
    }
    await player.seek(target);
    stateNotifier.value = state.copyWith(position: target, cutoffTriggered: false);
  }

  Future<void> skipBy(Duration delta) async {
    await seek(state.position + delta);
  }

  Future<void> cycleSpeed() async {
    final idx = supportedSpeeds.indexOf(state.speed);
    final next = supportedSpeeds[(idx + 1) % supportedSpeeds.length];
    stateNotifier.value = state.copyWith(speed: next);
    try {
      await _player?.setSpeed(next);
    } catch (_) {}
  }

  Future<void> stopAndHide() async {
    try {
      await _player?.stop();
    } catch (_) {}
    stateNotifier.value = const BriefingPlaybackState(isVisible: false);
  }

  /// Re-evaluates entitlement after user completes a subscription upgrade so
  /// they can continue listening past the 30s cutoff immediately.
  Future<void> refreshEntitlementAfterUpgrade() async {
    final hasPaid = await SubscriptionService.hasPaidAccess();
    if (hasPaid && state.isVisible) {
      stateNotifier.value = state.copyWith(
        isPreviewLimited: false,
        clearCutoffSec: true,
        cutoffTriggered: false,
      );
    }
  }

  Future<void> dispose() async {
    await _positionSub?.cancel();
    await _durationSub?.cancel();
    await _playerStateSub?.cancel();
    await _player?.dispose();
    _player = null;
  }
}
