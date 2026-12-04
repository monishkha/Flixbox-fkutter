import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/constants/platforms.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/playback_repository.dart';
import '../providers/app_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 NetMirror / FlixBox Fast-Play Video Player Screen powered by media_kit (libmpv).
/// Zero setState — all player, scrubber, drawer, and track state lives in PlayerProvider.
class VideoPlayerScreen extends StatelessWidget {
  final CatalogItem item;
  final OttPlatform platform;
  final int? initialSeason;
  final int? initialEpisode;
  final int initialResumeMs;
  final List<SeriesEpisode> initialEpisodes;

  const VideoPlayerScreen({
    super.key,
    required this.item,
    required this.platform,
    this.initialSeason,
    this.initialEpisode,
    this.initialResumeMs = 0,
    this.initialEpisodes = const [],
  });

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppProvider>();
    return ChangeNotifierProvider(
      create: (ctx) => PlayerProvider(
        playbackRepo: ctx.read<IPlaybackRepository>(),
        catalogRepo: ctx.read<ICatalogRepository>(),
        item: item,
        platformId: platform.id,
        initialSeason: initialSeason,
        initialEpisode: initialEpisode,
        initialResumeMs: initialResumeMs,
        initialEpisodes: initialEpisodes,
        onSaveProgress: (posMs, durMs, season, episode) {
          unawaited(app.saveProgress(
            item: item,
            platformId: platform.id,
            positionMs: posMs,
            durationMs: durMs,
            season: season,
            episode: episode,
          ));
        },
      ),
      child: _VideoPlayerViewport(platform: platform),
    );
  }
}

class _VideoPlayerViewport extends StatefulWidget {
  final OttPlatform platform;

  const _VideoPlayerViewport({required this.platform});

  @override
  State<_VideoPlayerViewport> createState() => _VideoPlayerViewportState();
}

class _VideoPlayerViewportState extends State<_VideoPlayerViewport> {
  final FocusNode _keyboardFocus = FocusNode();
  bool _landscapeLocked = false;

  @override
  void initState() {
    super.initState();
    _enterImmersiveMode();
  }

