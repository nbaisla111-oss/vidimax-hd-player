import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SystemControlsService {
  static final SystemControlsService _instance = SystemControlsService._internal();
  factory SystemControlsService() => _instance;

  static const MethodChannel _channel = MethodChannel('com.rox.player/system_controls');

  void Function(String action)? _musicMediaActionHandler;

  void Function(bool isPip)? _onPipModeChanged;
  void Function(String action)? _onPipAction;
  VoidCallback? _onPlayerBackgrounded;
  void Function(String action)? _videoMediaActionHandler;
  VoidCallback? _onAudioLibraryChanged;
  VoidCallback? _onVideoLibraryChanged;
  void Function(Map<String, dynamic> state)? _onAudioEngineState;

  SystemControlsService._internal() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  MethodChannel get channel => _channel;

  void setMusicMediaActionHandler(void Function(String action)? handler) {
    _musicMediaActionHandler = handler;
  }

  void setAudioLibraryChangedHandler(VoidCallback? handler) {
    _onAudioLibraryChanged = handler;
  }

  void setVideoLibraryChangedHandler(VoidCallback? handler) {
    _onVideoLibraryChanged = handler;
  }

  void setAudioEngineStateHandler(void Function(Map<String, dynamic> state)? handler) {
    _onAudioEngineState = handler;
  }

  void setVideoHandlers({
    void Function(bool isPip)? onPipModeChanged,
    void Function(String action)? onPipAction,
    VoidCallback? onPlayerBackgrounded,
    void Function(String action)? onMediaAction,
  }) {
    _onPipModeChanged = onPipModeChanged;
    _onPipAction = onPipAction;
    _onPlayerBackgrounded = onPlayerBackgrounded;
    _videoMediaActionHandler = onMediaAction;
  }

  void clearVideoHandlers() {
    _onPipModeChanged = null;
    _onPipAction = null;
    _onPlayerBackgrounded = null;
    _videoMediaActionHandler = null;
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onPipModeChanged':
        final isPip = call.arguments as bool? ?? false;
        _onPipModeChanged?.call(isPip);
        break;
      case 'onPipAction':
        final action = call.arguments as String? ?? '';
        _onPipAction?.call(action);
        break;
      case 'onPlayerBackgrounded':
        _onPlayerBackgrounded?.call();
        break;
      case 'onMediaAction':
        final action = call.arguments as String? ?? '';
        if (_videoMediaActionHandler != null) {
          _videoMediaActionHandler?.call(action);
        } else {
          _musicMediaActionHandler?.call(action);
        }
        break;
      case 'onAudioLibraryChanged':
        _onAudioLibraryChanged?.call();
        break;
      case 'onVideoLibraryChanged':
        _onVideoLibraryChanged?.call();
        break;
      case 'onAudioEngineState':
        if (call.arguments is Map) {
          _onAudioEngineState?.call(Map<String, dynamic>.from(call.arguments as Map));
        }
        break;
    }
  }

  Future<List<Map<String, dynamic>>> queryAllDeviceAudio() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('queryAllDeviceAudio');
      if (raw == null) return [];
      final List<Map<String, dynamic>> parsed = [];
      for (final item in raw) {
        if (item is Map) {
          parsed.add(Map<String, dynamic>.from(item));
        }
      }
      return parsed;
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, List<Map<String, dynamic>>>> querySpecialAudioCategories() async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>('querySpecialAudioCategories');
      if (raw == null) return {};
      final Map<String, List<Map<String, dynamic>>> result = {};
      raw.forEach((key, value) {
        if (key is String && value is List) {
          final parsedList = <Map<String, dynamic>>[];
          for (final entry in value) {
            if (entry is Map) {
              parsedList.add(Map<String, dynamic>.from(entry));
            }
          }
          result[key] = parsedList;
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> deleteMediaFiles({
    required List<String> paths,
    String mediaType = 'auto',
  }) async {
    if (paths.isEmpty) {
      return {
        'success': true,
        'deletedPaths': <String>[],
        'failedPaths': <String>[],
        'cancelled': false,
      };
    }
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'deleteMediaFiles',
        {
          'paths': paths,
          'mediaType': mediaType,
        },
      );
      if (raw == null) {
        return {
          'success': false,
          'deletedPaths': <String>[],
          'failedPaths': paths,
          'cancelled': false,
        };
      }
      return Map<String, dynamic>.from(raw);
    } catch (e) {
      return {
        'success': false,
        'deletedPaths': <String>[],
        'failedPaths': paths,
        'cancelled': false,
        'error': e.toString(),
      };
    }
  }

  Future<bool> audioEnginePlay(String path) async {
    try {
      return await _channel.invokeMethod<bool>('audioEnginePlay', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> audioEnginePause() async {
    try {
      return await _channel.invokeMethod<bool>('audioEnginePause') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> audioEngineResume() async {
    try {
      return await _channel.invokeMethod<bool>('audioEngineResume') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> audioEngineStop() async {
    try {
      return await _channel.invokeMethod<bool>('audioEngineStop') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> audioEngineSeek(int positionMs) async {
    try {
      return await _channel.invokeMethod<bool>('audioEngineSeek', {'positionMs': positionMs}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> getEqualizerInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>('getEqualizerInfo');
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> setEqualizerEnabled(bool enabled) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setEqualizerEnabled',
        {'enabled': enabled},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> setEqualizerBandLevel(int bandIndex, int levelMb) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setEqualizerBandLevel',
        {'bandIndex': bandIndex, 'levelMb': levelMb},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> applyEqualizerPreset(String preset) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'applyEqualizerPreset',
        {'preset': preset},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> setBassBoostStrength(int strength) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setBassBoostStrength',
        {'strength': strength},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> setLoudnessGain(int gainMb) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setLoudnessGain',
        {'gainMb': gainMb},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> setVirtualizerStrength(int strength) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setVirtualizerStrength',
        {'strength': strength},
      );
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> resetEqualizer() async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>('resetEqualizer');
      if (raw == null) return {'supported': false};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return {'supported': false};
    }
  }

  Future<Map<String, dynamic>> saveMediaToGallery({
    required String sourcePath,
    required String fileName,
    required bool isVideo,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'saveMediaToGallery',
        {
          'sourcePath': sourcePath,
          'fileName': fileName,
          'isVideo': isVideo,
        },
      );
      if (raw == null) return {'success': false};
      return Map<String, dynamic>.from(raw);
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> scanMediaFile(String path, {String? mimeType}) async {
    if (path.isEmpty) return false;
    try {
      final res = await _channel.invokeMethod<bool>(
        'scanMediaFile',
        {'path': path, 'mimeType': mimeType},
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, Map<String, dynamic>>> getVideosMediaInfo(List<String> paths) async {
    if (paths.isEmpty) return {};
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getVideosMediaInfo',
        {'paths': paths},
      );
      if (raw == null) return {};
      final Map<String, Map<String, dynamic>> parsed = {};
      raw.forEach((key, value) {
        if (key is String && value is Map) {
          parsed[key] = Map<String, dynamic>.from(value);
        }
      });
      return parsed;
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, Map<String, dynamic>>> getAudiosMediaInfo(List<String> paths) async {
    if (paths.isEmpty) return {};
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getAudiosMediaInfo',
        {'paths': paths},
      );
      if (raw == null) return {};
      final Map<String, Map<String, dynamic>> parsed = {};
      raw.forEach((key, value) {
        if (key is String && value is Map) {
          parsed[key] = Map<String, dynamic>.from(value);
        }
      });
      return parsed;
    } catch (_) {
      return {};
    }
  }

  Future<void> updateMediaNotification({
    required String title,
    required String subtitle,
    required String path,
    required String mediaType,
    required bool isPlaying,
    required int durationMs,
    required int positionMs,
  }) async {
    try {
      await _channel.invokeMethod('updateMediaNotification', {
        'title': title,
        'subtitle': subtitle,
        'path': path,
        'mediaType': mediaType,
        'isPlaying': isPlaying,
        'durationMs': durationMs,
        'positionMs': positionMs,
      });
    } catch (_) {}
  }

  Future<void> clearMediaNotification() async {
    try {
      await _channel.invokeMethod('clearMediaNotification');
    } catch (_) {}
  }
}
