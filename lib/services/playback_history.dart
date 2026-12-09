import 'package:shared_preferences/shared_preferences.dart';

class PlaybackHistory {
  static const _prefix = 'resume_pos_';

  static String _keyFor(String id) => '$_prefix${id.hashCode}';

  static Future<Duration?> getSavedPosition(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyFor(id));
    if (ms == null || ms < 5000) return null;
    return Duration(milliseconds: ms);
  }

  static Future<void> savePosition(
    String id,
    Duration position,
    Duration total,
  ) async {
    if (total <= Duration.zero) return;
    final prefs = await SharedPreferences.getInstance();
    final nearEnd =
        position.inMilliseconds >= (total.inMilliseconds * 0.95).round() ||
        (total - position) < const Duration(seconds: 5);
    if (nearEnd || position < const Duration(seconds: 5)) {
      await prefs.remove(_keyFor(id));
      return;
    }
    await prefs.setInt(_keyFor(id), position.inMilliseconds);
  }
}
