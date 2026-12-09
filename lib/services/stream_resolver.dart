import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.title,
    this.audioUrl,
    this.isYouTube = false,
  });

  final String url;
  final String title;
  final String? audioUrl;
  final bool isYouTube;
}

class StreamResolver {
  static const _allowedSchemes = {'http', 'https', 'rtsp', 'rtmp'};

  static bool isValidStreamUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return _allowedSchemes.contains(uri.scheme.toLowerCase());
  }

  static bool isYouTubeUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'youtu.be' ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com');
  }

  static Future<ResolvedStream> resolve(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (!isValidStreamUrl(trimmed)) {
      throw FormatException(
        'URL tidak valid. Gunakan link http://, https://, rtsp://, atau rtmp://',
      );
    }

    if (!isYouTubeUrl(trimmed)) {
      return ResolvedStream(url: trimmed, title: trimmed);
    }

    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(trimmed);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);

      if (manifest.muxed.isNotEmpty) {
        final best = manifest.muxed.withHighestBitrate();
        return ResolvedStream(
          url: best.url.toString(),
          title: video.title,
          isYouTube: true,
        );
      }

      if (manifest.hls.isNotEmpty) {
        final hls = manifest.hls.first;
        return ResolvedStream(
          url: hls.url.toString(),
          title: video.title,
          isYouTube: true,
        );
      }

      if (manifest.videoOnly.isNotEmpty && manifest.audioOnly.isNotEmpty) {
        final bestVideo = manifest.videoOnly.withHighestBitrate();
        final bestAudio = manifest.audioOnly.withHighestBitrate();
        return ResolvedStream(
          url: bestVideo.url.toString(),
          title: video.title,
          audioUrl: bestAudio.url.toString(),
          isYouTube: true,
        );
      }

      throw Exception('Stream YouTube tidak tersedia untuk video ini.');
    } finally {
      yt.close();
    }
  }
}
