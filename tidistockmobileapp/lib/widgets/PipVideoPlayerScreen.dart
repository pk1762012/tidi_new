import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';

/// Platform bridge for native Android Picture-in-Picture (`enterPictureInPictureMode`)
/// and iOS native AVPlayerViewController PiP playback.
class PipPlatformBridge {
  static const MethodChannel _channel =
      MethodChannel('com.tidi.tidistockmobileapp/pip');

  static Future<bool> isPipSupported() async {
    try {
      final supported = await _channel.invokeMethod<bool>('isPipSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enterPipMode({
    double aspectRatio = 16 / 9,
    String? videoUrl,
    int? positionMs,
  }) async {
    try {
      final entered = await _channel.invokeMethod<bool>('enterPipMode', {
        'aspectRatio': aspectRatio,
        if (videoUrl != null) 'videoUrl': videoUrl,
        if (positionMs != null) 'positionMs': positionMs,
      });
      return entered ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('[PipPlatformBridge] enterPipMode error: $e');
      return false;
    }
  }

  static void setPipModeChangedHandler(void Function(bool isInPip) onChanged) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPipModeChanged') {
        final inPip = call.arguments == true;
        onChanged(inPip);
      }
    });
  }

  static void clearHandler() {
    _channel.setMethodCallHandler(null);
  }
}

/// Reusable Picture-in-Picture (PiP) floating video player for Manoj's
/// Financial Planning Course & 2-Min Chart of the Day explainers so lessons can
/// float cleanly over broker apps (Zerodha, Upstox, Angel One, etc.).
class PipVideoPlayerScreen extends StatefulWidget {
  final String title;
  final String? titleKn;
  final String? subtitle;
  final String? subtitleKn;
  final String videoUrl;
  final String categoryLabel;

  const PipVideoPlayerScreen({
    super.key,
    required this.title,
    required this.videoUrl,
    this.titleKn,
    this.subtitle,
    this.subtitleKn,
    this.categoryLabel = 'TIDI ACADEMY • PiP READY',
  });

  @override
  State<PipVideoPlayerScreen> createState() => _PipVideoPlayerScreenState();
}

