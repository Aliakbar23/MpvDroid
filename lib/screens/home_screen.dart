import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import '../services/stream_resolver.dart';
import 'photo_viewer_screen.dart';
import 'video_player_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _loading = true;
  bool _hasPermission = false;

  List<AssetEntity> _videos = [];
  List<AssetEntity> _photos = [];

  @override
  void initState() {
    super.initState();
    _loadMedia();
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

  Future<void> _openLocalFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.video,
    );
    if (files.isEmpty || !mounted) return;
    final picked = files.first;
    final path = picked.path;
    if (path == null) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          source: path,
          title: picked.name,
        ),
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
              'Tempel link video (.mp4, .m3u8) atau link Share YouTube:',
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

    if (StreamResolver.isYouTubeUrl(url)) {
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
      if (StreamResolver.isYouTubeUrl(url)) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen(
            source: resolved.url,
            title: resolved.title,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (StreamResolver.isYouTubeUrl(url)) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memutar URL: $e')),
      );
    }
  }

  Future<void> _playVideoAsset(AssetEntity asset) async {
    final file = await asset.file;
    if (file == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          source: file.path,
          title: asset.title ?? 'Video',
        ),
      ),
    );
  }

  void _openPhotoGallery(int initialIndex) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewerScreen(
          photos: _photos,
          initialIndex: initialIndex,
        ),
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
        title: const Text(
          'MpvDroid',
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.3),
        ),
        actions: [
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
              const Icon(Icons.perm_media_outlined, size: 56, color: Colors.white54),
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
      if (_videos.isEmpty) {
        return const Center(
          child: Text('Tidak ada video ditemukan. Gunakan ikon folder atau link di atas.'),
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: _videos.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final video = _videos[index];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _playVideoAsset(video),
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
          );
        },
      );
    }

    if (_photos.isEmpty) {
      return const Center(child: Text('Tidak ada foto ditemukan.'));
    }

    return GridView.builder(
      padding: const EdgeInsets.all(6),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: _photos.length,
      itemBuilder: (context, index) {
        return GestureDetector(
          onTap: () => _openPhotoGallery(index),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: _AssetThumbnail(asset: _photos[index]),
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
