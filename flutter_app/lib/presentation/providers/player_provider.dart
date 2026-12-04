import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/playback_repository.dart';

enum PlayerDrawer { none, quality, audio, subtitles, episodes }

enum PlayerFitMode { contain, cover, fill }

enum SubtitleSizePreset { small, medium, large }

/// Fast-Play Video Player Provider powered by media_kit (libmpv).
///
/// Design goals:
/// 1. Instant start: plays the very first fast-resolved candidate with zero blocking pre-probes.
/// 2. Zero buffering on seek: tunes mpv demuxer cache + single-commit scrubber drag.
/// 3. Silent background multi-source enrichment 2.5s after playback starts so alternate
///    qualities/languages populate smoothly without slowing initial start.
/// 4. Native embedded audio/subtitle track switching + external .vtt/.srt support.
class PlayerProvider extends ChangeNotifier {
  final IPlaybackRepository _playbackRepo;
  final ICatalogRepository _catalogRepo;
  final CatalogItem item;
  final String platformId;
  final void Function(int positionMs, int durationMs, int? season, int? episode)?
      onSaveProgress;

  late final Player player;
  late final VideoController videoController;

  int? _season;
  int? get season => _season;

  int? _episode;
  int? get episode => _episode;

  List<SeriesEpisode> _episodes;
  List<SeriesEpisode> get episodes => _episodes;

  List<PlaybackCandidate> _candidates = const [];
  List<PlaybackCandidate> get candidates => _candidates;

  int _activeCandidateIdx = 0;
  int get activeCandidateIdx => _activeCandidateIdx;
  PlaybackCandidate? get activeCandidate =>
      _candidates.isNotEmpty && _activeCandidateIdx < _candidates.length
          ? _candidates[_activeCandidateIdx]
          : null;

  bool _resolving = true;
  bool get resolving => _resolving;

  bool _buffering = true;
  bool get buffering => _buffering;

  bool _playing = false;
  bool get playing => _playing;

  bool _loadingMoreSources = false;
  bool get loadingMoreSources => _loadingMoreSources;

  String? _error;
  String? get error => _error;

  Duration _position = Duration.zero;
  Duration get position => _position;

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  Duration _buffered = Duration.zero;
  Duration get buffered => _buffered;

  bool _isScrubbing = false;
  bool get isScrubbing => _isScrubbing;

  double _scrubPreviewSec = 0;
  double get scrubPreviewSec => _scrubPreviewSec;

  bool _controlsVisible = true;
  bool get controlsVisible => _controlsVisible;

  PlayerDrawer _activeDrawer = PlayerDrawer.none;
  PlayerDrawer get activeDrawer => _activeDrawer;

  PlayerFitMode _fitMode = PlayerFitMode.contain;
  PlayerFitMode get fitMode => _fitMode;

  double _playbackRate = 1.0;
  double get playbackRate => _playbackRate;

  double _volume = 100.0;
  double get volume => _volume;

  bool _muted = false;
  bool get muted => _muted;

  SubtitleSizePreset _subtitleSize = SubtitleSizePreset.medium;
  SubtitleSizePreset get subtitleSize => _subtitleSize;

  List<AudioTrack> _audioTracks = const [];
  List<AudioTrack> get audioTracks => _audioTracks;

  AudioTrack _activeAudioTrack = AudioTrack.auto();
  AudioTrack get activeAudioTrack => _activeAudioTrack;

  List<SubtitleTrack> _subtitleTracks = const [];
  List<SubtitleTrack> get subtitleTracks => _subtitleTracks;

  SubtitleTrack _activeSubtitleTrack = SubtitleTrack.no();
  SubtitleTrack get activeSubtitleTrack => _activeSubtitleTrack;

  String? _toastMessage;
  String? get toastMessage => _toastMessage;

  bool get isLive => item.type == 'live' || item.raw['is_live'] == true;

  SeriesEpisode? get currentEpisodeMeta {
    if (!item.isSeries || _season == null || _episode == null) return null;
    for (final ep in _episodes) {
      if (ep.season == _season && ep.episode == _episode) return ep;
    }
    return null;
  }

