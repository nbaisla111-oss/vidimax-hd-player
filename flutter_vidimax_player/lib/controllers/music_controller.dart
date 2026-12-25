import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/music_model.dart';
import '../services/music_scanner_service.dart';
import '../services/permission_service.dart';
import '../services/system_controls_service.dart';

enum MusicLoopMode { off, all, single }

enum AudioCategory { allMusic, whatsappVoice, whatsappAudio, recordings }

class EqBandModel {
  final int index;
  final int centerFreqHz;
  final String label;
  final int levelMb;

  const EqBandModel({
    required this.index,
    required this.centerFreqHz,
    required this.label,
    required this.levelMb,
  });

  EqBandModel copyWith({int? levelMb}) {
    return EqBandModel(
      index: index,
      centerFreqHz: centerFreqHz,
      label: label,
      levelMb: levelMb ?? this.levelMb,
    );
  }
}

class MusicController extends ChangeNotifier with WidgetsBindingObserver {
  final MusicScannerService _scannerService = MusicScannerService();
  final AudioPlayer _audioPlayer = AudioPlayer();

  List<MusicModel> _allSongs = [];
  List<MusicModel> _whatsappVoiceSongs = [];
  List<MusicModel> _whatsappAudioSongs = [];
  List<MusicModel> _recordingSongs = [];
  AudioCategory _selectedCategory = AudioCategory.allMusic;

  List<MusicModel> _playlist = [];
  int _currentIndex = -1;

  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isShuffle = false;
  MusicLoopMode _loopMode = MusicLoopMode.all;
  bool _isLoading = false;
  String _searchQuery = '';
  String? _selectedFolder;
  final Set<String> _favoriteIds = {};
  int _sortOption = 0; // 0: Date, 1: Name, 2: Duration, 3: Artist

  // Memoized list caches so playback progress ticks never re-sort the full library
  List<MusicModel> _cachedSongs = const [];
  List<String> _cachedFolders = const [];
  List<MusicModel> _cachedFavorites = const [];
  bool _listsDirty = true;

  void _invalidateListCaches() {
    _listsDirty = true;
  }

  // Real Android Hardware Equalizer State
  bool _eqSupported = true;
  bool _eqEnabled = false;
  String _eqPreset = 'Normal';
  List<String> _eqPresets = const [
    'Custom',
    'Bass booster',
    'Vocal booster',
    'Treble booster',
    'Normal',
    'Pop',
    'HipHop',
    'Rock',
    'Electronic',
    'Heavy metal',
    'R&B',
    'Folk',
    'Dance',
    'Jazz',
    'Classic',
    'Latin',
  ];
  List<EqBandModel> _eqBands = const [];
  int _eqMinMb = -1500;
  int _eqMaxMb = 1500;
  int _bassStrength = 0; // 0..1000
  int _loudnessGainMb = 0; // 0..1500
  int _virtualizerStrength = 0; // 0..1000

  // Playback Getters
  bool get isPlaying => _isPlaying;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get isShuffle => _isShuffle;
  MusicLoopMode get loopMode => _loopMode;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String? get selectedFolder => _selectedFolder;
  int get sortOption => _sortOption;
  AudioCategory get selectedCategory => _selectedCategory;
  List<MusicModel> get playlist => _playlist.isNotEmpty ? _playlist : _activeCategoryPool;
  int get currentIndex => _currentIndex;

  // Equalizer Getters
  bool get eqSupported => _eqSupported;
  bool get eqEnabled => _eqEnabled;
  String get eqPreset => _eqPreset;
  List<String> get eqPresets => _eqPresets;
  List<EqBandModel> get eqBands => _eqBands;
  int get eqMinMb => _eqMinMb;
  int get eqMaxMb => _eqMaxMb;
  int get bassStrength => _bassStrength;
  int get loudnessGainMb => _loudnessGainMb;
  int get virtualizerStrength => _virtualizerStrength;

  List<MusicModel> get _activeCategoryPool {
    switch (_selectedCategory) {
      case AudioCategory.whatsappVoice:
        return _whatsappVoiceSongs;
      case AudioCategory.whatsappAudio:
        return _whatsappAudioSongs;
      case AudioCategory.recordings:
        return _recordingSongs;
      case AudioCategory.allMusic:
        return _allSongs;
    }
  }

