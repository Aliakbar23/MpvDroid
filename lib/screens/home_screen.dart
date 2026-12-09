import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import '../services/stream_resolver.dart';
import 'photo_viewer_screen.dart';
import 'video_player_screen.dart';

enum _SortMode { newest, oldest, nameAsc, longest }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _loading = true;
  bool _hasPermission = false;
  bool _isSearching = false;
  String _searchQuery = '';
  _SortMode _sortMode = _SortMode.newest;

  final TextEditingController _searchController = TextEditingController();

  List<AssetEntity> _videos = [];
  List<AssetEntity> _photos = [];

  @override
  void initState() {
    super.initState();
    _loadMedia();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMedia() async {
    setState(() => _loading = true);

    final PermissionState ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth && !ps.hasAccess) {
      if (!mounted) return;
      setState(() {
        _hasPermission = false;
        _loading = false;
      });
      return;
    }

    _hasPermission = true;

    final videoAlbums = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      onlyAll: true,
    );
    final photoAlbums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
    );

    final videos = videoAlbums.isNotEmpty
        ? await videoAlbums.first.getAssetListPaged(page: 0, size: 200)
        : <AssetEntity>[];
    final photos = photoAlbums.isNotEmpty
        ? await photoAlbums.first.getAssetListPaged(page: 0, size: 300)
        : <AssetEntity>[];

    if (!mounted) return;
    setState(() {
      _videos = videos;
      _photos = photos;
      _loading = false;
    });
  }

  List<AssetEntity> _filteredAndSorted(
    List<AssetEntity> source, {
    required bool isVideo,
  }) {
    final q = _searchQuery.trim().toLowerCase();
    final list = source.where((item) {
      if (q.isEmpty) return true;
      return (item.title ?? '').toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      switch (_sortMode) {
        case _SortMode.newest:
          return b.createDateTime.compareTo(a.createDateTime);
        case _SortMode.oldest:
          return a.createDateTime.compareTo(b.createDateTime);
        case _SortMode.nameAsc:
          return (a.title ?? '').toLowerCase().compareTo(
            (b.title ?? '').toLowerCase(),
          );
        case _SortMode.longest:
          if (isVideo) {
            return b.duration.compareTo(a.duration);
          }
          return b.createDateTime.compareTo(a.createDateTime);
      }
    });
    return list;
  }

  String _dateGroupLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(target).inDays;

    if (diffDays <= 0) return 'Hari Ini';
    if (diffDays == 1) return 'Kemarin';
    if (diffDays < 7) return 'Minggu Ini';
    return 'Lebih Lama';
  }

  Future<void> _openLocalFile() async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    if (files.isEmpty || !mounted) return;
    final picked = files.first;
    final path = picked.path;
    if (path == null) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(source: path, title: picked.name),
      ),
    );
  }

  Future<void> _openStreamUrl() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open Video / YouTube URL'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tempel link video (.mp4, .m3u8, rtsp) atau link Share YouTube:',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'https://youtu.be/... atau https://...',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Paste',
                  icon: const Icon(Icons.content_paste_rounded),
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (data?.text != null) {
                      controller.text = data!.text!;
                    }
                  },
                ),
              ),
              keyboardType: TextInputType.url,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Play'),
          ),
        ],
      ),
    );

    if (url == null || url.isEmpty || !mounted) return;

    final isYt = StreamResolver.isYouTubeUrl(url);
    if (isYt) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('Mengambil stream YouTube...')),
            ],
          ),
        ),
      );
    }

    try {
      final resolved = await StreamResolver.resolve(url);
      if (!mounted) return;
      if (isYt) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen(
            source: resolved.url,
            title: resolved.title,
            audioUrl: resolved.audioUrl,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (isYt) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memutar URL: $e')),
      );
    }
  }

  Future<void> _playVideoFromList(
    List<AssetEntity> list,
    int tappedIndex,
  ) async {
    final start = (tappedIndex - 10).clamp(0, list.length - 1);
    final end = (tappedIndex + 10).clamp(0, list.length - 1);

    final playlist = <PlaylistEntry>[];
    var mappedIndex = 0;

    for (var i = start; i <= end; i++) {
      final file = await list[i].file;
      if (file == null) continue;
      if (i == tappedIndex) {
        mappedIndex = playlist.length;
      }
      playlist.add(
        PlaylistEntry(
          source: file.path,
          title: list[i].title ?? 'Untitled Video',
        ),
      );
    }

    if (playlist.isEmpty || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          source: playlist[mappedIndex].source,
          title: playlist[mappedIndex].title,
          playlist: playlist,
          initialIndex: mappedIndex,
        ),
      ),
    );
  }

  Future<void> _showAssetInfo(AssetEntity asset) async {
    final File? file = await asset.file;
    final bytes = file != null && await file.exists() ? await file.length() : 0;
    final sizeMb = (bytes / (1024 * 1024)).toStringAsFixed(2);
    final date = asset.createDateTime;
    final dateStr =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                asset.title ?? 'Detail File',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _infoRow('Tanggal', dateStr),
              _infoRow('Resolusi', '${asset.width} x ${asset.height}'),
              if (asset.type == AssetType.video)
                _infoRow('Durasi', _formatDuration(asset.duration)),
              _infoRow('Ukuran', '$sizeMb MB'),
              _infoRow('Lokasi', file?.path ?? '-'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  void _openPhotoGallery(List<AssetEntity> photos, int initialIndex) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PhotoViewerScreen(photos: photos, initialIndex: initialIndex),
      ),
    );
  }

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Cari video atau foto...',
                  border: InputBorder.none,
                ),
                onChanged: (val) => setState(() => _searchQuery = val),
              )
            : const Text(
                'MpvDroid',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Tutup Pencarian' : 'Cari',
            icon: Icon(
              _isSearching ? Icons.close_rounded : Icons.search_rounded,
            ),
            onPressed: () {
              setState(() {
                _isSearching = !_isSearching;
                if (!_isSearching) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          PopupMenuButton<_SortMode>(
            tooltip: 'Urutkan',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sortMode,
            onSelected: (mode) => setState(() => _sortMode = mode),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _SortMode.newest,
                child: Text('Terbaru (Tanggal ↓)'),
              ),
              PopupMenuItem(
                value: _SortMode.oldest,
                child: Text('Terlama (Tanggal ↑)'),
              ),
              PopupMenuItem(
                value: _SortMode.nameAsc,
                child: Text('Nama (A–Z)'),
              ),
              PopupMenuItem(
                value: _SortMode.longest,
                child: Text('Durasi Terpanjang'),
              ),
            ],
          ),
          IconButton(
            tooltip: 'Open File',
            icon: const Icon(Icons.folder_open_rounded),
            onPressed: _openLocalFile,
          ),
          IconButton(
            tooltip: 'Open URL',
            icon: const Icon(Icons.link_rounded),
            onPressed: _openStreamUrl,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadMedia,
          ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.play_circle_outline_rounded),
            selectedIcon: Icon(Icons.play_circle_filled_rounded),
            label: 'Videos',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library_rounded),
            label: 'Photos',
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_hasPermission) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.perm_media_outlined,
                size: 56,
                color: Colors.white54,
              ),
              const SizedBox(height: 16),
              const Text(
                'Izin akses media diperlukan untuk menampilkan video dan foto di perangkat Anda.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  await PhotoManager.openSetting();
                },
                child: const Text('Buka Pengaturan'),
              ),
              TextButton(
                onPressed: _loadMedia,
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (_selectedIndex == 0) {
      final videos = _filteredAndSorted(_videos, isVideo: true);
      if (videos.isEmpty) {
        return const Center(
          child: Text(
            'Tidak ada video ditemukan. Gunakan ikon folder atau link di atas.',
          ),
        );
      }

      final showDateHeaders =
          _sortMode == _SortMode.newest || _sortMode == _SortMode.oldest;

      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: videos.length,
        itemBuilder: (context, index) {
          final video = videos[index];
          final label = _dateGroupLabel(video.createDateTime);
          final prevLabel = index > 0
              ? _dateGroupLabel(videos[index - 1].createDateTime)
              : null;
          final showHeader = showDateHeaders && label != prevLabel;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showHeader)
                Padding(
                  padding: EdgeInsets.only(
                    top: index == 0 ? 0 : 12,
                    bottom: 8,
                    left: 4,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4F8EF7),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _playVideoFromList(videos, index),
                  onLongPress: () => _showAssetInfo(video),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161A20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 112,
                            height: 64,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _AssetThumbnail(asset: video),
                                Positioned(
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black87,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      _formatDuration(video.duration),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                video.title ?? 'Untitled Video',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${video.width}x${video.height}',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    final photos = _filteredAndSorted(_photos, isVideo: false);
    if (photos.isEmpty) {
      return const Center(child: Text('Tidak ada foto ditemukan.'));
    }

    return GridView.builder(
      padding: const EdgeInsets.all(6),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: photos.length,
      itemBuilder: (context, index) {
        return GestureDetector(
          onTap: () => _openPhotoGallery(photos, index),
          onLongPress: () => _showAssetInfo(photos[index]),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: _AssetThumbnail(asset: photos[index]),
          ),
        );
      },
    );
  }
}

class _AssetThumbnail extends StatefulWidget {
  const _AssetThumbnail({required this.asset});

  final AssetEntity asset;

  @override
  State<_AssetThumbnail> createState() => _AssetThumbnailState();
}

class _AssetThumbnailState extends State<_AssetThumbnail> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  @override
  void didUpdateWidget(covariant _AssetThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _bytes = null;
      _loadThumb();
    }
  }

  Future<void> _loadThumb() async {
    final data = await widget.asset.thumbnailDataWithSize(
      const ThumbnailSize(256, 256),
    );
    if (!mounted) return;
    setState(() => _bytes = data);
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes == null) {
      return Container(color: const Color(0xFF1F242D));
    }
    return Image.memory(_bytes!, fit: BoxFit.cover);
  }
}