class _PipVideoPlayerScreenState extends State<PipVideoPlayerScreen>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _initializing = true;
  String? _error;
  bool _pipSupported = false;
  bool _isInPipMode = false;
  bool _muted = false;
  double _speed = 1.0;

  static const List<double> _speeds = [1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PipPlatformBridge.setPipModeChangedHandler((inPip) {
      if (mounted) setState(() => _isInPipMode = inPip);
    });
    _initPipAndVideo();
  }

  Future<void> _initPipAndVideo() async {
    final supported = await PipPlatformBridge.isPipSupported();
    if (mounted) setState(() => _pipSupported = supported);

    final uri = Uri.tryParse(widget.videoUrl.trim());
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Video stream URL is not configured yet.';
        });
      }
      return;
    }

    try {
      final ctrl = VideoPlayerController.networkUrl(uri);
      _controller = ctrl;
      await ctrl.initialize();
      await ctrl.setLooping(false);
      await ctrl.play();
      ctrl.addListener(_onVideoTick);
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('[PipVideoPlayerScreen] video init error: $e');
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Unable to load video stream right now. Please check your connection and retry.';
        });
      }
    }
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  Future<void> _triggerPip() async {
    final ctrl = _controller;
    final ratio = (ctrl != null && ctrl.value.isInitialized && ctrl.value.aspectRatio > 0)
        ? ctrl.value.aspectRatio
        : (16 / 9);
    final posMs = ctrl?.value.position.inMilliseconds ?? 0;

    final ok = await PipPlatformBridge.enterPipMode(
      aspectRatio: ratio,
      videoUrl: widget.videoUrl,
      positionMs: posMs,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Picture-in-Picture is not supported on this device.'),
        ),
      );
    }
  }

  Future<void> _cycleSpeed() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    final next = _speeds[(_speeds.indexOf(_speed) + 1) % _speeds.length];
    setState(() => _speed = next);
    await ctrl.setPlaybackSpeed(next);
  }

  Future<void> _toggleMute() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    final next = !_muted;
    setState(() => _muted = next);
    await ctrl.setVolume(next ? 0.0 : 1.0);
  }

  Future<void> _skip(Duration delta) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    var target = ctrl.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (target > ctrl.value.duration) target = ctrl.value.duration;
    await ctrl.seekTo(target);
  }

  String _fmt(Duration d) {
    final total = d.inSeconds.clamp(0, 359999);
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PipPlatformBridge.clearHandler();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;

    // When floating in PiP mode over another app, render only the edge-to-edge video!
    if (_isInPipMode) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: ctrl != null && ctrl.value.isInitialized
              ? AspectRatio(
                  aspectRatio: ctrl.value.aspectRatio,
                  child: VideoPlayer(ctrl),
                )
              : const CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final displayTitle = (isKn && widget.titleKn != null && widget.titleKn!.isNotEmpty)
            ? widget.titleKn!
            : widget.title;
        final displaySubtitle =
            (isKn && widget.subtitleKn != null && widget.subtitleKn!.isNotEmpty)
                ? widget.subtitleKn!
                : (widget.subtitle ?? '');

        return Scaffold(
          backgroundColor: const Color(0xFF0B1120),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0B1120),
            foregroundColor: Colors.white,
            elevation: 0,
            title: Text(
              displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            actions: [
              if (_pipSupported && AppConfigService.instance.config.features.enablePipVideo)
                TextButton.icon(
                  onPressed: _triggerPip,
                  icon: const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    color: Color(0xFF34D399),
                    size: 18,
                  ),
                  label: Text(
                    isKn ? 'PiP' : 'Float PiP',
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Video viewport
                Container(
                  color: Colors.black,
                  width: double.infinity,
                  child: AspectRatio(
                    aspectRatio: (ctrl != null && ctrl.value.isInitialized)
                        ? ctrl.value.aspectRatio
                        : 16 / 9,
                    child: _buildPlayerSurface(ctrl),
                  ),
                ),

                // Controls bar
                if (ctrl != null && ctrl.value.isInitialized)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    color: const Color(0xFF111827),
                    child: Column(
                      children: [
                        VideoProgressIndicator(
                          ctrl,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                            playedColor: Color(0xFF10B981),
                            bufferedColor: Colors.white24,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(
                              '${_fmt(ctrl.value.position)} / ${_fmt(ctrl.value.duration)}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: () => _skip(const Duration(seconds: -10)),
                              icon: const Icon(Icons.replay_10_rounded, color: Colors.white),
                            ),
                            IconButton(
                              onPressed: () {
                                if (ctrl.value.isPlaying) {
                                  ctrl.pause();
                                } else {
                                  ctrl.play();
                                }
                              },
                              icon: Icon(
                                ctrl.value.isPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_fill_rounded,
                                color: const Color(0xFF10B981),
                                size: 36,
                              ),
                            ),
                            IconButton(
                              onPressed: () => _skip(const Duration(seconds: 10)),
                              icon: const Icon(Icons.forward_10_rounded, color: Colors.white),
                            ),
                            IconButton(
                              onPressed: _toggleMute,
                              icon: Icon(
                                _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                color: Colors.white70,
                              ),
                            ),
                            TextButton(
                              onPressed: _cycleSpeed,
                              child: Text(
                                '${_speed}x',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                // Lesson metadata + PiP callout
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          widget.categoryLabel,
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        displayTitle,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (displaySubtitle.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          displaySubtitle,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.picture_in_picture_alt_rounded,
                              color: Color(0xFF34D399),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isKn
                                    ? 'ನಿಮ್ಮ ಬ್ರೋಕರ್ ಆ್ಯಪ್ ಬಳಸುವಾಗಲೂ ಈ ವೀಡಿಯೊವನ್ನು PiP ನಲ್ಲಿ ತೇಲಿಸಿ ವೀಕ್ಷಿಸಿ.'
                                    : 'Float this explainer in Picture-in-Picture while checking charts or placing orders in your broker app.',
                                style: const TextStyle(
                                  color: Color(0xFFE2E8F0),
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            if (_pipSupported)
                              ElevatedButton(
                                onPressed: _triggerPip,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                child: Text(isKn ? 'PiP ತೆರೆಯಿರಿ' : 'Float'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SebiComplianceFooter(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlayerSurface(VideoPlayerController? ctrl) {
    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF10B981)),
      );
    }
    if (_error != null || ctrl == null || !ctrl.value.isInitialized) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.ondemand_video_rounded, color: Colors.white54, size: 42),
              const SizedBox(height: 10),
              Text(
                _error ?? 'Video unavailable',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _initializing = true;
                    _error = null;
                  });
                  _controller?.dispose();
                  _controller = null;
                  _initPipAndVideo();
                },
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                label: const Text('Retry', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        VideoPlayer(ctrl),
        if (ctrl.value.isBuffering)
          const CircularProgressIndicator(color: Colors.white),
      ],
    );
  }
}
