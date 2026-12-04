import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../../core/constants/platforms.dart';
import 'ott_brand_mark.dart';

/// Authentic OTT splash transition overlay (FlixBox launch zoom, Prime & Apple Lottie,
/// Netflix crimson reveal, and platform intro sounds with graceful fallback).
class OttSplashOverlay extends StatefulWidget {
  final OttPlatform platform;
  final bool isAppLaunch;
  final VoidCallback onComplete;

  const OttSplashOverlay({
    super.key,
    required this.platform,
    required this.isAppLaunch,
    required this.onComplete,
  });

  @override
  State<OttSplashOverlay> createState() => _OttSplashOverlayState();
}

class _OttSplashOverlayState extends State<OttSplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  final AudioPlayer _audio = AudioPlayer();
  Timer? _doneTimer;

  static const Map<String, String> _audioAssets = {
    'desiflix': 'audio/nexa_movix_intro.mp3',
    'netflix': 'audio/netflix_intro.mp3',
    'prime': 'audio/prime_intro.mp3',
    'hotstar': 'audio/hotstar_intro.mp3',
    'zee5': 'audio/zee5_intro.mp3',
    'apple': 'audio/apple_intro.mp3',
    'sonyliv': 'audio/sonyliv_intro.mp3',
    'discovery': 'audio/discovery_intro.mp3',
  };

  @override
  void initState() {
    super.initState();
    _playIntroAudio();
    final ms = widget.isAppLaunch ? 1650 : 1250;
    _doneTimer = Timer(Duration(milliseconds: ms), () {
      if (mounted) widget.onComplete();
    });
  }

  Future<void> _playIntroAudio() async {
    final asset = _audioAssets[widget.platform.id];
    if (asset == null) return;
    try {
      await _audio.setVolume(0.55);
      await _audio.play(AssetSource(asset));
    } catch (_) {}
  }

  @override
  void dispose() {
    _doneTimer?.cancel();
    _anim.dispose();
    unawaited(_audio.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform;
    return GestureDetector(
      onTap: widget.onComplete,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final opacity = _anim.value > 0.82
              ? (1.0 - (_anim.value - 0.82) / 0.18).clamp(0.0, 1.0)
              : 1.0;
          final scale = 0.86 + Curves.easeOutCubic.transform(_anim.value) * 0.16;

          return Opacity(
            opacity: opacity,
            child: Container(
              width: double.infinity,
              height: double.infinity,
              decoration: BoxDecoration(
                color: platform.background,
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 0.9,
                  colors: [
                    platform.color.withValues(alpha: 0.24),
                    platform.background,
                  ],
                ),
              ),
              child: Center(
                child: Transform.scale(
                  scale: scale,
                  child: _buildSplashVisual(platform),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSplashVisual(OttPlatform platform) {
    if (platform.id == 'prime') {
      return SizedBox(
        width: 240,
        height: 240,
        child: Lottie.asset(
          'assets/ott/lottie/prime_intro.json',
          repeat: false,
          errorBuilder: (_, __, ___) =>
              OttBrandMark(platformId: platform.id, wordmark: true, size: 42),
        ),
      );
    }
    if (platform.id == 'apple') {
      return SizedBox(
        width: 220,
        height: 220,
        child: Lottie.asset(
          'assets/ott/lottie/apple_intro.json',
          repeat: false,
          errorBuilder: (_, __, ___) =>
              OttBrandMark(platformId: platform.id, wordmark: true, size: 42),
        ),
      );
    }
    if (platform.id == 'desiflix') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.45),
                  blurRadius: 40,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Image.asset(
                'assets/icon/flixbox_icon.png',
                width: 112,
                height: 112,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'FlixBox',
            style: TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            platform.descriptor,
            style: const TextStyle(
              color: Color(0xFF9CA3AF),
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OttBrandMark(platformId: platform.id, wordmark: true, size: 44),
        const SizedBox(height: 14),
        Text(
          platform.descriptor,
          style: TextStyle(
            color: platform.mutedText,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
