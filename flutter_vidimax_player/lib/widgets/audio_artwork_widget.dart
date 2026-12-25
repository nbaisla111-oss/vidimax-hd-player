import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../utils/app_theme.dart';

class AudioArtworkWidget extends StatefulWidget {
  final String audioPath;
  final double size;
  final BorderRadius? borderRadius;
  final bool isCircle;
  final bool isCurrent;
  final bool isPlaying;

  const AudioArtworkWidget({
    super.key,
    required this.audioPath,
    this.size = 44,
    this.borderRadius,
    this.isCircle = false,
    this.isCurrent = false,
    this.isPlaying = false,
  });

  static const int _maxCacheEntries = 150;
  static const int _maxConcurrentLoads = 2;
  static final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  static final Set<String> _noArtCache = {};
  static final Map<String, Future<Uint8List?>> _pendingFutures = {};
  static final Queue<Completer<void>> _waiters = Queue();
  static int _activeLoads = 0;
  static const MethodChannel _channel = MethodChannel('com.rox.player/system_controls');

  static Uint8List? _getCached(String path) {
    final hit = _cache.remove(path);
    if (hit != null) {
      _cache[path] = hit;
    }
    return hit;
  }

  static void _putCached(String path, Uint8List bytes) {
    _cache.remove(path);
    _cache[path] = bytes;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Future<void> _acquireSlot() async {
    if (_activeLoads < _maxConcurrentLoads) {
      _activeLoads++;
      return;
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    await completer.future;
  }

  static void _releaseSlot() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeFirst();
      next.complete();
    } else {
      _activeLoads = (_activeLoads - 1).clamp(0, _maxConcurrentLoads);
    }
  }

  static void clearCache() {
    _cache.clear();
    _noArtCache.clear();
  }

  @override
  State<AudioArtworkWidget> createState() => _AudioArtworkWidgetState();
}

class _AudioArtworkWidgetState extends State<AudioArtworkWidget> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _loadArtwork();
  }

  @override
  void didUpdateWidget(covariant AudioArtworkWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.audioPath != widget.audioPath) {
      _bytes = AudioArtworkWidget._getCached(widget.audioPath);
      _loadArtwork();
    }
  }

  Future<void> _loadArtwork() async {
    final path = widget.audioPath;
    if (path.isEmpty || path.startsWith('http://') || path.startsWith('https://')) {
      return;
    }

    final cached = AudioArtworkWidget._getCached(path);
    if (cached != null) {
      if (mounted) {
        setState(() => _bytes = cached);
      }
      return;
    }

    if (AudioArtworkWidget._noArtCache.contains(path)) {
      return;
    }

    final future = AudioArtworkWidget._pendingFutures.putIfAbsent(
      path,
      () async {
        await AudioArtworkWidget._acquireSlot();
        try {
          return await AudioArtworkWidget._channel.invokeMethod<Uint8List>(
            'getAudioArtwork',
            {'path': path},
          );
        } catch (_) {
          return null;
        } finally {
          AudioArtworkWidget._releaseSlot();
        }
      },
    );

    try {
      final data = await future;
      if (data != null && data.isNotEmpty) {
        AudioArtworkWidget._putCached(path, data);
        if (mounted && widget.audioPath == path) {
          setState(() => _bytes = data);
        }
      } else {
        AudioArtworkWidget._noArtCache.add(path);
      }
    } finally {
      AudioArtworkWidget._pendingFutures.remove(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final radius = widget.borderRadius ?? BorderRadius.circular(10);
    final decodeDim = (widget.size * 2.5).round().clamp(96, 512);

    Widget inner;
    if (_bytes != null) {
      inner = Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            _bytes!,
            width: widget.size,
            height: widget.size,
            cacheWidth: decodeDim,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _buildFallback(context, isDark),
          ),
          if (widget.isCurrent)
            Container(
              color: Colors.black.withOpacity(0.45),
              child: Center(
                child: Icon(
                  widget.isPlaying ? Icons.equalizer_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: (widget.size * 0.5).clamp(18.0, 44.0),
                ),
              ),
            ),
        ],
      );
    } else {
      inner = _buildFallback(context, isDark);
    }

    if (widget.isCircle) {
      return ClipOval(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: inner,
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: inner,
      ),
    );
  }

  Widget _buildFallback(BuildContext context, bool isDark) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.isCurrent
            ? AppTheme.accent(context)
            : (isDark ? const Color(0xFF232732) : const Color(0xFFE2E8F0)),
      ),
      child: Icon(
        widget.isCurrent
            ? (widget.isPlaying ? Icons.equalizer_rounded : Icons.play_arrow_rounded)
            : Icons.music_note_rounded,
        color: widget.isCurrent ? AppTheme.onAccent(context) : AppTheme.textPrimary(context),
        size: (widget.size * 0.54).clamp(18.0, 54.0),
      ),
    );
  }
}
