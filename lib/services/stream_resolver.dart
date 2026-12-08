import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.title,
    this.isYouTube = false,
  });

  final String url;
  final String title;
  final bool isYouTube;
}

class StreamResolver {
  static bool isYouTubeUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host.contains('youtube.com') || host.contains('youtu.be');
  }

  static Future<ResolvedStream> resolve(String rawUrl) async {
    final trimmed = rawUrl.trim();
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

      throw Exception('Stream YouTube tidak tersedia untuk video ini.');
    } finally {
      yt.close();
    }
  }
}
