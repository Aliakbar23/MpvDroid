import 'package:flutter_test/flutter_test.dart';
import 'package:mpvdroid/main.dart';
import 'package:mpvdroid/services/stream_resolver.dart';

void main() {
  testWidgets('MpvDroidApp renders title', (WidgetTester tester) async {
    await tester.pumpWidget(const MpvDroidApp());
    expect(find.text('MpvDroid'), findsOneWidget);
  });

  test('StreamResolver detects YouTube URLs accurately', () {
    expect(
      StreamResolver.isYouTubeUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      isTrue,
    );
    expect(StreamResolver.isYouTubeUrl('https://youtu.be/dQw4w9WgXcQ'), isTrue);
    expect(
      StreamResolver.isYouTubeUrl('https://example.com/movie.mp4'),
      isFalse,
    );
  });
}
