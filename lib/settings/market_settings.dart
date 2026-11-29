import 'package:shared_preferences/shared_preferences.dart';

class MarketSettings {
  static const _key = 'crypto_refresh_seconds';
  static const defaultRefreshSeconds = 60;
  static Future<int> loadRefreshSeconds() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_key) ?? defaultRefreshSeconds;
  }
  static Future<void> saveRefreshSeconds(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, seconds.clamp(1, 3600));
  }
}