  Future<void> _enterImmersiveMode() async {
    try {
      await WakelockPlus.enable();
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        _landscapeLocked = true;
      }
    } catch (_) {}
  }

  Future<void> _toggleOrientation() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      if (_landscapeLocked) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        _landscapeLocked = false;
      } else {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        _landscapeLocked = true;
      }
    } catch (_) {}
  }

  Future<void> _restoreSystemUi() async {
    try {
      await WakelockPlus.disable();
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _keyboardFocus.dispose();
    unawaited(_restoreSystemUi());
    super.dispose();
  }

  void _handleKey(KeyEvent event, PlayerProvider vm) {
    if (event is! KeyDownEvent) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack) {
      if (vm.activeDrawer != PlayerDrawer.none) {
        vm.closeDrawer();
      } else {
        Navigator.of(context).pop();
      }
    } else if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        (key == LogicalKeyboardKey.select && !vm.controlsVisible)) {
      unawaited(vm.togglePlayPause());
    } else if (key == LogicalKeyboardKey.arrowRight) {
      unawaited(vm.seekRelative(10));
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      unawaited(vm.seekRelative(-10));
    } else if (key == LogicalKeyboardKey.keyM) {
      unawaited(vm.toggleMute());
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      vm.showControls();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlayerProvider>();
    final screenW = MediaQuery.sizeOf(context).width;
    final compact = screenW < 640;

    return Scaffold(
      backgroundColor: Colors.black,
      body: KeyboardListener(
        focusNode: _keyboardFocus,
        autofocus: true,
        onKeyEvent: (e) => _handleKey(e, vm),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Hardware-Accelerated media_kit Video Surface
            Center(
              child: Video(
                controller: vm.videoController,
                controls: NoVideoControls,
                fit: vm.videoBoxFit,
                fill: Colors.black,
                subtitleViewConfiguration: SubtitleViewConfiguration(
                  style: TextStyle(
                    fontSize: vm.subtitleFontSize,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    backgroundColor: const Color(0x99000000),
                    shadows: const [
                      Shadow(
                        color: Colors.black,
                        blurRadius: 6,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.only(bottom: 72, left: 24, right: 24),
                ),
              ),
            ),

            // 2. Tap & Double-Tap Seek Gesture Layer
            Positioned.fill(
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: vm.toggleControls,
                      onDoubleTap: () => vm.seekRelative(-10),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: vm.toggleControls,
                      onDoubleTap: vm.togglePlayPause,
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: vm.toggleControls,
                      onDoubleTap: () => vm.seekRelative(10),
                    ),
                  ),
                ],
              ),
            ),

            // 3. Controls Overlay (NetMirror / FlixBox 1:1 Chrome)
            IgnorePointer(
              ignoring: !vm.controlsVisible && vm.error == null,
              child: AnimatedOpacity(
                opacity: (vm.controlsVisible || vm.error != null) ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.25, 0.72, 1.0],
                      colors: [
                        Color(0xCC000000),
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xE6000000),
                      ],
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      children: [
                        // Top Bar: Back pill + Quality/Language pill + Close X
                        _PlayerTopBar(
                          vm: vm,
                          onClose: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        // Bottom Bar: Next EP + Crimson Scrubber + Controls
                        _PlayerBottomBar(
                          vm: vm,
                          compact: compact,
                          onToggleOrientation: _toggleOrientation,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 4. Center Controls (-10s | Play/Pause / Spinner | +10s)
            if (vm.error == null &&
                (vm.controlsVisible || vm.resolving || vm.buffering))
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (vm.controlsVisible && !vm.isLive)
                      _SeekCircleButton(
                        isForward: false,
                        onTap: () => vm.seekRelative(-10),
                      ),
                    SizedBox(width: compact ? 36 : 56),
                    if (vm.resolving || vm.buffering)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 48,
                            height: 48,
                            child: CircularProgressIndicator(
                              strokeWidth: 3.5,
                              color: AppTheme.crimson,
                            ),
                          ),
                          if (vm.resolving) ...[
                            const SizedBox(height: 12),
                            const Text(
                              'Connecting fast stream...',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      )
                    else if (vm.controlsVisible)
                      TvFocusable(
                        borderRadius: 40,
                        focusBorderColor: AppTheme.crimson,
                        onTap: vm.togglePlayPause,
                        builder: (_, focused, hovered) => Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: hovered || focused
                                ? const Color(0x99000000)
                                : const Color(0x66000000),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.45),
                              width: 1.8,
                            ),
                          ),
                          child: Icon(
                            vm.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ),
                    SizedBox(width: compact ? 36 : 56),
                    if (vm.controlsVisible && !vm.isLive)
                      _SeekCircleButton(
                        isForward: true,
                        onTap: () => vm.seekRelative(10),
                      ),
                  ],
                ),
              ),

            // 5. Error / Retry Overlay
            if (vm.error != null)
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  margin: const EdgeInsets.all(24),
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: const Color(0xF011131C),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0x28FFFFFF)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          color: AppTheme.crimson, size: 42),
                      const SizedBox(height: 12),
                      Text(
                        vm.error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.crimson,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => vm.resolveAndPlay(forceRetry: true),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text(
                              'Retry Stream',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (vm.candidates.length > 1)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white38),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () => vm.openDrawer(PlayerDrawer.quality),
                              icon: const Icon(Icons.tune_rounded, size: 18),
                              label: const Text('Switch Source'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            // 6. Floating Toast Pill
            if (vm.toastMessage != null)
              Positioned(
                top: 74,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xD911131C),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0x2EFFFFFF)),
                    ),
                    child: Text(
                      vm.toastMessage!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),

            // 7. Glassmorphic Right Drawer (Quality/Speed/Fit, Audio, Subtitles, Episodes)
            if (vm.activeDrawer != PlayerDrawer.none)
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: vm.closeDrawer,
                        child: Container(color: const Color(0x66000000)),
                      ),
                    ),
                    _PlayerSideDrawer(vm: vm),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlayerTopBar extends StatelessWidget {
  final PlayerProvider vm;
  final VoidCallback onClose;

  const _PlayerTopBar({required this.vm, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final badgeText = vm.isLive
        ? 'LIVE HD'
        : (vm.activeCandidate?.label ?? 'Auto HD');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          TvFocusable(
            borderRadius: 24,
            focusBorderColor: Colors.white,
            onTap: onClose,
            builder: (_, focused, hovered) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: hovered || focused
                    ? const Color(0x66FFFFFF)
                    : const Color(0x73000000),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0x38FFFFFF)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_back_rounded, color: Colors.white, size: 17),
                  SizedBox(width: 6),
                  Text(
                    'Back',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: TvFocusable(
              borderRadius: 8,
              focusBorderColor: AppTheme.crimson,
              onTap: () => vm.openDrawer(PlayerDrawer.quality),
              builder: (_, __, ___) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0x73000000),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (vm.loadingMoreSources) ...[
                      const SizedBox(width: 6),
                      const SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppTheme.crimson,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          TvFocusable(
            borderRadius: 20,
            focusBorderColor: Colors.white,
            onTap: onClose,
            builder: (_, focused, hovered) => Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: hovered || focused
                    ? const Color(0x33FFFFFF)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close_rounded,
                  color: Colors.white, size: 24),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerBottomBar extends StatelessWidget {
  final PlayerProvider vm;
  final bool compact;
  final VoidCallback onToggleOrientation;

  const _PlayerBottomBar({
    required this.vm,
    required this.compact,
    required this.onToggleOrientation,
  });

  String _fmt(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final durSec = vm.duration.inMilliseconds > 0
        ? vm.duration.inMilliseconds / 1000.0
        : 0.0;
    final curSec = vm.isScrubbing
        ? vm.scrubPreviewSec
        : (vm.position.inMilliseconds / 1000.0).clamp(0.0, durSec > 0 ? durSec : 0.0);
    final bufRatio = durSec > 0
        ? (vm.buffered.inMilliseconds / 1000.0 / durSec).clamp(0.0, 1.0)
        : 0.0;
    final nextEp = vm.nextEpisodeMeta;
    final curEp = vm.currentEpisodeMeta;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Floating Next EP button above scrubber (matches NetMirror UI)
          if (nextEp != null)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TvFocusable(
                  borderRadius: 20,
                  focusBorderColor: Colors.white,
                  onTap: () => vm.playEpisode(nextEp),
                  builder: (_, focused, hovered) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: hovered || focused
                          ? Colors.white
                          : const Color(0xD9FFFFFF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.skip_next_rounded,
                            color: Colors.black, size: 18),
                        const SizedBox(width: 4),
                        Text(
                          'Next EP · S${nextEp.season}E${nextEp.episode}',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Full-width Crimson Scrubber with buffered indicator & single-commit drag
          if (!vm.isLive)
            SizedBox(
              height: 26,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Buffered bar behind slider
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 4,
                        width: double.infinity,
                        child: Stack(
                          children: [
                            Container(color: const Color(0x44FFFFFF)),
                            FractionallySizedBox(
                              widthFactor: bufRatio,
                              child: Container(color: const Color(0x88FFFFFF)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 4,
                      activeTrackColor: AppTheme.crimson,
                      inactiveTrackColor: Colors.transparent,
                      thumbColor: AppTheme.crimson,
                      overlayColor: AppTheme.crimson.withValues(alpha: 0.25),
                      thumbShape: const _CrimsonThumbShape(),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 14),
                      trackShape: const RectangularSliderTrackShape(),
                    ),
                    child: Slider(
                      min: 0,
                      max: durSec > 0 ? durSec : 1.0,
                      value: durSec > 0 ? curSec.clamp(0.0, durSec) : 0.0,
                      onChangeStart: durSec > 0 ? vm.beginScrub : null,
                      onChanged: durSec > 0 ? vm.updateScrub : null,
                      onChangeEnd: durSec > 0 ? vm.commitScrub : null,
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 4),

          // Bottom Action Row matching NetMirror Screenshot 1:1
          Row(
            children: [
              // Play / Pause
              _PlayerIconButton(
                icon: vm.playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                tooltip: vm.playing ? 'Pause' : 'Play',
                size: 26,
                onTap: vm.togglePlayPause,
              ),
              const SizedBox(width: 4),

              // Mute / Volume
              _PlayerIconButton(
                icon: vm.muted || vm.volume == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                tooltip: vm.muted ? 'Unmute' : 'Mute',
                size: 22,
                onTap: vm.toggleMute,
              ),
              if (!compact)
                SizedBox(
                  width: 82,
                  child: SliderTheme(
                    data: const SliderThemeData(
                      trackHeight: 3,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Color(0x44FFFFFF),
                      thumbColor: Colors.white,
                      thumbShape:
                          RoundSliderThumbShape(enabledThumbRadius: 5.5),
                      overlayShape:
                          RoundSliderOverlayShape(overlayRadius: 11),
                    ),
                    child: Slider(
                      min: 0,
                      max: 100,
                      value: vm.muted ? 0 : vm.volume,
                      onChanged: vm.setVolume,
                    ),
                  ),
                ),

              const SizedBox(width: 8),

              // Timestamp / Live badge
              if (vm.isLive)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppTheme.crimson,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'LIVE STREAM',
                      style: AppTheme.monoStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                )
              else
                Text(
                  '${_fmt(Duration(milliseconds: (curSec * 1000).round()))}  /  ${_fmt(vm.duration)}',
                  style: AppTheme.monoStyle(
                    fontSize: compact ? 11.5 : 13,
                    color: Colors.white,
                  ),
                ),

              // Title & S•E badge + green episode name on wider layouts
              if (!compact) ...[
                const SizedBox(width: 16),
                Expanded(
                  child: Row(
                    children: [
                      if (vm.item.isSeries &&
                          vm.season != null &&
                          vm.episode != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'S${vm.season}·E${vm.episode}',
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          vm.item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (curEp != null) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            curEp.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF22C55E),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else
                const Spacer(),

              // Exact 6 right-hand icons matching NetMirror / FlixBox bar
              _PlayerIconButton(
                icon: Icons.chat_bubble_outline_rounded,
                tooltip: 'Audio Tracks',
                active: vm.activeDrawer == PlayerDrawer.audio,
                onTap: () => vm.openDrawer(PlayerDrawer.audio),
              ),
              if (vm.item.isSeries)
                _PlayerIconButton(
                  icon: Icons.video_library_outlined,
                  tooltip: 'Episodes',
                  active: vm.activeDrawer == PlayerDrawer.episodes,
                  onTap: () => vm.openDrawer(PlayerDrawer.episodes),
                ),
              _PlayerIconButton(
                icon: Icons.subtitles_outlined,
                tooltip: 'Subtitles (CC)',
                active: vm.activeDrawer == PlayerDrawer.subtitles,
                onTap: () => vm.openDrawer(PlayerDrawer.subtitles),
              ),
              _PlayerIconButton(
                icon: Icons.settings_outlined,
                tooltip: 'Quality & Speed',
                active: vm.activeDrawer == PlayerDrawer.quality,
                onTap: () => vm.openDrawer(PlayerDrawer.quality),
              ),
              _PlayerIconButton(
                icon: Icons.picture_in_picture_alt_rounded,
                tooltip: 'Screen Fit',
                onTap: vm.cycleFitMode,
              ),
              _PlayerIconButton(
                icon: Icons.fullscreen_rounded,
                tooltip: 'Fullscreen / Orientation',
                onTap: onToggleOrientation,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeekCircleButton extends StatelessWidget {
  final bool isForward;
  final VoidCallback onTap;

  const _SeekCircleButton({required this.isForward, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: 30,
      focusBorderColor: Colors.white,
      onTap: onTap,
      builder: (_, focused, hovered) => Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: hovered || focused
              ? const Color(0x66000000)
              : const Color(0x33000000),
          shape: BoxShape.circle,
        ),
        child: Icon(
          isForward ? Icons.forward_10_rounded : Icons.replay_10_rounded,
          color: Colors.white,
          size: 34,
        ),
      ),
    );
  }
}

class _PlayerIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final double size;

  const _PlayerIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.size = 21,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TvFocusable(
        borderRadius: 8,
        focusBorderColor: AppTheme.crimson,
        onTap: onTap,
        builder: (_, focused, hovered) => Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.crimson.withValues(alpha: 0.28)
                : (hovered || focused
                    ? const Color(0x28FFFFFF)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: active ? AppTheme.crimson : Colors.white,
            size: size,
          ),
        ),
      ),
    );
  }
}

class _PlayerSideDrawer extends StatelessWidget {
  final PlayerProvider vm;

  const _PlayerSideDrawer({required this.vm});

  Future<void> _pickLocalSubtitle() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt', 'ass', 'ssa'],
      );
      if (result != null && result.files.single.path != null) {
        await vm.loadLocalSubtitleFile(
          result.files.single.path!,
          result.files.single.name,
        );
      }
    } catch (_) {
      vm.showToast('Could not open subtitle file');
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (vm.activeDrawer) {
      PlayerDrawer.quality => 'Quality, Speed & Fit',
      PlayerDrawer.audio => 'Audio Tracks',
      PlayerDrawer.subtitles => 'Subtitles (CC)',
      PlayerDrawer.episodes => 'Episodes',
      PlayerDrawer.none => '',
    };

    return Container(
      width: 320,
      height: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xF211131C),
        border: Border(left: BorderSide(color: Color(0x22FFFFFF))),
      ),
      child: SafeArea(
        left: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: Colors.white70, size: 20),
                    onPressed: vm.closeDrawer,
                  ),
                ],
              ),
            ),
            const Divider(color: Color(0x1EFFFFFF), height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: _buildDrawerItems(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildDrawerItems() {
    switch (vm.activeDrawer) {
      case PlayerDrawer.quality:
        return [
          const _DrawerSectionLabel('VIDEO QUALITY & SOURCES'),
          ...vm.candidates.asMap().entries.map((entry) {
            final idx = entry.key;
            final cand = entry.value;
            final active = idx == vm.activeCandidateIdx;
            return _DrawerTile(
              title: cand.label,
              subtitle: cand.isHls ? 'HLS Adaptive Stream' : 'Direct Fast Stream',
              active: active,
              onTap: () => vm.switchQuality(idx),
            );
          }),
          if (vm.loadingMoreSources)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.crimson,
                    ),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Finding more qualities in background...',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          const _DrawerSectionLabel('PLAYBACK SPEED'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [0.75, 1.0, 1.25, 1.5, 2.0].map((rate) {
              return _SpeedPill(
                rate: rate,
                active: vm.playbackRate == rate,
                onTap: () => vm.setPlaybackRate(rate),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const _DrawerSectionLabel('SCREEN FIT'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FitPill(
                label: 'Original',
                active: vm.fitMode == PlayerFitMode.contain,
                onTap: () => vm.setFitMode(PlayerFitMode.contain),
              ),
              _FitPill(
                label: 'Zoom',
                active: vm.fitMode == PlayerFitMode.cover,
                onTap: () => vm.setFitMode(PlayerFitMode.cover),
              ),
              _FitPill(
                label: 'Stretch',
                active: vm.fitMode == PlayerFitMode.fill,
                onTap: () => vm.setFitMode(PlayerFitMode.fill),
              ),
            ],
          ),
        ];

      case PlayerDrawer.audio:
        return [
          if (vm.audioTracks.isNotEmpty) ...[
            const _DrawerSectionLabel('EMBEDDED AUDIO TRACKS'),
            ...vm.audioTracks.map((track) {
              final active = vm.activeAudioTrack.id == track.id;
              final name = [
                if (track.title != null && track.title!.isNotEmpty) track.title,
                if (track.language != null && track.language!.isNotEmpty)
                  track.language!.toUpperCase(),
              ].join(' · ');
              return _DrawerTile(
                title: name.isNotEmpty ? name : 'Track ${track.id}',
                subtitle: track.codec ?? 'Native Audio',
                active: active,
                onTap: () => vm.selectAudioTrack(track),
              );
            }),
            const SizedBox(height: 14),
          ],
          const _DrawerSectionLabel('ALTERNATE LANGUAGE SOURCES'),
          ...vm.candidates.asMap().entries.map((entry) {
            final idx = entry.key;
            final cand = entry.value;
            return _DrawerTile(
              title: cand.languages.isNotEmpty
                  ? cand.languages.join(', ')
                  : cand.label,
              subtitle: cand.quality,
              active: idx == vm.activeCandidateIdx,
              onTap: () => vm.switchQuality(idx),
            );
          }),
        ];

      case PlayerDrawer.subtitles:
        final serverSubs = vm.activeCandidate?.subtitles ?? const [];
        return [
          _DrawerTile(
            title: 'Off',
            active: vm.activeSubtitleTrack.id == 'no',
            onTap: () => vm.selectSubtitleTrack(SubtitleTrack.no()),
          ),
          if (vm.subtitleTracks.isNotEmpty) ...[
            const SizedBox(height: 10),
            const _DrawerSectionLabel('EMBEDDED SUBTITLES'),
            ...vm.subtitleTracks.map((track) {
              final active = vm.activeSubtitleTrack.id == track.id;
              return _DrawerTile(
                title: track.title ?? track.language ?? 'Subtitle ${track.id}',
                active: active,
                onTap: () => vm.selectSubtitleTrack(track),
              );
            }),
          ],
          if (serverSubs.isNotEmpty) ...[
            const SizedBox(height: 10),
            const _DrawerSectionLabel('ONLINE SUBTITLES'),
            ...serverSubs.map((s) => _DrawerTile(
                  title: s.lang,
                  active: false,
                  onTap: () => vm.selectExternalSubtitle(s),
                )),
          ],
          const SizedBox(height: 14),
          const _DrawerSectionLabel('SUBTITLE SIZE'),
          Wrap(
            spacing: 8,
            children: [
              _FitPill(
                label: 'Small',
                active: vm.subtitleSize == SubtitleSizePreset.small,
                onTap: () => vm.setSubtitleSize(SubtitleSizePreset.small),
              ),
              _FitPill(
                label: 'Medium',
                active: vm.subtitleSize == SubtitleSizePreset.medium,
                onTap: () => vm.setSubtitleSize(SubtitleSizePreset.medium),
              ),
              _FitPill(
                label: 'Large',
                active: vm.subtitleSize == SubtitleSizePreset.large,
                onTap: () => vm.setSubtitleSize(SubtitleSizePreset.large),
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0x38FFFFFF)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _pickLocalSubtitle,
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('Load Local .SRT / .VTT File'),
          ),
        ];

      case PlayerDrawer.episodes:
        return [
          if (vm.episodes.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Loading episodes...',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
            )
          else
            ...vm.episodes.map((ep) {
              final active = ep.season == vm.season && ep.episode == vm.episode;
              return _DrawerTile(
                title: 'S${ep.season} E${ep.episode} · ${ep.title}',
                subtitle: ep.durationMin != null ? '${ep.durationMin} min' : null,
                active: active,
                onTap: () => vm.playEpisode(ep),
              );
            }),
        ];

      case PlayerDrawer.none:
        return const [];
    }
  }
}

class _DrawerSectionLabel extends StatelessWidget {
  final String text;
  const _DrawerSectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF9CA3AF),
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool active;
  final VoidCallback onTap;

  const _DrawerTile({
    required this.title,
    this.subtitle,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TvFocusable(
        borderRadius: 10,
        focusBorderColor: AppTheme.crimson,
        onTap: onTap,
        builder: (_, focused, hovered) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.crimson.withValues(alpha: 0.22)
                : (hovered || focused
                    ? const Color(0x1EFFFFFF)
                    : const Color(0x0DFFFFFF)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? AppTheme.crimson : const Color(0x18FFFFFF),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: Color(0xFF9CA3AF),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              if (active)
                const Icon(Icons.check_circle_rounded,
                    color: AppTheme.crimson, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedPill extends StatelessWidget {
  final double rate;
  final bool active;
  final VoidCallback onTap;

  const _SpeedPill({
    required this.rate,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _FitPill(
      label: '${rate}x',
      active: active,
      onTap: onTap,
    );
  }
}

class _FitPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FitPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: 8,
      focusBorderColor: AppTheme.crimson,
      onTap: onTap,
      builder: (_, __, ___) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? AppTheme.crimson : const Color(0x18FFFFFF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _CrimsonThumbShape extends SliderComponentShape {
  const _CrimsonThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(16, 16);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(center, 7.5, Paint()..color = AppTheme.crimson);
    canvas.drawCircle(
      center,
      7.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }
}
