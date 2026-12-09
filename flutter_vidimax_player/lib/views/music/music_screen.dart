import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../controllers/music_controller.dart';
import '../../controllers/vault_controller.dart';
import '../../models/music_model.dart';
import '../../utils/app_theme.dart';
import '../../widgets/audio_artwork_widget.dart';
import 'mini_music_player.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  bool _isSelectionMode = false;
  final Set<String> _selectedPaths = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<MusicModel> _activeSelectableList(MusicController musicCtrl) {
    if (_tabController.index == 2) {
      return musicCtrl.favoriteSongs.where((s) => !s.path.startsWith('http')).toList();
    }
    return musicCtrl.songs.where((s) => !s.path.startsWith('http')).toList();
  }

  void _enterSelectionMode([MusicModel? initialSong]) {
    setState(() {
      _isSelectionMode = true;
      if (initialSong != null && !initialSong.path.startsWith('http')) {
        _selectedPaths.add(initialSong.path);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPaths.clear();
    });
  }

  void _toggleSelection(MusicModel song) {
    if (song.path.startsWith('http')) return;
    setState(() {
      if (_selectedPaths.contains(song.path)) {
        _selectedPaths.remove(song.path);
        if (_selectedPaths.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedPaths.add(song.path);
      }
    });
  }

  void _toggleSelectAll(MusicController musicCtrl) {
    final candidates = _activeSelectableList(musicCtrl);
    if (candidates.isEmpty) return;
    setState(() {
      final allSelected = candidates.every((s) => _selectedPaths.contains(s.path));
      if (allSelected) {
        _selectedPaths.clear();
      } else {
        _selectedPaths.addAll(candidates.map((s) => s.path));
      }
    });
  }

  Future<void> _confirmAndDeleteSongs(
    BuildContext context,
    MusicController musicCtrl,
    List<MusicModel> targets,
  ) async {
    final localTargets = targets.where((s) => !s.path.startsWith('http')).toList();
    if (localTargets.isEmpty) return;

    final count = localTargets.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(count == 1 ? 'Delete Audio File?' : 'Delete $count Audio Files?'),
        content: Text(
          count == 1
              ? 'Permanently delete "${localTargets.first.title}" (${localTargets.first.formattedSize}) from device storage?'
              : 'Permanently delete $count selected audio files from device storage? This action cannot be undone.',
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

    final result = await musicCtrl.deleteSongs(localTargets);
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
                ? 'Audio deleted successfully'
                : '${deletedPaths.length} audio files deleted',
          ),
        ),
      );
    } else if (cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deletion cancelled')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete selected file(s). Check storage permission.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final musicCtrl = Provider.of<MusicController>(context);
    final selectable = _activeSelectableList(musicCtrl);
    final allSelected = selectable.isNotEmpty &&
        selectable.every((s) => _selectedPaths.contains(s.path));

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
                  onPressed: () => _toggleSelectAll(musicCtrl),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                  tooltip: 'Delete Selected',
                  onPressed: _selectedPaths.isEmpty
                      ? null
                      : () {
                          final targets = selectable
                              .where((s) => _selectedPaths.contains(s.path))
                              .toList();
                          _confirmAndDeleteSongs(context, musicCtrl, targets);
                        },
                ),
              ],
              bottom: TabBar(
                controller: _tabController,
                indicatorColor: AppTheme.accent(context),
                labelColor: AppTheme.accent(context),
                unselectedLabelColor: AppTheme.textMuted(context),
                tabs: [
                  Tab(text: 'Tracks (${musicCtrl.songs.length})'),
                  Tab(text: 'Folders (${musicCtrl.folders.length})'),
                  Tab(text: 'Favorites (${musicCtrl.favoriteSongs.length})'),
                ],
              ),
            )
          : AppBar(
              title: _showSearch
                  ? TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      style: TextStyle(color: AppTheme.textPrimary(context)),
                      decoration: InputDecoration(
                        hintText: 'Search songs, artists, folders...',
                        hintStyle: TextStyle(color: AppTheme.textMuted(context)),
                        border: InputBorder.none,
                        suffixIcon: IconButton(
                          icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
                          onPressed: () {
                            _searchCtrl.clear();
                            musicCtrl.setSearchQuery('');
                            setState(() => _showSearch = false);
                          },
                        ),
                      ),
                      onChanged: (val) => musicCtrl.setSearchQuery(val),
                    )
                  : Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppTheme.accent(context),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.music_note_rounded, color: AppTheme.onAccent(context), size: 20),
                        ),
                        const SizedBox(width: 12),
                        const Text(
                          'Music Player',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                        ),
                      ],
                    ),
              actions: [
                if (!_showSearch)
                  IconButton(
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => setState(() => _showSearch = true),
                    tooltip: 'Search Songs',
                  ),
                IconButton(
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () {
                    if (_tabController.index == 1) {
                      _tabController.animateTo(0);
                    }
                    _enterSelectionMode();
                  },
                  tooltip: 'Select Multiple',
                ),
                IconButton(
                  icon: const Icon(Icons.sort_rounded),
                  onPressed: () => _showSortModal(context, musicCtrl),
                  tooltip: 'Sort Options',
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => musicCtrl.scanMusic(),
                  tooltip: 'Rescan Storage',
                ),
              ],
              bottom: TabBar(
                controller: _tabController,
                indicatorColor: AppTheme.accent(context),
                labelColor: AppTheme.accent(context),
                unselectedLabelColor: AppTheme.textMuted(context),
                tabs: [
                  Tab(text: 'Tracks (${musicCtrl.songs.length})'),
                  Tab(text: 'Folders (${musicCtrl.folders.length})'),
                  Tab(text: 'Favorites (${musicCtrl.favoriteSongs.length})'),
                ],
              ),
            ),
      body: Column(
        children: [
          // Top Audio Category Switcher (All Music, WhatsApp Voice, WhatsApp Audio, Voice Recordings)
          _buildCategorySwitcher(musicCtrl),

          // Folder filter badge if active
          if (musicCtrl.selectedFolder != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppTheme.accent(context).withOpacity(0.1),
              child: Row(
                children: [
                  Icon(Icons.folder_open_rounded, size: 18, color: AppTheme.accent(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Folder: ${musicCtrl.selectedFolder}',
                      style: TextStyle(
                        color: AppTheme.textPrimary(context),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => musicCtrl.setSelectedFolder(null),
                    child: Icon(Icons.close_rounded, size: 18, color: AppTheme.textSecondary(context)),
                  ),
                ],
              ),
            ),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildTracksList(musicCtrl),
                _buildFoldersList(musicCtrl),
                _buildFavoritesList(musicCtrl),
              ],
            ),
          ),

          // Mini Player (Only shown if song is playing or loaded)
          const MiniMusicPlayer(),
        ],
      ),
    );
  }

  Widget _buildCategorySwitcher(MusicController musicCtrl) {
    final categories = [
      (
        category: AudioCategory.allMusic,
        label: 'All Music',
        icon: Icons.music_note_rounded,
      ),
      (
        category: AudioCategory.whatsappVoice,
        label: 'WhatsApp Voice',
        icon: Icons.record_voice_over_rounded,
      ),
      (
        category: AudioCategory.whatsappAudio,
        label: 'WhatsApp Audio',
        icon: Icons.graphic_eq_rounded,
      ),
      (
        category: AudioCategory.recordings,
        label: 'Voice Recordings',
        icon: Icons.mic_rounded,
      ),
    ];

    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        border: Border(
          bottom: BorderSide(color: AppTheme.border(context), width: 0.8),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, idx) {
          final item = categories[idx];
          final isSelected = musicCtrl.selectedCategory == item.category;
          final count = musicCtrl.categoryCount(item.category);

          return InkWell(
            onTap: () {
              if (_isSelectionMode) {
                _exitSelectionMode();
              }
              musicCtrl.setCategory(item.category);
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? AppTheme.accent(context) : AppTheme.card(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? AppTheme.accent(context) : AppTheme.border(context),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.icon,
                    size: 15,
                    color: isSelected ? AppTheme.onAccent(context) : AppTheme.textSecondary(context),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${item.label} ($count)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? AppTheme.onAccent(context) : AppTheme.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTracksList(MusicController musicCtrl) {
    if (musicCtrl.isLoading) {
      return Center(child: CircularProgressIndicator(color: AppTheme.accent(context)));
    }

    final songs = musicCtrl.songs;
    if (songs.isEmpty) {
      String emptyTitle = 'No audio tracks found';
      String emptySub = 'Convert videos to MP3 in Tools or add music to your device';
      if (musicCtrl.selectedCategory == AudioCategory.whatsappVoice) {
        emptyTitle = 'No WhatsApp voice notes found';
        emptySub = 'Voice messages (PTT / .opus) will appear here when present on storage';
      } else if (musicCtrl.selectedCategory == AudioCategory.whatsappAudio) {
        emptyTitle = 'No WhatsApp audio files found';
        emptySub = 'Received WhatsApp audio files will appear here separately from Music';
      } else if (musicCtrl.selectedCategory == AudioCategory.recordings) {
        emptyTitle = 'No voice recordings found';
        emptySub = 'Phone voice & call recordings from Recordings folders will appear here';
      }

      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.music_off_rounded, size: 64, color: AppTheme.textMuted(context).withOpacity(0.6)),
              const SizedBox(height: 16),
              Text(
                emptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textPrimary(context), fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                emptySub,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted(context), fontSize: 12),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Rescan Storage'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.accent(context),
                  foregroundColor: AppTheme.onAccent(context),
                ),
                onPressed: () => musicCtrl.scanMusic(),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppTheme.accent(context),
      onRefresh: () => musicCtrl.scanMusic(),
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        itemCount: songs.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildShuffleHeader(musicCtrl, songs);
          }
          final song = songs[index - 1];
          return _buildSongTile(song, musicCtrl, songs);
        },
      ),
    );
  }

  Widget _buildShuffleHeader(MusicController musicCtrl, List<MusicModel> songs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.shuffle_rounded, size: 20),
              label: Text('Shuffle All (${songs.length})'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accent(context),
                foregroundColor: AppTheme.onAccent(context),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: () {
                if (!musicCtrl.isShuffle) musicCtrl.toggleShuffle();
                musicCtrl.playSong(songs.first, queue: songs);
              },
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: const Text('Play All'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.textPrimary(context),
              side: BorderSide(color: AppTheme.border(context)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onPressed: () {
              musicCtrl.playSong(songs.first, queue: songs);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSongTile(MusicModel song, MusicController musicCtrl, List<MusicModel> currentQueue) {
    final isCurrent = musicCtrl.currentSong?.id == song.id;
    final isDark = AppTheme.isDark(context);
    final isSelected = _isSelectionMode && _selectedPaths.contains(song.path);
    final isSpecialCategory = musicCtrl.selectedCategory != AudioCategory.allMusic;
    final subtitleText = isSpecialCategory
        ? '${song.formattedDuration} • ${song.formattedSize} • ${song.folder}'
        : '${song.artist} • ${song.formattedDuration}';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: isSelected
            ? Colors.redAccent.withOpacity(isDark ? 0.16 : 0.08)
            : (isCurrent
                ? AppTheme.accent(context).withOpacity(isDark ? 0.14 : 0.08)
                : AppTheme.card(context)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected
              ? Colors.redAccent
              : (isCurrent ? AppTheme.accent(context) : AppTheme.border(context)),
          width: (isSelected || isCurrent) ? 1.5 : 1.0,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: _isSelectionMode
            ? Checkbox(
                value: isSelected,
                activeColor: Colors.redAccent,
                onChanged: (_) => _toggleSelection(song),
              )
            : AudioArtworkWidget(
                audioPath: song.path,
                size: 46,
                borderRadius: BorderRadius.circular(10),
                isCurrent: isCurrent,
                isPlaying: musicCtrl.isPlaying,
              ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppTheme.textPrimary(context),
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          subtitleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppTheme.textMuted(context), fontSize: 12),
        ),
        trailing: _isSelectionMode
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      song.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      color: song.isFavorite ? Colors.redAccent : AppTheme.textMuted(context),
                      size: 20,
                    ),
                    onPressed: () => musicCtrl.toggleFavorite(song),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert_rounded, color: AppTheme.textMuted(context), size: 20),
                    color: AppTheme.surface(context),
                    onSelected: (val) async {
                      if (val == 'play') {
                        musicCtrl.playSong(song, queue: currentQueue);
                      } else if (val == 'share') {
                        if (!song.path.startsWith('http')) {
                          Share.shareXFiles([XFile(song.path)], text: 'Sharing ${song.title}');
                        }
                      } else if (val == 'vault') {
                        final vaultCtrl = Provider.of<VaultController>(context, listen: false);
                        if (vaultCtrl.isConfigured) {
                          await vaultCtrl.hideMusic(song);
                          await musicCtrl.scanMusic();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Audio track moved to Secret Vault')),
                            );
                          }
                        } else {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please set up your 4-digit PIN in Tools > Secret Vault first')),
                            );
                          }
                        }
                      } else if (val == 'delete') {
                        await _confirmAndDeleteSongs(context, musicCtrl, [song]);
                      }
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'play',
                        child: Row(
                          children: [
                            Icon(Icons.play_arrow_rounded, color: AppTheme.textPrimary(ctx), size: 18),
                            const SizedBox(width: 10),
                            Text('Play Now', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'vault',
                        child: Row(
                          children: [
                            Icon(Icons.lock_outline_rounded, color: AppTheme.accent(ctx), size: 18),
                            const SizedBox(width: 10),
                            Text('Move to Secret Vault', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'share',
                        child: Row(
                          children: [
                            Icon(Icons.share_rounded, color: AppTheme.textPrimary(ctx), size: 18),
                            const SizedBox(width: 10),
                            Text('Share Track', style: TextStyle(color: AppTheme.textPrimary(ctx))),
                          ],
                        ),
                      ),
                      if (!song.path.startsWith('http'))
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                              SizedBox(width: 10),
                              Text('Delete Audio', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
        onLongPress: () {
          if (!song.path.startsWith('http')) {
            _enterSelectionMode(song);
          }
        },
        onTap: () {
          if (_isSelectionMode) {
            _toggleSelection(song);
          } else {
            musicCtrl.playSong(song, queue: currentQueue);
          }
        },
      ),
    );
  }

  Widget _buildFoldersList(MusicController musicCtrl) {
    final folders = musicCtrl.folders;
    if (folders.isEmpty) {
      return Center(
        child: Text(
          'No folders found',
          style: TextStyle(color: AppTheme.textSecondary(context)),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: folders.length,
      itemBuilder: (context, index) {
        final folder = folders[index];
        final count = musicCtrl.songs.where((s) => s.folder == folder).length;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: AppTheme.card(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border(context)),
          ),
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.accent(context).withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.folder_rounded, color: AppTheme.accent(context), size: 24),
            ),
            title: Text(
              folder,
              style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.textPrimary(context), fontSize: 14),
            ),
            subtitle: Text(
              '$count audio tracks',
              style: TextStyle(color: AppTheme.textMuted(context), fontSize: 12),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted(context)),
            onTap: () {
              musicCtrl.setSelectedFolder(folder);
              _tabController.animateTo(0);
            },
          ),
        );
      },
    );
  }

  Widget _buildFavoritesList(MusicController musicCtrl) {
    final favorites = musicCtrl.favoriteSongs;
    if (favorites.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.favorite_border_rounded, size: 64, color: AppTheme.textMuted(context).withOpacity(0.5)),
            const SizedBox(height: 16),
            Text(
              'No favorite songs yet',
              style: TextStyle(color: AppTheme.textPrimary(context), fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap the heart icon on any song to add it here',
              style: TextStyle(color: AppTheme.textMuted(context), fontSize: 12),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: favorites.length,
      itemBuilder: (context, index) {
        final song = favorites[index];
        return _buildSongTile(song, musicCtrl, favorites);
      },
    );
  }

  void _showSortModal(BuildContext context, MusicController musicCtrl) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final options = ['Date Added (Newest)', 'Title (A-Z)', 'Duration (Longest)', 'Artist'];
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Sort Tracks By',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary(ctx)),
                ),
              ),
              ...List.generate(options.length, (idx) {
                final isSelected = musicCtrl.sortOption == idx;
                return ListTile(
                  title: Text(
                    options[idx],
                    style: TextStyle(
                      color: isSelected ? AppTheme.accent(ctx) : AppTheme.textPrimary(ctx),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: isSelected
                      ? Icon(Icons.check_rounded, color: AppTheme.accent(ctx))
                      : null,
                  onTap: () {
                    musicCtrl.setSortOption(idx);
                    Navigator.pop(ctx);
                  },
                );
              }),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}
