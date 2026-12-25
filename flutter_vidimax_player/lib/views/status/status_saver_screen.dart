import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../controllers/tools_controller.dart';
import '../../models/status_item_model.dart';
import '../../models/video_model.dart';
import '../../utils/app_theme.dart';
import '../../widgets/video_thumbnail_widget.dart';
import '../player/custom_video_player_screen.dart';

class StatusSaverScreen extends StatefulWidget {
  const StatusSaverScreen({super.key});

  @override
  State<StatusSaverScreen> createState() => _StatusSaverScreenState();
}

class _StatusSaverScreenState extends State<StatusSaverScreen> {
  bool _isSelectionMode = false;
  final Set<String> _selectedPaths = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<ToolsController>(context, listen: false).loadStatuses();
    });
  }

  void _enterSelectionMode([StatusItemModel? initialStatus]) {
    setState(() {
      _isSelectionMode = true;
      if (initialStatus != null) {
        _selectedPaths.add(initialStatus.path);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPaths.clear();
    });
  }

  void _toggleSelection(StatusItemModel status) {
    setState(() {
      if (_selectedPaths.contains(status.path)) {
        _selectedPaths.remove(status.path);
        if (_selectedPaths.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedPaths.add(status.path);
      }
    });
  }

  void _toggleSelectAll(ToolsController toolsCtrl) {
    final all = toolsCtrl.statuses;
    if (all.isEmpty) return;
    setState(() {
      final allSelected = all.every((s) => _selectedPaths.contains(s.path));
      if (allSelected) {
        _selectedPaths.clear();
      } else {
        _selectedPaths.addAll(all.map((s) => s.path));
      }
    });
  }

  Future<void> _confirmAndDeleteStatuses(
    ToolsController toolsCtrl,
    List<StatusItemModel> targets,
  ) async {
    if (targets.isEmpty) return;
    final count = targets.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(count == 1 ? 'Delete Media?' : 'Delete $count Items?'),
        content: Text(
          count == 1
              ? 'Permanently delete this ${targets.first.mediaType == StatusMediaType.video ? "video" : "photo"} from device storage?'
              : 'Permanently delete $count selected media files from device storage? This cannot be undone.',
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

    final result = await toolsCtrl.deleteStatuses(targets);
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
                ? 'Deleted successfully'
                : '${deletedPaths.length} items deleted',
          ),
        ),
      );
    } else if (cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deletion cancelled')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to delete selected item(s). Check All Files permission.')),
      );
    }
  }

  void _playStatusVideo(StatusItemModel status) {
    final videoModel = VideoModel(
      id: status.id,
      title: status.title,
      path: status.path,
      folderName: status.source == StatusAppSource.whatsappBusiness
          ? 'WA Business Status'
          : 'WhatsApp Status',
      durationMs: 30000,
      sizeBytes: status.size,
      dateModified: status.modifiedDate.millisecondsSinceEpoch,
      resolution: 'Status Video HD',
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomVideoPlayerScreen(video: videoModel),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final toolsCtrl = Provider.of<ToolsController>(context);
    final isDark = AppTheme.isDark(context);
    final allSelected = toolsCtrl.statuses.isNotEmpty &&
        toolsCtrl.statuses.every((s) => _selectedPaths.contains(s.path));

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
                  onPressed: () => _toggleSelectAll(toolsCtrl),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                  tooltip: 'Delete Selected',
                  onPressed: _selectedPaths.isEmpty
                      ? null
                      : () {
                          final targets = toolsCtrl.statuses
                              .where((s) => _selectedPaths.contains(s.path))
                              .toList();
                          _confirmAndDeleteStatuses(toolsCtrl, targets);
                        },
                ),
              ],
            )
          : AppBar(
              title: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF25D366), Color(0xFF059669)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const CustomPaint(
                      painter: _StatusBadgePainter(color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Status Saver',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                      Text(
                        'WhatsApp & WA Business Media',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.accentEmerald,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                if (toolsCtrl.statuses.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.checklist_rounded),
                    tooltip: 'Select Multiple',
                    onPressed: () => _enterSelectionMode(),
                  ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: AppTheme.accentEmerald),
                  tooltip: 'Refresh Statuses',
                  onPressed: () => toolsCtrl.loadStatuses(),
                ),
              ],
            ),
      body: Column(
        children: [
          // Clear Informative Header Card (No trademarked logo assets)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [const Color(0xFF064E3B).withOpacity(0.55), const Color(0xFF121215)]
                    : [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.accentEmerald.withOpacity(0.45)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accentEmerald,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.downloading_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Save Photo & Video Statuses',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'View any WhatsApp / WA Business status once, then tap here to watch or save in HD.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary(context),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Source Filter: WhatsApp vs WhatsApp Business
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Row(
              children: [
                _buildSourceChip(
                  label: 'WhatsApp',
                  isSelected: toolsCtrl.selectedSource == StatusAppSource.whatsapp,
                  onTap: () {
                    if (_isSelectionMode) _exitSelectionMode();
                    toolsCtrl.setSelectedStatusSource(StatusAppSource.whatsapp);
                  },
                ),
                const SizedBox(width: 10),
                _buildSourceChip(
                  label: 'WA Business',
                  isSelected: toolsCtrl.selectedSource == StatusAppSource.whatsappBusiness,
                  onTap: () {
                    if (_isSelectionMode) _exitSelectionMode();
                    toolsCtrl.setSelectedStatusSource(StatusAppSource.whatsappBusiness);
                  },
                ),
                const Spacer(),
                Text(
                  '${toolsCtrl.statuses.length} found',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textMuted(context),
                  ),
                ),
              ],
            ),
          ),

          // Storage Permission Warning Banner (if Android 11+ manage permission is missing)
          if (!toolsCtrl.hasManagePermission)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppTheme.accent(context).withOpacity(isDark ? 0.14 : 0.08),
                    const Color(0xFFF59E0B).withOpacity(isDark ? 0.16 : 0.12),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_open_rounded, color: Color(0xFFF59E0B), size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Storage Permission Required',
                          style: TextStyle(
                            color: AppTheme.textPrimary(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Allow All Files Access to view cached WhatsApp status files',
                          style: TextStyle(
                            color: AppTheme.textSecondary(context),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => toolsCtrl.requestManagePermissionAndReload(),
                    child: const Text('Allow', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ],
              ),
            ),

          Expanded(
            child: toolsCtrl.isLoadingStatuses
                ? const Center(child: CircularProgressIndicator(color: AppTheme.accentEmerald))
                : toolsCtrl.statuses.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: AppTheme.accentEmerald.withOpacity(0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: CustomPaint(
                                    painter: _StatusBadgePainter(color: AppTheme.accentEmerald),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'No Statuses Found Yet',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.textPrimary(context),
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '1. Open WhatsApp & view your contacts\' statuses\n2. Statuses are cached automatically on your phone\n3. Return here and tap "Refresh"',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.textSecondary(context),
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 20),
                              if (!toolsCtrl.hasManagePermission)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.security_update_good_rounded, size: 18),
                                    label: const Text('Grant Storage Permission', style: TextStyle(fontWeight: FontWeight.bold)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.accent(context),
                                      foregroundColor: AppTheme.onAccent(context),
                                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    ),
                                    onPressed: () => toolsCtrl.requestManagePermissionAndReload(),
                                  ),
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('Refresh Statuses', style: TextStyle(fontWeight: FontWeight.w700)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.accentEmerald,
                                  side: const BorderSide(color: AppTheme.accentEmerald, width: 1.5),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: () => toolsCtrl.loadStatuses(),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        color: AppTheme.accentEmerald,
                        onRefresh: () => toolsCtrl.loadStatuses(),
                        child: GridView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 0.82,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                          itemCount: toolsCtrl.statuses.length,
                          itemBuilder: (context, index) {
                            final status = toolsCtrl.statuses[index];
                            return _buildStatusItemCard(status, toolsCtrl);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.accentEmerald : AppTheme.card(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppTheme.accentEmerald : AppTheme.border(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : AppTheme.textSecondary(context),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusItemCard(StatusItemModel status, ToolsController toolsCtrl) {
    final isVideo = status.mediaType == StatusMediaType.video;
    final isSelected = _isSelectionMode && _selectedPaths.contains(status.path);

    return GestureDetector(
      onLongPress: () => _enterSelectionMode(status),
      onTap: () {
        if (_isSelectionMode) {
          _toggleSelection(status);
          return;
        }
        if (isVideo) {
          _playStatusVideo(status);
        } else {
          _showStatusPreviewDialog(status, toolsCtrl);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.redAccent : AppTheme.border(context),
            width: isSelected ? 2.2 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (isVideo)
              VideoThumbnailWidget(
                videoPath: status.path,
                fit: BoxFit.cover,
              )
            else
              Image.file(
                File(status.path),
                cacheWidth: 420,
                gaplessPlayback: true,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: AppTheme.surface(context),
                  child: Center(
                    child: Icon(Icons.broken_image_rounded, color: AppTheme.textMuted(context), size: 36),
                  ),
                ),
              ),

            if (isVideo)
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.6),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white30, width: 1.5),
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                ),
              ),

            if (isVideo)
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.videocam_rounded, color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text('VIDEO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),

            // Selection badge OR Delete shortcut at top-right
            if (_isSelectionMode)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.redAccent : Colors.black.withOpacity(0.6),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Icon(
                    isSelected ? Icons.check_rounded : Icons.circle_outlined,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              )
            else
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: () => _confirmAndDeleteStatuses(toolsCtrl, [status]),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.65),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ),

            if (!_isSelectionMode)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.transparent, Colors.black.withOpacity(0.88)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        iconSize: 20,
                        icon: Icon(
                          status.isSaved ? Icons.check_circle_rounded : Icons.file_download_rounded,
                          color: status.isSaved ? AppTheme.accentEmerald : Colors.white,
                        ),
                        tooltip: status.isSaved ? 'Saved to Gallery' : 'Save Status',
                        onPressed: () async {
                          await toolsCtrl.saveStatus(status);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Saved to Gallery!'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                      ),
                      IconButton(
                        iconSize: 20,
                        icon: const Icon(Icons.share_rounded, color: Colors.white),
                        tooltip: 'Share',
                        onPressed: () => toolsCtrl.shareStatus(status),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showStatusPreviewDialog(StatusItemModel status, ToolsController toolsCtrl) {
    final isVideo = status.mediaType == StatusMediaType.video;

    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  color: Colors.black,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.7,
                    maxWidth: double.infinity,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (isVideo)
                        AspectRatio(
                          aspectRatio: 9 / 16,
                          child: VideoThumbnailWidget(
                            videoPath: status.path,
                            fit: BoxFit.contain,
                          ),
                        )
                      else
                        Image.file(
                          File(status.path),
                          fit: BoxFit.contain,
                        ),
                      if (isVideo)
                        GestureDetector(
                          onTap: () {
                            Navigator.pop(ctx);
                            _playStatusVideo(status);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.92),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 40),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (isVideo)
                    ElevatedButton.icon(
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text('Play Video'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.accent(context),
                        foregroundColor: AppTheme.onAccent(context),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _playStatusVideo(status);
                      },
                    ),
                  ElevatedButton.icon(
                    icon: Icon(
                      status.isSaved ? Icons.check_circle_rounded : Icons.download_rounded,
                      size: 20,
                    ),
                    label: Text(status.isSaved ? 'Saved' : 'Save to Gallery'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accentEmerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () async {
                      await toolsCtrl.saveStatus(status);
                      if (mounted) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Saved to Gallery!')),
                        );
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.share_rounded, size: 20),
                    label: const Text('Share'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.black54,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      toolsCtrl.shareStatus(status);
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                    label: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      backgroundColor: Colors.black54,
                      side: const BorderSide(color: Colors.redAccent),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmAndDeleteStatuses(toolsCtrl, [status]);
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatusBadgePainter extends CustomPainter {
  final Color color;
  const _StatusBadgePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 1.5;

    final ringPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width >= 36 ? 3.2 : 2.2
      ..strokeCap = StrokeCap.round;

    const segments = 3;
    const gapRadians = 0.42;
    final sweep = (2 * math.pi - (segments * gapRadians)) / segments;
    final rect = Rect.fromCircle(center: center, radius: radius);

    for (int i = 0; i < segments; i++) {
      final start = -math.pi / 2 + i * (sweep + gapRadians);
      canvas.drawArc(rect, start, sweep, false, ringPaint);
    }

    final scale = size.width / 24.0;
    final arrowPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * scale.clamp(0.9, 1.5)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawLine(
      Offset(center.dx, center.dy - 4.2 * scale),
      Offset(center.dx, center.dy + 3.4 * scale),
      arrowPaint,
    );
    final head = Path()
      ..moveTo(center.dx - 3.6 * scale, center.dy + 0.2 * scale)
      ..lineTo(center.dx, center.dy + 4.0 * scale)
      ..lineTo(center.dx + 3.6 * scale, center.dy + 0.2 * scale);
    canvas.drawPath(head, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _StatusBadgePainter oldDelegate) => oldDelegate.color != color;
}
