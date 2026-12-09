import 'dart:async';
import 'package:flutter/material.dart';
import '../models/video_model.dart';
import '../models/folder_model.dart';
import '../services/video_scanner_service.dart';
import '../services/permission_service.dart';
import '../services/system_controls_service.dart';

enum VideoSortMode { dateDesc, dateAsc, nameAsc, sizeDesc, durationDesc }

class VideoController extends ChangeNotifier {
  final VideoScannerService _scanner = VideoScannerService();
  final PermissionService _permissions = PermissionService();

  List<VideoModel> _allVideos = [];
  Map<String, FolderModel> _folders = {};
  List<VideoModel> _filteredVideos = [];
  String _searchQuery = '';
  VideoSortMode _sortMode = VideoSortMode.dateDesc;
  bool _isLoading = false;
  bool _hasPermission = false;
  String? _selectedFolder;
  bool _isInitialized = false; // ताकि बार-बार फालतू री-स्कैन न हो
  StreamSubscription<void>? _permissionSub;

  List<VideoModel> get videos => _filteredVideos;
  Map<String, FolderModel> get folders => _folders;
  bool get isLoading => _isLoading;
  bool get hasPermission => _hasPermission;
  String? get selectedFolder => _selectedFolder;
  String get searchQuery => _searchQuery;
  VideoSortMode get sortMode => _sortMode;

  Future<void> init() async {
    SystemControlsService().setVideoLibraryChangedHandler(() {
      if (_hasPermission) {
        loadVideos(silentBackground: true);
      }
    });
    _permissionSub = PermissionService().onPermissionsUpdated.listen((_) async {
      final granted = await _permissions.hasStoragePermission();
      if (granted && !_hasPermission) {
        _hasPermission = true;
        await loadVideos(silentBackground: _allVideos.isNotEmpty);
      }
    });

    // 1. सबसे पहले कैश्ड वीडियो तुरंत लोड करो (0ms Instant App Open - नो लोडिंग स्पिनर)
    final cached = await _scanner.getCachedVideos();
    if (cached.isNotEmpty) {
      _allVideos = cached;
      _folders = _scanner.groupVideosByFolder(_allVideos);
      _applyFilterAndSort();
      _isInitialized = true;
      notifyListeners();
    }

    // 2. परमिशन चेक करो
    _hasPermission = await _permissions.hasStoragePermission();
    if (!_hasPermission) {
      _hasPermission = await _permissions.requestStoragePermissions();
      notifyListeners();
    }

    if (_hasPermission) {
      // अगर पहले से कैश्ड वीडियो दिख रहे हैं, तो बैकग्राउंड में शांत स्कैन करो (कोई रुकावट नहीं)
      await loadVideos(silentBackground: cached.isNotEmpty);
    }
  }

  Future<void> loadVideos({bool forceRefresh = false, bool silentBackground = false}) async {
    // अगर बिल्कुल खाली है और बैकग्राउंड नहीं है, तो लोडिंग इंडिकेटर दिखाओ
    if (_allVideos.isEmpty && !silentBackground) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      // डिवाइस से तेज़ लक्षित स्कैन
      final scanned = await _scanner.scanDeviceVideos();
      if (scanned.isNotEmpty || _allVideos.isEmpty) {
        _allVideos = scanned;
        _folders = _scanner.groupVideosByFolder(_allVideos);
        _applyFilterAndSort();
      }
      _isInitialized = true;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // नई वीडियो या फ्रेश लिस्ट लाने के लिए यूजर के लिए रिफ्रेश फंक्शन
  Future<void> refreshVideos() async {
    await loadVideos(forceRefresh: true);
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _applyFilterAndSort();
    notifyListeners();
  }

  void selectFolder(String? folderName) {
    _selectedFolder = folderName;
    _applyFilterAndSort();
    notifyListeners();
  }

  void setSortMode(VideoSortMode mode) {
    _sortMode = mode;
    _applyFilterAndSort();
    notifyListeners();
  }

  void _applyFilterAndSort() {
    List<VideoModel> list = List.from(_allVideos);

    if (_selectedFolder != null) {
      list = list.where((v) => v.folderName == _selectedFolder).toList();
    }

    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list.where((v) => v.title.toLowerCase().contains(q) || v.folderName.toLowerCase().contains(q)).toList();
    }

    switch (_sortMode) {
      case VideoSortMode.dateDesc:
        list.sort((a, b) => b.dateModified.compareTo(a.dateModified));
        break;
      case VideoSortMode.dateAsc:
        list.sort((a, b) => a.dateModified.compareTo(b.dateModified));
        break;
      case VideoSortMode.nameAsc:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case VideoSortMode.sizeDesc:
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case VideoSortMode.durationDesc:
        list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
        break;
    }

    _filteredVideos = list;
  }

  void removeVideoLocally(String id) {
    _allVideos.removeWhere((v) => v.id == id);
    _folders = _scanner.groupVideosByFolder(_allVideos);
    _applyFilterAndSort();
    _scanner.updateVideosCache(_allVideos);
    notifyListeners();
  }

  Future<Map<String, dynamic>> deleteVideos(List<VideoModel> targets) async {
    if (targets.isEmpty) {
      return {
        'success': true,
        'deletedPaths': <String>[],
        'failedPaths': <String>[],
        'cancelled': false,
      };
    }

    final result = await SystemControlsService().deleteMediaFiles(
      paths: targets.map((v) => v.path).toList(),
      mediaType: 'video',
    );

    final deletedSet = ((result['deletedPaths'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .toSet();

    if (deletedSet.isNotEmpty) {
      _allVideos.removeWhere((v) => deletedSet.contains(v.path));
      _folders = _scanner.groupVideosByFolder(_allVideos);
      if (_selectedFolder != null && !_folders.containsKey(_selectedFolder)) {
        _selectedFolder = null;
      }
      _applyFilterAndSort();
      await _scanner.updateVideosCache(_allVideos);
      notifyListeners();
    }

    return result;
  }

  @override
  void dispose() {
    _permissionSub?.cancel();
    SystemControlsService().setVideoLibraryChangedHandler(null);
    super.dispose();
  }
}