  int categoryCount(AudioCategory category) {
    switch (category) {
      case AudioCategory.whatsappVoice:
        return _whatsappVoiceSongs.length;
      case AudioCategory.whatsappAudio:
        return _whatsappAudioSongs.length;
      case AudioCategory.recordings:
        return _recordingSongs.length;
      case AudioCategory.allMusic:
        return _allSongs.length;
    }
  }

  MusicModel? get currentSong {
    final list = playlist;
    if (_currentIndex >= 0 && _currentIndex < list.length) {
      return list[_currentIndex];
    }
    return null;
  }

  void _rebuildListCachesIfNeeded() {
    if (!_listsDirty) return;
    _listsDirty = false;

    final pool = _activeCategoryPool;

    // Folders
    final Set<String> folderSet = {};
    for (final song in pool) {
      if (song.folder.isNotEmpty) {
        folderSet.add(song.folder);
      }
    }
    _cachedFolders = folderSet.toList()..sort();

    // Favorites
    final seenFav = <String>{};
    final combinedFav = <MusicModel>[];
    for (final p in [_allSongs, _whatsappAudioSongs, _whatsappVoiceSongs, _recordingSongs]) {
      for (final s in p) {
        if (_favoriteIds.contains(s.id) && seenFav.add(s.id)) {
          combinedFav.add(s.copyWith(isFavorite: true));
        }
      }
    }
    _cachedFavorites = combinedFav;

    // Filtered & sorted songs
    List<MusicModel> list = List.from(pool);
    if (_selectedFolder != null) {
      list = list.where((s) => s.folder == _selectedFolder).toList();
    }
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.toLowerCase().trim();
      list = list.where((s) {
        return s.title.toLowerCase().contains(q) ||
            s.artist.toLowerCase().contains(q) ||
            s.album.toLowerCase().contains(q) ||
            s.folder.toLowerCase().contains(q);
      }).toList();
    }
    switch (_sortOption) {
      case 1:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case 2:
        list.sort((a, b) => b.duration.compareTo(a.duration));
        break;
      case 3:
        list.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
        break;
      case 0:
      default:
        list.sort((a, b) => b.dateAdded.compareTo(a.dateAdded));
        break;
    }
    _cachedSongs = list.map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id))).toList();
  }

  List<String> get folders {
    _rebuildListCachesIfNeeded();
    return _cachedFolders;
  }

  List<MusicModel> get favoriteSongs {
    _rebuildListCachesIfNeeded();
    return _cachedFavorites;
  }

  List<MusicModel> get songs {
    _rebuildListCachesIfNeeded();
    return _cachedSongs;
  }

  bool _notificationPermRequested = false;
  DateTime _lastNotificationSync = DateTime.fromMillisecondsSinceEpoch(0);
  bool _lastNotifiedPlaying = false;
  String? _lastNotifiedSongId;

  StreamSubscription<void>? _permissionSub;
  bool _isScanning = false;
  bool _pendingRescan = false;
  DateTime? _lastScanAt;

  bool _isChangingTrack = false;
  DateTime _trackStartTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _usingNativeEngine = false;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    SystemControlsService().setMusicMediaActionHandler(_handleMediaNotificationAction);
    SystemControlsService().setAudioLibraryChangedHandler(() {
      scanMusic(silent: _allSongs.isNotEmpty);
    });
    SystemControlsService().setAudioEngineStateHandler(_handleNativeAudioEngineState);
    _permissionSub = PermissionService().onPermissionsUpdated.listen((_) {
      checkPermissionAndAutoRefresh();
    });

    _initAudioListeners();
    await _loadFavorites();

    // Hardware Equalizer is loaded lazily when the user opens Equalizer or plays audio
    // so cold app startup stays fast on older Android devices.

    // 1. Load cached tracks + special audio categories immediately (0ms UI display)
    final cached = await _scannerService.getCachedMusic();
    final cachedSpecial = await _scannerService.getCachedSpecialCategories();
    if (cached.isNotEmpty || cachedSpecial.isNotEmpty) {
      _allSongs = cached.map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id))).toList();
      _whatsappVoiceSongs = (cachedSpecial['whatsappVoice'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();
      _whatsappAudioSongs = (cachedSpecial['whatsappAudio'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();
      _recordingSongs = (cachedSpecial['recordings'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();

      if (_playlist.isEmpty) {
        _playlist = List.from(_allSongs);
      }
      _invalidateListCaches();
      notifyListeners();
    }

    // 2. Ensure audio/storage permission is checked/awaited cleanly before initial full scan
    final permService = PermissionService();
    bool hasPerm = await permService.hasAudioPermission();
    if (!hasPerm) {
      await permService.requestStoragePermissions();
      hasPerm = await permService.hasAudioPermission();
    }

    // 3. Slight stagger so Videos tab first frame renders cleanly before audio scan
    await Future.delayed(const Duration(milliseconds: 350));
    await scanMusic(silent: _allSongs.isNotEmpty);

    // 4. Short delayed backup scan in case OS MediaStore finished indexing just after grant
    if (hasPerm && _allSongs.every((s) => s.id.startsWith('sample_'))) {
      Future.delayed(const Duration(milliseconds: 900), () {
        scanMusic(silent: true);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkPermissionAndAutoRefresh();
    }
  }

  Future<void> checkPermissionAndAutoRefresh() async {
    final hasPerm = await PermissionService().hasAudioPermission();
    if (hasPerm) {
      await scanMusic(silent: _allSongs.isNotEmpty);
    }
  }

  Future<void> refreshIfNeeded() async {
    final now = DateTime.now();
    final stale = _lastScanAt == null || now.difference(_lastScanAt!).inSeconds >= 8;
    final hasOnlySamples = _allSongs.isNotEmpty && _allSongs.every((s) => s.id.startsWith('sample_'));
    if (stale || _allSongs.isEmpty || hasOnlySamples) {
      await checkPermissionAndAutoRefresh();
    }
  }

  void _handleMediaNotificationAction(String action) {
    if (action == 'prev') {
      playPrevious();
    } else if (action == 'next') {
      playNext();
    } else if (action == 'toggle') {
      togglePlayPause();
    } else if (action == 'play') {
      if (!_isPlaying) togglePlayPause();
    } else if (action == 'pause') {
      if (_isPlaying) togglePlayPause();
    } else if (action == 'stop') {
      pausePlayback(clearNotification: true);
    } else if (action.startsWith('seek:')) {
      final ms = int.tryParse(action.substring(5));
      if (ms != null) {
        seekTo(Duration(milliseconds: ms));
      }
    }
  }

  Future<void> pausePlayback({bool clearNotification = false}) async {
    try {
      if (_usingNativeEngine) {
        await SystemControlsService().audioEnginePause();
      } else {
        await _audioPlayer.pause();
      }
      _isPlaying = false;
      if (clearNotification) {
        _lastNotifiedSongId = null;
        await SystemControlsService().clearMediaNotification();
      } else {
        _syncMediaNotification(force: true);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> pauseForVideo() async {
    if (_isPlaying || currentSong != null) {
      await pausePlayback(clearNotification: false);
    }
  }

  void _syncMediaNotification({bool force = false}) {
    final song = currentSong;
    if (song == null) return;

    final now = DateTime.now();
    final stateChanged = _isPlaying != _lastNotifiedPlaying || song.id != _lastNotifiedSongId;
    if (!force && !stateChanged && now.difference(_lastNotificationSync).inSeconds < 5) {
      return;
    }

    _lastNotificationSync = now;
    _lastNotifiedPlaying = _isPlaying;
    _lastNotifiedSongId = song.id;

    final effectiveDuration = _duration > Duration.zero ? _duration : song.duration;

    SystemControlsService().updateMediaNotification(
      title: song.title,
      subtitle: song.artist,
      path: song.path,
      mediaType: 'audio',
      isPlaying: _isPlaying,
      durationMs: effectiveDuration.inMilliseconds,
      positionMs: _position.inMilliseconds,
    );
  }

  void _handleNativeAudioEngineState(Map<String, dynamic> state) {
    if (!_usingNativeEngine) return;

    final playing = state['playing'] as bool? ?? false;
    final completed = state['completed'] as bool? ?? false;
    final posMs = (state['positionMs'] as num?)?.toInt() ?? 0;
    final durMs = (state['durationMs'] as num?)?.toInt() ?? 0;

    final playingChanged = _isPlaying != playing;
    _isPlaying = playing;
    _position = Duration(milliseconds: posMs.clamp(0, 1 << 30));
    if (durMs > 0) {
      _duration = Duration(milliseconds: durMs);
    }

    if (completed) {
      if (_isChangingTrack) {
        notifyListeners();
        return;
      }
      final elapsedMs = DateTime.now().difference(_trackStartTime).inMilliseconds;
      if (elapsedMs < 800 && _duration.inSeconds > 2) {
        notifyListeners();
        return;
      }
      if (_loopMode == MusicLoopMode.single) {
        SystemControlsService().audioEngineSeek(0).then((_) {
          SystemControlsService().audioEngineResume();
        });
      } else {
        playNext(autoTrigger: true);
      }
      return;
    }

    if (playingChanged && currentSong != null) {
      _syncMediaNotification(force: true);
    }
    notifyListeners();
  }

  void _initAudioListeners() {
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (_usingNativeEngine) return;
      _isPlaying = state == PlayerState.playing;
      if (currentSong != null) {
        _syncMediaNotification(force: true);
      }
      notifyListeners();
    });

    _audioPlayer.onDurationChanged.listen((newDuration) {
      if (_usingNativeEngine) return;
      _duration = newDuration;
      if (currentSong != null && newDuration > Duration.zero) {
        _syncMediaNotification(force: true);
      }
      notifyListeners();
    });

    _audioPlayer.onPositionChanged.listen((newPosition) {
      if (_usingNativeEngine) return;
      _position = newPosition;
      notifyListeners();
    });

    _audioPlayer.onPlayerComplete.listen((_) {
      if (_usingNativeEngine) return;
      if (_isChangingTrack) return;

      final elapsedMs = DateTime.now().difference(_trackStartTime).inMilliseconds;
      if (elapsedMs < 1500 && _duration.inSeconds > 2) {
        return;
      }

      if (_loopMode == MusicLoopMode.single) {
        _audioPlayer.seek(Duration.zero);
        _audioPlayer.resume();
      } else {
        playNext(autoTrigger: true);
      }
    });
  }

  Future<void> scanMusic({bool silent = false}) async {
    if (_isScanning) {
      _pendingRescan = true;
      return;
    }
    _isScanning = true;

    if (!silent && _allSongs.isEmpty) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final hasPerm = await PermissionService().hasAudioPermission();
      final results = await Future.wait([
        _scannerService.scanDeviceMusic(allowSampleFallback: hasPerm),
        _scannerService.scanSpecialAudioCategories(),
      ]);
      _lastScanAt = DateTime.now();

      final scanned = results[0] as List<MusicModel>;
      final specialMap = results[1] as Map<String, List<MusicModel>>;

      final mapped = scanned.map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id))).toList();
      final hasRealMapped = mapped.isNotEmpty && !mapped.every((s) => s.id.startsWith('sample_'));
      final currentlyHasReal = _allSongs.isNotEmpty && !_allSongs.every((s) => s.id.startsWith('sample_'));

      if (hasRealMapped || (!currentlyHasReal && mapped.isNotEmpty) || (hasPerm && scanned.isEmpty)) {
        _allSongs = mapped;

        final playlistOnlySamples = _playlist.isNotEmpty && _playlist.every((s) => s.id.startsWith('sample_'));
        if (_playlist.isEmpty || (hasRealMapped && (playlistOnlySamples || currentSong == null))) {
          _playlist = List.from(_allSongs);
          if (currentSong == null) {
            _currentIndex = -1;
          }
        }
      }

      _whatsappVoiceSongs = (specialMap['whatsappVoice'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();
      _whatsappAudioSongs = (specialMap['whatsappAudio'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();
      _recordingSongs = (specialMap['recordings'] ?? const [])
          .map((s) => s.copyWith(isFavorite: _favoriteIds.contains(s.id)))
          .toList();
      _invalidateListCaches();
    } catch (e) {
      debugPrint("Error scanning music: $e");
    } finally {
      _isLoading = false;
      _isScanning = false;
      notifyListeners();

      if (_pendingRescan) {
        _pendingRescan = false;
        Future.microtask(() => scanMusic(silent: true));
      }
    }
  }

  Future<void> playSong(MusicModel song, {List<MusicModel>? queue}) async {
    if (!_notificationPermRequested) {
      _notificationPermRequested = true;
      await PermissionService().requestNotificationPermission();
    }

    _isChangingTrack = true;
    _trackStartTime = DateTime.now();

    if (queue != null && queue.isNotEmpty) {
      _playlist = List.from(queue);
    } else if (_playlist.isEmpty) {
      _playlist = List.from(_activeCategoryPool);
    }

    final foundIdx = _playlist.indexWhere((s) => s.id == song.id);
    if (foundIdx != -1) {
      _currentIndex = foundIdx;
    } else {
      _playlist.insert(0, song);
      _currentIndex = 0;
    }

    try {
      _position = Duration.zero;
      _duration = song.duration;

      if (Platform.isAndroid) {
        await _audioPlayer.stop();
        _usingNativeEngine = true;
        final started = await SystemControlsService().audioEnginePlay(song.path);
        if (!started) {
          // Fallback to AudioPlayers if native MediaPlayer failed to open URL/source
          _usingNativeEngine = false;
          if (song.path.startsWith('http://') || song.path.startsWith('https://')) {
            await _audioPlayer.play(UrlSource(song.path));
          } else {
            await _audioPlayer.play(DeviceFileSource(song.path));
          }
        }
      } else {
        _usingNativeEngine = false;
        await _audioPlayer.stop();
        if (song.path.startsWith('http://') || song.path.startsWith('https://')) {
          await _audioPlayer.play(UrlSource(song.path));
        } else {
          await _audioPlayer.play(DeviceFileSource(song.path));
        }
      }
      _isPlaying = true;
      _syncMediaNotification(force: true);
    } catch (e) {
      debugPrint("Error playing song ${song.title}: $e");
    } finally {
      Future.delayed(const Duration(milliseconds: 600), () {
        _isChangingTrack = false;
      });
    }
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (currentSong == null) {
      if (_activeCategoryPool.isNotEmpty) {
        await playSong(_activeCategoryPool.first);
      }
      return;
    }

    try {
      if (_usingNativeEngine) {
        if (_isPlaying) {
          await SystemControlsService().audioEnginePause();
          _isPlaying = false;
        } else {
          final resumed = await SystemControlsService().audioEngineResume();
          if (!resumed && currentSong != null) {
            await SystemControlsService().audioEnginePlay(currentSong!.path);
          }
          _isPlaying = true;
        }
      } else {
        if (_isPlaying) {
          await _audioPlayer.pause();
          _isPlaying = false;
        } else {
          await _audioPlayer.resume();
          _isPlaying = true;
        }
      }
      _syncMediaNotification(force: true);
    } catch (e) {
      debugPrint("Error toggling play/pause: $e");
    }
    notifyListeners();
  }

  Future<void> playNext({bool autoTrigger = false}) async {
    if (_playlist.isEmpty) return;

    if (_loopMode == MusicLoopMode.off && autoTrigger && _currentIndex >= _playlist.length - 1) {
      if (_usingNativeEngine) {
        await SystemControlsService().audioEngineStop();
      } else {
        await _audioPlayer.stop();
      }
      _isPlaying = false;
      _syncMediaNotification(force: true);
      notifyListeners();
      return;
    }

    if (_isShuffle && _playlist.length > 1) {
      final random = Random();
      int nextIdx = random.nextInt(_playlist.length);
      if (nextIdx == _currentIndex) {
        nextIdx = (nextIdx + 1) % _playlist.length;
      }
      _currentIndex = nextIdx;
    } else {
      _currentIndex = (_currentIndex + 1) % _playlist.length;
    }

    final nextSong = _playlist[_currentIndex];
    await playSong(nextSong);
  }

  Future<void> playPrevious() async {
    if (_playlist.isEmpty) return;

    if (_position.inSeconds > 3) {
      await seekTo(Duration.zero);
      return;
    }

    _currentIndex = (_currentIndex - 1 + _playlist.length) % _playlist.length;
    final prevSong = _playlist[_currentIndex];
    await playSong(prevSong);
  }

  Future<void> seekTo(Duration targetPosition) async {
    try {
      if (_usingNativeEngine) {
        await SystemControlsService().audioEngineSeek(targetPosition.inMilliseconds);
      } else {
        await _audioPlayer.seek(targetPosition);
      }
      _position = targetPosition;
      _syncMediaNotification(force: true);
      notifyListeners();
    } catch (e) {
      debugPrint("Error seeking music: $e");
    }
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    notifyListeners();
  }

  void toggleLoopMode() {
    if (_loopMode == MusicLoopMode.all) {
      _loopMode = MusicLoopMode.single;
    } else if (_loopMode == MusicLoopMode.single) {
      _loopMode = MusicLoopMode.off;
    } else {
      _loopMode = MusicLoopMode.all;
    }
    notifyListeners();
  }

  Future<void> toggleFavorite(MusicModel song) async {
    if (_favoriteIds.contains(song.id)) {
      _favoriteIds.remove(song.id);
    } else {
      _favoriteIds.add(song.id);
    }
    await _saveFavorites();
    _invalidateListCaches();
    notifyListeners();
  }

  void setCategory(AudioCategory category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    _selectedFolder = null;
    _invalidateListCaches();
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _invalidateListCaches();
    notifyListeners();
  }

  void setSelectedFolder(String? folder) {
    _selectedFolder = folder;
    _invalidateListCaches();
    notifyListeners();
  }

  void setSortOption(int option) {
    _sortOption = option;
    _invalidateListCaches();
    notifyListeners();
  }

  // Real Android Equalizer Control Methods
  void _applyEqualizerPayload(Map<String, dynamic> info) {
    if (info.isEmpty) return;
    _eqSupported = info['supported'] as bool? ?? true;
    _eqEnabled = info['enabled'] as bool? ?? _eqEnabled;
    _eqPreset = info['preset'] as String? ?? _eqPreset;
    _eqMinMb = (info['minMb'] as num?)?.toInt() ?? _eqMinMb;
    _eqMaxMb = (info['maxMb'] as num?)?.toInt() ?? _eqMaxMb;
    _bassStrength = (info['bassStrength'] as num?)?.toInt() ?? _bassStrength;
    _loudnessGainMb = (info['loudnessGainMb'] as num?)?.toInt() ?? _loudnessGainMb;
    _virtualizerStrength = (info['virtualizerStrength'] as num?)?.toInt() ?? _virtualizerStrength;

    final rawPresets = info['presets'];
    if (rawPresets is List && rawPresets.isNotEmpty) {
      _eqPresets = rawPresets.map((e) => e.toString()).toList();
    }

    final rawBands = info['bands'];
    if (rawBands is List) {
      final parsed = <EqBandModel>[];
      for (final item in rawBands) {
        if (item is Map) {
          parsed.add(
            EqBandModel(
              index: (item['index'] as num?)?.toInt() ?? parsed.length,
              centerFreqHz: (item['centerFreqHz'] as num?)?.toInt() ?? 1000,
              label: item['label'] as String? ?? '1kHz',
              levelMb: (item['levelMb'] as num?)?.toInt() ?? 0,
            ),
          );
        }
      }
      _eqBands = parsed;
    }
    notifyListeners();
  }

  Future<void> loadEqualizerInfo() async {
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().getEqualizerInfo();
    _applyEqualizerPayload(info);
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    _eqEnabled = enabled;
    notifyListeners();
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().setEqualizerEnabled(enabled);
    _applyEqualizerPayload(info);
  }

  Future<void> setBandLevel(int bandIndex, int levelMb) async {
    if (bandIndex >= 0 && bandIndex < _eqBands.length) {
      final updated = List<EqBandModel>.from(_eqBands);
      updated[bandIndex] = updated[bandIndex].copyWith(levelMb: levelMb);
      _eqBands = updated;
      _eqPreset = 'Custom';
      if (!_eqEnabled) _eqEnabled = true;
      notifyListeners();
    }
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().setEqualizerBandLevel(bandIndex, levelMb);
    _applyEqualizerPayload(info);
  }

  Future<void> applyEqualizerPreset(String preset) async {
    _eqPreset = preset;
    if (preset != 'Normal' && !_eqEnabled) {
      _eqEnabled = true;
    }
    notifyListeners();
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().applyEqualizerPreset(preset);
    _applyEqualizerPayload(info);
  }

  Future<void> setBassStrength(int strength) async {
    _bassStrength = strength.clamp(0, 1000);
    if (_bassStrength > 0 && !_eqEnabled) _eqEnabled = true;
    notifyListeners();
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().setBassBoostStrength(_bassStrength);
    _applyEqualizerPayload(info);
  }

  Future<void> setLoudnessGain(int gainMb) async {
    _loudnessGainMb = gainMb.clamp(0, 1500);
    if (_loudnessGainMb > 0 && !_eqEnabled) _eqEnabled = true;
    notifyListeners();
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().setLoudnessGain(_loudnessGainMb);
    _applyEqualizerPayload(info);
  }

  Future<void> setVirtualizerStrength(int strength) async {
    _virtualizerStrength = strength.clamp(0, 1000);
    if (_virtualizerStrength > 0 && !_eqEnabled) _eqEnabled = true;
    notifyListeners();
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().setVirtualizerStrength(_virtualizerStrength);
    _applyEqualizerPayload(info);
  }

  Future<void> resetEqualizer() async {
    if (!Platform.isAndroid) return;
    final info = await SystemControlsService().resetEqualizer();
    _applyEqualizerPayload(info);
  }

  // Real Delete Audio Files (Single & Multi-Select)
  Future<Map<String, dynamic>> deleteSongs(List<MusicModel> targets) async {
    final localTargets = targets.where((s) => !s.path.startsWith('http')).toList();
    if (localTargets.isEmpty) {
      return {
        'success': false,
        'deletedPaths': <String>[],
        'failedPaths': targets.map((e) => e.path).toList(),
        'cancelled': false,
      };
    }

    final result = await SystemControlsService().deleteMediaFiles(
      paths: localTargets.map((s) => s.path).toList(),
      mediaType: 'audio',
    );

    final deletedSet = ((result['deletedPaths'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .toSet();

    if (deletedSet.isNotEmpty) {
      final activeSong = currentSong;
      if (activeSong != null && deletedSet.contains(activeSong.path)) {
        if (_usingNativeEngine) {
          await SystemControlsService().audioEngineStop();
        } else {
          await _audioPlayer.stop();
        }
        _isPlaying = false;
        _position = Duration.zero;
        _duration = Duration.zero;
        _currentIndex = -1;
        _lastNotifiedSongId = null;
        await SystemControlsService().clearMediaNotification();
      }

      _allSongs.removeWhere((s) => deletedSet.contains(s.path));
      _whatsappVoiceSongs.removeWhere((s) => deletedSet.contains(s.path));
      _whatsappAudioSongs.removeWhere((s) => deletedSet.contains(s.path));
      _recordingSongs.removeWhere((s) => deletedSet.contains(s.path));

      final survivingCurrentId = currentSong?.id;
      _playlist.removeWhere((s) => deletedSet.contains(s.path));
      if (survivingCurrentId != null) {
        _currentIndex = _playlist.indexWhere((s) => s.id == survivingCurrentId);
      }

      _invalidateListCaches();

      if (_selectedFolder != null && !folders.contains(_selectedFolder)) {
        _selectedFolder = null;
        _invalidateListCaches();
      }

      await _scannerService.updateAllCaches(
        allMusic: _allSongs,
        whatsappVoice: _whatsappVoiceSongs,
        whatsappAudio: _whatsappAudioSongs,
        recordings: _recordingSongs,
      );
      notifyListeners();
    }

    return result;
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('vidimax_music_favorites') ?? [];
      _favoriteIds.addAll(list);
    } catch (_) {}
  }

  Future<void> _saveFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('vidimax_music_favorites', _favoriteIds.toList());
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _permissionSub?.cancel();
    SystemControlsService().setAudioLibraryChangedHandler(null);
    SystemControlsService().setAudioEngineStateHandler(null);
    if (_usingNativeEngine) {
      SystemControlsService().audioEngineStop();
    }
    _audioPlayer.dispose();
    super.dispose();
  }
}
