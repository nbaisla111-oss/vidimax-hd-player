import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import '../utils/app_theme.dart';

class _ThumbJob {
  final String path;
  final Completer<Uint8List?> completer;
  _ThumbJob(this.path, this.completer);
}

class VideoThumbnailWidget extends StatefulWidget {
  final String videoPath;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final BoxFit fit;

  const VideoThumbnailWidget({
    super.key,
    required this.videoPath,
    this.width,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
  });

  // Bounded LRU cache (prevents unbounded RAM growth & GC pauses on mid-range devices)
  static const int _maxCacheEntries = 120;
  static const int _maxConcurrentDecodes = 2;
  static final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  static final Set<String> _failedCache = {};
  static final Map<String, Future<Uint8List?>> _pendingFutures = {};
  static final Queue<_ThumbJob> _queue = Queue();
  static int _activeDecodes = 0;

  static Uint8List? _getCached(String path) {
    final hit = _cache.remove(path);
    if (hit != null) {
      // Promote to most-recently-used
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

  static void _drainQueue() {
    while (_activeDecodes < _maxConcurrentDecodes && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _activeDecodes++;
      VideoThumbnail.thumbnailData(
        video: job.path,
        imageFormat: ImageFormat.JPEG,
        maxHeight: 280,
        quality: 80,
      ).then((data) {
        if (!job.completer.isCompleted) job.completer.complete(data);
      }).catchError((_) {
        if (!job.completer.isCompleted) job.completer.complete(null);
      }).whenComplete(() {
        _activeDecodes--;
        _drainQueue();
      });
    }
  }

  static Future<Uint8List?> _enqueueDecode(String path) {
    return _pendingFutures.putIfAbsent(path, () async {
      final completer = Completer<Uint8List?>();
      _queue.add(_ThumbJob(path, completer));
      _drainQueue();
      try {
        return await completer.future;
      } finally {
        _pendingFutures.remove(path);
      }
    });
  }

  static void clearCache() {
    _cache.clear();
    _failedCache.clear();
  }

  @override
  State<VideoThumbnailWidget> createState() => _VideoThumbnailWidgetState();
}

class _VideoThumbnailWidgetState extends State<VideoThumbnailWidget> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
  }

  @override
  void didUpdateWidget(covariant VideoThumbnailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath) {
      _bytes = VideoThumbnailWidget._getCached(widget.videoPath);
      _loadThumbnail();
    }
  }

  Future<void> _loadThumbnail() async {
    final path = widget.videoPath;
    if (path.isEmpty) return;

    final cached = VideoThumbnailWidget._getCached(path);
    if (cached != null) {
      if (mounted) {
        setState(() => _bytes = cached);
      }
      return;
    }

    if (VideoThumbnailWidget._failedCache.contains(path)) return;

    final data = await VideoThumbnailWidget._enqueueDecode(path);
    if (data != null && data.isNotEmpty) {
      VideoThumbnailWidget._putCached(path, data);
      if (mounted && widget.videoPath == path) {
        setState(() => _bytes = data);
      }
    } else {
      VideoThumbnailWidget._failedCache.add(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.circular(10);

    Widget content;
    if (_bytes != null) {
      final decodeW = widget.width != null ? (widget.width! * 2.5).round().clamp(120, 480) : 320;
      content = Image.memory(
        _bytes!,
        width: widget.width,
        height: widget.height,
        cacheWidth: decodeW,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildPlaceholder(),
      );
    } else {
      content = _buildPlaceholder();
    }

    return ClipRRect(
      borderRadius: radius,
      child: content,
    );
  }

  Widget _buildPlaceholder() {
    final isDark = AppTheme.isDark(context);
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1F222A), const Color(0xFF101218)]
              : [const Color(0xFFF1F5F9), const Color(0xFFE2E8F0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: AppTheme.border(context),
          width: 0.8,
        ),
      ),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withOpacity(0.14) : Colors.black.withOpacity(0.08),
            shape: BoxShape.circle,
            border: Border.all(
              color: isDark ? Colors.white30 : Colors.black26,
              width: 1,
            ),
          ),
          child: Icon(
            Icons.play_arrow_rounded,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
            size: 24,
          ),
        ),
      ),
    );
  }
}
