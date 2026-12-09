import 'package:flutter_test/flutter_test.dart';
import 'package:mpvdroid/main.dart';
import 'package:mpvdroid/services/playback_history.dart';
import 'package:mpvdroid/services/stream_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('MpvDroidApp renders title', (WidgetTester tester) async {
    await tester.pumpWidget(const MpvDroidApp());
    expect(find.text('MpvDroid'), findsOneWidget);
  });

  test('StreamResolver validates schemes and YouTube URLs', () {
    expect(
      StreamResolver.isYouTubeUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      isTrue,
    );
    expect(StreamResolver.isYouTubeUrl('https://youtu.be/dQw4w9WgXcQ'), isTrue);
    expect(
      StreamResolver.isYouTubeUrl('https://example.com/movie.mp4'),
      isFalse,
    );

    expect(StreamResolver.isValidStreamUrl('https://example.com/v.mp4'), isTrue);
    expect(StreamResolver.isValidStreamUrl('rtsp://192.168.1.10/live'), isTrue);
    expect(StreamResolver.isValidStreamUrl('javascript:alert(1)'), isFalse);
    expect(StreamResolver.isValidStreamUrl('not a url'), isFalse);
  });

  test('PlaybackHistory saves and clears near-end positions', () async {
    SharedPreferences.setMockInitialValues({});
    const id = '/storage/emulated/0/Movies/sample.mp4';

    await PlaybackHistory.savePosition(
      id,
      const Duration(seconds: 42),
      const Duration(minutes: 10),
    );
    expect(
      await PlaybackHistory.getSavedPosition(id),
      const Duration(seconds: 42),
    );

    await PlaybackHistory.savePosition(
      id,
      const Duration(minutes: 9, seconds: 57),
      const Duration(minutes: 10),
    );
    expect(await PlaybackHistory.getSavedPosition(id), isNull);
  });
}
