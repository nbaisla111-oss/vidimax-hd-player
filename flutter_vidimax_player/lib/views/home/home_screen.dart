import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../controllers/video_controller.dart';
import '../../controllers/vault_controller.dart';
import '../../models/video_model.dart';
import '../../utils/app_theme.dart';
import '../../widgets/video_thumbnail_widget.dart';
import '../player/custom_video_player_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showFolders = false;
  bool _isSelectionMode = false;
  final Set<String> _selectedPaths = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _enterSelectionMode([VideoModel? initialVideo]) {
    setState(() {
      _showFolders = false;
      _isSelectionMode = true;
      if (initialVideo != null) {
        _selectedPaths.add(initialVideo.path);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPaths.clear();
    });
  }

  void _toggleSelection(VideoModel video) {
    setState(() {
      if (_selectedPaths.contains(video.path)) {
        _selectedPaths.remove(video.path);
        if (_selectedPaths.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedPaths.add(video.path);
      }
    });
  }

  void _toggleSelectAll(VideoController videoCtrl) {
    final visible = videoCtrl.videos;
    if (visible.isEmpty) return;
    setState(() {
      final allSelected = visible.every((v) => _selectedPaths.contains(v.path));
      if (allSelected) {
        _selectedPaths.clear();
      } else {
        _selectedPaths.addAll(visible.map((v) => v.path));
      }
    });
  }

  Future<void> _confirmAndDeleteVideos(
    VideoController videoCtrl,
    List<VideoModel> targets,
  ) async {
    if (targets.isEmpty) return;
    final count = targets.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(count == 1 ? 'Delete Video?' : 'Delete $count Videos?'),
        content: Text(
          count == 1
              ? 'Permanently delete "${targets.first.title}" (${targets.first.formattedSize}) from device storage and Gallery?'
              : 'Permanently delete $count selected videos from device storage and Gallery? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await videoCtrl.deleteVideos(targets);
    final deletedPaths = (result['deletedPaths'] as List<dynamic>?) ?? const [];
    final cancelled = result['cancelled'] as bool? ?? false;

    if (!mounted) return;
    setState(() {
      _selectedPaths.removeWhere((p) => deletedPaths.contains(p));
      if (_selectedPaths.isEmpty) {
        _isSelectionMode = false;
      }
    });

    if (deletedPaths.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deletedPaths.length == 1
                ? 'Video deleted permanently'
                : '${deletedPaths.length} videos deleted permanently',
          ),
        ),
      );
    } else if (cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deletion cancelled')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to delete selected video(s). Check storage permissions.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final videoCtrl = Provider.of<VideoController>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visibleVideos = videoCtrl.videos;
    final allSelected = visibleVideos.isNotEmpty &&
        visibleVideos.every((v) => _selectedPaths.contains(v.path));

    return Scaffold(
      appBar: _isSelectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: _exitSelectionMode,
                tooltip: 'Cancel Selection',
              ),
              title: Text(
                '${_selectedPaths.length} Selected',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              actions: [
                IconButton(
                  icon: Icon(
                    allSelected ? Icons.deselect_rounded : Icons.select_all_rounded,
                  ),
                  tooltip: allSelected ? 'Deselect All' : 'Select All',
                  onPressed: () => _toggleSelectAll(videoCtrl),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                  tooltip: 'Delete Selected',
                  onPressed: _selectedPaths.isEmpty
                      ? null
                      : () {
                          final targets = visibleVideos
                              .where((v) => _selectedPaths.contains(v.path))
                              .toList();
                          _confirmAndDeleteVideos(videoCtrl, targets);
                        },
                ),
              ],
            )
          : AppBar(
              title: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(
                      'assets/images/app_icon.png',
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    videoCtrl.selectedFolder ?? 'Rox Player',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                  ),
                ],
              ),
              actions: [
                if (videoCtrl.selectedFolder != null)
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => videoCtrl.selectFolder(null),
                    tooltip: 'Clear folder filter',
                  ),
                IconButton(
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () => _enterSelectionMode(),
                  tooltip: 'Select Multiple',
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => videoCtrl.loadVideos(),
                  tooltip: 'Rescan storage',
                ),
                PopupMenuButton<VideoSortMode>(
                  icon: const Icon(Icons.sort_rounded),
                  tooltip: 'Sort by',
                  onSelected: (mode) => videoCtrl.setSortMode(mode),
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: VideoSortMode.dateDesc,
                      child: Text('Date (Newest First)'),
                    ),
                    const PopupMenuItem(
                      value: VideoSortMode.nameAsc,
                      child: Text('Name (A to Z)'),
                    ),
                    const PopupMenuItem(
                      value: VideoSortMode.sizeDesc,
                      child: Text('Size (Largest First)'),
                    ),
                    const PopupMenuItem(
                      value: VideoSortMode.durationDesc,
                      child: Text('Duration (Longest First)'),
                    ),
                  ],
                ),
              ],
            ),
      body: Column(
        children: [
          // Search Bar & Filter Toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
                    ),
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (q) => videoCtrl.setSearchQuery(q),
                    style: TextStyle(
                      color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search offline videos...',
                      hintStyle: TextStyle(
                        color: isDark ? AppTheme.textMutedDark : AppTheme.textSecondaryLight,
                        fontSize: 14,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: isDark ? AppTheme.textMutedDark : AppTheme.textSecondaryLight,
                        size: 20,
                      ),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                videoCtrl.setSearchQuery('');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Toggle All Videos vs Folders
                Row(
                  children: [
                    _buildFilterChip(
                      label: 'All Videos (${videoCtrl.videos.length})',
                      isSelected: !_showFolders,
                      onTap: () {
                        setState(() => _showFolders = false);
                        videoCtrl.selectFolder(null);
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      label: 'Folders (${videoCtrl.folders.length})',
                      isSelected: _showFolders,
                      onTap: () {
                        if (_isSelectionMode) {
                          _exitSelectionMode();
                        }
                        setState(() => _showFolders = true);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Content Area
          Expanded(
            child: videoCtrl.isLoading
                ? Center(child: CircularProgressIndicator(color: AppTheme.accent(context)))
                : _showFolders && videoCtrl.selectedFolder == null
                    ? _buildFoldersGrid(videoCtrl)
                    : _buildVideosList(videoCtrl),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.accent(context) : AppTheme.card(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppTheme.accent(context) : AppTheme.border(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isSelected ? AppTheme.onAccent(context) : AppTheme.textSecondary(context),
          ),
        ),
      ),
    );
  }

  Widget _buildFoldersGrid(VideoController videoCtrl) {
    if (videoCtrl.folders.isEmpty) {
      return Center(
        child: Text(
          'No folders with videos found',
          style: TextStyle(color: AppTheme.textSecondary(context)),
        ),
      );
    }

    final folderList = videoCtrl.folders.values.toList();
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 1.15,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: folderList.length,
      itemBuilder: (context, index) {
        final folder = folderList[index];
        return InkWell(
          onTap: () {
            setState(() => _showFolders = false);
            videoCtrl.selectFolder(folder.name);
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.card(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accent(context).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.folder_rounded,
                    color: AppTheme.accent(context),
                    size: 28,
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${folder.count} videos · ${folder.formattedTotalSize}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textMuted(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVideosList(VideoController videoCtrl) {
    if (videoCtrl.videos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.video_library_outlined, size: 64, color: AppTheme.textMuted(context)),
            const SizedBox(height: 16),
            Text(
              'No videos found',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.textPrimary(context)),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap refresh to scan storage or check folder permissions',
              style: TextStyle(fontSize: 12, color: AppTheme.textMuted(context)),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: videoCtrl.videos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final video = videoCtrl.videos[index];
        return _buildVideoCard(video, videoCtrl, index);
      },
    );
  }

  Widget _buildVideoCard(VideoModel video, VideoController videoCtrl, int index) {
    final isSelected = _isSelectionMode && _selectedPaths.contains(video.path);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onLongPress: () => _enterSelectionMode(video),
      onTap: () {
        if (_isSelectionMode) {
          _toggleSelection(video);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CustomVideoPlayerScreen(
              video: video,
              playlist: videoCtrl.videos,
              initialIndex: index,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.redAccent.withOpacity(isDark ? 0.16 : 0.08)
              : AppTheme.card(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.redAccent : AppTheme.border(context),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            if (_isSelectionMode)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Checkbox(
                  value: isSelected,
                  activeColor: Colors.redAccent,
                  onChanged: (_) => _toggleSelection(video),
                ),
              ),
            // Thumbnail preview with duration badge
            Stack(
              children: [
                VideoThumbnailWidget(
                  videoPath: video.path,
                  width: 110,
                  height: 72,
                  borderRadius: BorderRadius.circular(10),
                ),
                Positioned(
                  bottom: 4,
                  right: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      video.formattedDuration,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            // Info Column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${video.formattedSize} · ${video.folderName} · ${video.resolution}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.textMuted(context),
                    ),
                  ),
                ],
              ),
            ),
            // Context Action Menu
            if (!_isSelectionMode)
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: AppTheme.textMuted(context), size: 20),
                color: AppTheme.surface(context),
                onSelected: (action) async {
                  if (action == 'play') {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CustomVideoPlayerScreen(
                          video: video,
                          playlist: videoCtrl.videos,
                          initialIndex: index,
                        ),
                      ),
                    );
                  } else if (action == 'vault') {
                    final vaultCtrl = Provider.of<VaultController>(context, listen: false);
                    if (vaultCtrl.isUnlocked) {
                      vaultCtrl.hideVideo(video);
                      videoCtrl.removeVideoLocally(video.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Video securely moved to Secret Vault')),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please unlock Secret Vault first in Tools > Secret Vault')),
                      );
                    }
                  } else if (action == 'info') {
                    _showVideoInfoDialog(video);
                  } else if (action == 'delete') {
                    await _confirmAndDeleteVideos(videoCtrl, [video]);
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'play',
                    child: Row(
                      children: [
                        Icon(Icons.play_arrow_rounded, size: 18, color: AppTheme.textPrimary(ctx)),
                        const SizedBox(width: 8),
                        Text('Play Video', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'vault',
                    child: Row(
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: AppTheme.accent(ctx)),
                        const SizedBox(width: 8),
                        Text('Move to Secret Vault', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'info',
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, size: 18, color: AppTheme.textPrimary(ctx)),
                        const SizedBox(width: 8),
                        Text('Video Properties', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                        SizedBox(width: 8),
                        Text(
                          'Delete Video',
                          style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  void _showVideoInfoDialog(VideoModel video) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Video Properties'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoRow('Title', video.title),
            const SizedBox(height: 8),
            _buildInfoRow('Folder', video.folderName),
            const SizedBox(height: 8),
            _buildInfoRow('Size', video.formattedSize),
            const SizedBox(height: 8),
            _buildInfoRow('Duration', video.formattedDuration),
            const SizedBox(height: 8),
            _buildInfoRow('Resolution', video.resolution),
            const SizedBox(height: 8),
            _buildInfoRow('Path', video.path),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 78,
          child: Text(
            '$label:',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: AppTheme.textSecondary(context),
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.textPrimary(context),
            ),
          ),
        ),
      ],
    );
  }
}