  SeriesEpisode? get nextEpisodeMeta {
    if (!item.isSeries || _episodes.isEmpty || _season == null || _episode == null) {
      return null;
    }
    final idx = _episodes
        .indexWhere((e) => e.season == _season && e.episode == _episode);
    if (idx >= 0 && idx + 1 < _episodes.length) {
      return _episodes[idx + 1];
    }
    return null;
  }

  BoxFit get videoBoxFit {
    switch (_fitMode) {
      case PlayerFitMode.contain:
        return BoxFit.contain;
      case PlayerFitMode.cover:
        return BoxFit.cover;
      case PlayerFitMode.fill:
        return BoxFit.fill;
    }
  }

  double get subtitleFontSize {
    switch (_subtitleSize) {
      case SubtitleSizePreset.small:
        return 15;
      case SubtitleSizePreset.medium:
        return 20;
      case SubtitleSizePreset.large:
        return 26;
    }
  }

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _hideControlsTimer;
  Timer? _toastTimer;
  Timer? _bgSourcesTimer;
  Timer? _saveProgressTimer;
  int _sessionGen = 0;
  int _initialResumeMs;
  bool _appliedInitialSeek = false;
  bool _disposed = false;

  PlayerProvider({
    required IPlaybackRepository playbackRepo,
    required ICatalogRepository catalogRepo,
    required this.item,
    required this.platformId,
    int? initialSeason,
    int? initialEpisode,
    int initialResumeMs = 0,
    List<SeriesEpisode> initialEpisodes = const [],
    this.onSaveProgress,
  })  : _playbackRepo = playbackRepo,
        _catalogRepo = catalogRepo,
        _season = item.isSeries ? (initialSeason ?? 1) : null,
        _episode = item.isSeries ? (initialEpisode ?? 1) : null,
        _episodes = initialEpisodes,
        _initialResumeMs = initialResumeMs {
    // Configure libmpv for large ahead buffer so seeking is instant & stutter-free
    player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 64 * 1024 * 1024, // 64 MB smooth cache for instant seeks
        osc: false,
      ),
    );
    videoController = VideoController(player);

    _configureMpvProperties();
    _bindStreams();
    _startProgressSaver();
    unawaited(_ensureEpisodesLoaded());
    unawaited(resolveAndPlay());
  }

  void _configureMpvProperties() {
    try {
      final native = player.platform;
      if (native is NativePlayer) {
        // Fast start + aggressive forward cache + snappy keyframe seek
        unawaited(native.setProperty('cache', 'yes'));
        unawaited(native.setProperty('cache-secs', '90'));
        unawaited(native.setProperty('demuxer-readahead-secs', '90'));
        unawaited(native.setProperty('demuxer-max-bytes', '80MiB'));
        unawaited(native.setProperty('demuxer-max-back-bytes', '40MiB'));
        unawaited(native.setProperty('hr-seek', 'no'));
        unawaited(native.setProperty('network-timeout', '15'));
        unawaited(native.setProperty('tls-verify', 'no'));
        unawaited(native.setProperty('hwdec', 'auto-safe'));
      }
    } catch (_) {
      // Safe fallback on web/platforms without NativePlayer
    }
  }

  void _bindStreams() {
    _subs.add(player.stream.playing.listen((v) {
      _playing = v;
      if (v) {
        _scheduleControlsAutoHide();
      }
      _safeNotify();
    }));

    _subs.add(player.stream.buffering.listen((v) {
      _buffering = v;
      _safeNotify();
    }));

    _subs.add(player.stream.position.listen((pos) {
      if (!_isScrubbing) {
        _position = pos;
        _safeNotify();
      }
    }));

    _subs.add(player.stream.duration.listen((dur) {
      if (dur > Duration.zero) {
        _duration = dur;
        if (!_appliedInitialSeek &&
            _initialResumeMs > 4000 &&
            dur.inMilliseconds > _initialResumeMs + 10000) {
          _appliedInitialSeek = true;
          unawaited(player.seek(Duration(milliseconds: _initialResumeMs)));
        }
        _safeNotify();
      }
    }));

    _subs.add(player.stream.buffer.listen((buf) {
      _buffered = buf;
      _safeNotify();
    }));

    _subs.add(player.stream.tracks.listen((tracks) {
      _audioTracks = tracks.audio
          .where((t) => t.id != 'auto' && t.id != 'no')
          .toList();
      _subtitleTracks = tracks.subtitle
          .where((t) => t.id != 'auto' && t.id != 'no')
          .toList();
      _safeNotify();
    }));

    _subs.add(player.stream.track.listen((track) {
      _activeAudioTrack = track.audio;
      _activeSubtitleTrack = track.subtitle;
      _safeNotify();
    }));

    _subs.add(player.stream.completed.listen((done) {
      if (done && !isLive) {
        final next = nextEpisodeMeta;
        if (next != null) {
          unawaited(playEpisode(next));
        } else {
          _controlsVisible = true;
          _safeNotify();
        }
      }
    }));

    _subs.add(player.stream.error.listen((errMsg) {
      if (errMsg.trim().isEmpty) return;
      _tryFallbackCandidate(errMsg);
    }));
  }

  Future<void> _ensureEpisodesLoaded() async {
    if (!item.isSeries || _episodes.isNotEmpty) return;
    try {
      final detail = await _catalogRepo.loadSeriesDetail(item);
      if (_disposed) return;
      _episodes = detail.episodes;
      _prefetchNextEpisode();
      _safeNotify();
    } catch (_) {}
  }

  void _prefetchNextEpisode() {
    final next = nextEpisodeMeta;
    if (next != null) {
      _playbackRepo.prefetch(item, season: next.season, episode: next.episode);
    }
  }

  Future<void> resolveAndPlay({bool forceRetry = false}) async {
    final gen = ++_sessionGen;
    _bgSourcesTimer?.cancel();
    _error = null;
    _resolving = true;
    _buffering = true;
    _appliedInitialSeek = false;
    _safeNotify();

    // Direct Live TV or episode direct URL path
    final directUrl = (item.raw['stream_url'] ?? '').toString().trim();
    if (isLive && directUrl.startsWith('http')) {
      _candidates = [
        PlaybackCandidate(
          url: directUrl,
          label: 'Live HD',
          quality: 'Live',
          languages: const [],
          isHls: directUrl.toLowerCase().contains('.m3u8'),
        ),
      ];
      _activeCandidateIdx = 0;
      _resolving = false;
      await _openCandidate(0, gen);
      return;
    }

    try {
      final list = await _playbackRepo.resolveFastFirst(
        item,
        season: _season,
        episode: _episode,
      );
      if (_disposed || gen != _sessionGen) return;

      _candidates = list;
      _activeCandidateIdx = 0;
      _resolving = false;
      await _openCandidate(0, gen);

      // Silently enrich alternate qualities/languages 2.5s AFTER video starts!
      _scheduleBackgroundSourceEnrichment(gen);
      _prefetchNextEpisode();
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      _resolving = false;
      _buffering = false;
      _error = e.toString().replaceFirst('Exception: ', '');
      _safeNotify();
    }
  }

  Future<void> _openCandidate(
    int index,
    int gen, {
    Duration? seekTo,
  }) async {
    if (_disposed || gen != _sessionGen || index < 0 || index >= _candidates.length) {
      return;
    }
    _activeCandidateIdx = index;
    _error = null;
    _buffering = true;
    _safeNotify();

    final cand = _candidates[index];
    final headers = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36',
      ...cand.headers,
    };

    try {
      await player.open(
        Media(cand.url, httpHeaders: headers),
        play: true,
      );
      if (_disposed || gen != _sessionGen) return;
      if (seekTo != null && seekTo > Duration.zero) {
        _appliedInitialSeek = true;
        await player.seek(seekTo);
      }
      if (_playbackRate != 1.0) {
        await player.setRate(_playbackRate);
      }
      await player.setVolume(_muted ? 0 : _volume);
      _scheduleControlsAutoHide();
    } catch (e) {
      _tryFallbackCandidate(e.toString());
    }
  }

  void _tryFallbackCandidate(String reason) {
    if (_disposed) return;
    final nextIdx = _activeCandidateIdx + 1;
    if (nextIdx < _candidates.length) {
      showToast('Switching to backup source...');
      unawaited(_openCandidate(nextIdx, _sessionGen, seekTo: _position));
      return;
    }
    // If only fast single source was fetched, try loading full sources before showing error
    if (!_playbackRepo.isFullyResolved(item, season: _season, episode: _episode) &&
        !_loadingMoreSources) {
      unawaited(_fetchMoreSourcesAndFallback());
      return;
    }
    _buffering = false;
    _error = 'Stream playback failed. Tap Retry to load another source.';
    _controlsVisible = true;
    _safeNotify();
  }

  Future<void> _fetchMoreSourcesAndFallback() async {
    final gen = _sessionGen;
    _loadingMoreSources = true;
    _safeNotify();
    try {
      final merged = await _playbackRepo.loadBackgroundSources(
        item,
        season: _season,
        episode: _episode,
      );
      if (_disposed || gen != _sessionGen) return;
      final currentUrl = activeCandidate?.url;
      _candidates = merged;
      final nextIdx = merged.indexWhere((c) => c.url != currentUrl);
      if (nextIdx >= 0) {
        await _openCandidate(nextIdx, gen, seekTo: _position);
      } else {
        _buffering = false;
        _error = 'Playback stream unavailable for this title.';
      }
    } finally {
      _loadingMoreSources = false;
      _safeNotify();
    }
  }

  void _scheduleBackgroundSourceEnrichment(int gen) {
    if (isLive) return;
    if (_playbackRepo.isFullyResolved(item, season: _season, episode: _episode)) {
      return;
    }
    _bgSourcesTimer?.cancel();
    _bgSourcesTimer = Timer(const Duration(milliseconds: 2500), () async {
      if (_disposed || gen != _sessionGen) return;
      _loadingMoreSources = true;
      _safeNotify();
      try {
        final merged = await _playbackRepo.loadBackgroundSources(
          item,
          season: _season,
          episode: _episode,
        );
        if (_disposed || gen != _sessionGen) return;
        final currentUrl = activeCandidate?.url;
        _candidates = merged;
        if (currentUrl != null) {
          final newIdx = merged.indexWhere((c) => c.url == currentUrl);
          if (newIdx >= 0) _activeCandidateIdx = newIdx;
        }
      } finally {
        _loadingMoreSources = false;
        _safeNotify();
      }
    });
  }

  // --- Playback Controls ---

  Future<void> togglePlayPause() async {
    await player.playOrPause();
    showControls();
  }

  Future<void> seekRelative(int deltaSeconds) async {
    if (isLive || _duration <= Duration.zero) return;
    final targetMs = (_position.inMilliseconds + deltaSeconds * 1000)
        .clamp(0, _duration.inMilliseconds);
    _position = Duration(milliseconds: targetMs);
    _safeNotify();
    showToast(deltaSeconds > 0 ? '+${deltaSeconds}s' : '${deltaSeconds}s');
    await player.seek(_position);
    showControls();
  }

  void beginScrub(double seconds) {
    _isScrubbing = true;
    _scrubPreviewSec = seconds;
    _hideControlsTimer?.cancel();
    _safeNotify();
  }

  void updateScrub(double seconds) {
    _scrubPreviewSec = seconds;
    _safeNotify();
  }

  Future<void> commitScrub(double seconds) async {
    final target = Duration(milliseconds: (seconds * 1000).round());
    _isScrubbing = false;
    _position = target;
    _safeNotify();
    await player.seek(target);
    _scheduleControlsAutoHide();
  }

  Future<void> switchQuality(int index) async {
    if (index == _activeCandidateIdx || index < 0 || index >= _candidates.length) {
      closeDrawer();
      return;
    }
    final resumeAt = _position;
    closeDrawer();
    showToast('Switching to ${_candidates[index].label}');
    await _openCandidate(index, _sessionGen, seekTo: resumeAt);
  }

  Future<void> selectAudioTrack(AudioTrack track) async {
    await player.setAudioTrack(track);
    showToast('Audio: ${track.title ?? track.language ?? track.id}');
    closeDrawer();
  }

  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    await player.setSubtitleTrack(track);
    showToast(
      track.id == 'no'
          ? 'Subtitles Off'
          : 'Subtitles: ${track.title ?? track.language ?? track.id}',
    );
    closeDrawer();
  }

  Future<void> selectExternalSubtitle(SubtitleTrackOption option) async {
    await player.setSubtitleTrack(SubtitleTrack.uri(option.url, title: option.lang));
    showToast('Subtitles: ${option.lang}');
    closeDrawer();
  }

  Future<void> loadLocalSubtitleFile(String filePath, String fileName) async {
    await player.setSubtitleTrack(SubtitleTrack.uri(filePath, title: fileName));
    showToast('Loaded $fileName');
    closeDrawer();
  }

  void setSubtitleSize(SubtitleSizePreset preset) {
    _subtitleSize = preset;
    _safeNotify();
  }

  Future<void> setPlaybackRate(double rate) async {
    _playbackRate = rate;
    await player.setRate(rate);
    showToast('${rate}x Speed');
    _safeNotify();
  }

  void cycleFitMode() {
    switch (_fitMode) {
      case PlayerFitMode.contain:
        _fitMode = PlayerFitMode.cover;
        showToast('Screen Fit: Zoom');
        break;
      case PlayerFitMode.cover:
        _fitMode = PlayerFitMode.fill;
        showToast('Screen Fit: Stretch');
        break;
      case PlayerFitMode.fill:
        _fitMode = PlayerFitMode.contain;
        showToast('Screen Fit: Original');
        break;
    }
    _safeNotify();
  }

  void setFitMode(PlayerFitMode mode) {
    _fitMode = mode;
    _safeNotify();
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0, 100);
    _muted = _volume == 0;
    await player.setVolume(_volume);
    _safeNotify();
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    await player.setVolume(_muted ? 0 : (_volume > 0 ? _volume : 80));
    _safeNotify();
  }

  Future<void> playEpisode(SeriesEpisode ep) async {
    _persistCurrentProgress();
    _season = ep.season;
    _episode = ep.episode;
    _initialResumeMs = 0;
    _position = Duration.zero;
    _duration = Duration.zero;
    _activeDrawer = PlayerDrawer.none;
    showToast('S${ep.season} E${ep.episode} · ${ep.title}');
    await resolveAndPlay();
  }

  // --- UI Chrome State ---

  void toggleControls() {
    if (_activeDrawer != PlayerDrawer.none) {
      _activeDrawer = PlayerDrawer.none;
      _safeNotify();
      return;
    }
    _controlsVisible = !_controlsVisible;
    if (_controlsVisible) {
      _scheduleControlsAutoHide();
    } else {
      _hideControlsTimer?.cancel();
    }
    _safeNotify();
  }

  void showControls() {
    if (!_controlsVisible) {
      _controlsVisible = true;
      _safeNotify();
    }
    _scheduleControlsAutoHide();
  }

  void openDrawer(PlayerDrawer drawer) {
    _activeDrawer = _activeDrawer == drawer ? PlayerDrawer.none : drawer;
    if (_activeDrawer != PlayerDrawer.none) {
      _hideControlsTimer?.cancel();
      _controlsVisible = true;
    } else {
      _scheduleControlsAutoHide();
    }
    _safeNotify();
  }

  void closeDrawer() {
    if (_activeDrawer == PlayerDrawer.none) return;
    _activeDrawer = PlayerDrawer.none;
    _scheduleControlsAutoHide();
    _safeNotify();
  }

  void showToast(String message) {
    _toastMessage = message;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      _toastMessage = null;
      _safeNotify();
    });
    _safeNotify();
  }

  void _scheduleControlsAutoHide() {
    _hideControlsTimer?.cancel();
    if (!_playing || _activeDrawer != PlayerDrawer.none || _isScrubbing) return;
    _hideControlsTimer = Timer(const Duration(milliseconds: 3600), () {
      if (_playing && _activeDrawer == PlayerDrawer.none && !_isScrubbing) {
        _controlsVisible = false;
        _safeNotify();
      }
    });
  }

  void _startProgressSaver() {
    _saveProgressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _persistCurrentProgress();
    });
  }

  void _persistCurrentProgress() {
    if (isLive || _duration.inMilliseconds <= 0 || _position.inMilliseconds < 3000) {
      return;
    }
    onSaveProgress?.call(
      _position.inMilliseconds,
      _duration.inMilliseconds,
      _season,
      _episode,
    );
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _persistCurrentProgress();
    _hideControlsTimer?.cancel();
    _toastTimer?.cancel();
    _bgSourcesTimer?.cancel();
    _saveProgressTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(player.dispose());
    super.dispose();
  }
}
