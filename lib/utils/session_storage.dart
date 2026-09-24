import 'package:shared_preferences/shared_preferences.dart';

/// Persists the logged-in session across app restarts / backgrounding.
/// Only cleared manually (Settings screen — wiring that up later).
class SessionStorage {
  static const _kUsername = 'session_username';
  static const _kClientId = 'session_client_id';

  static Future<void> save({required String username, required String clientId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUsername, username);
    await prefs.setString(_kClientId, clientId);
  }

  static Future<String?> getUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kUsername);
  }

  static Future<bool> hasSession() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kUsername) != null;
  }

  /// Call this from Settings when the user manually logs out / removes license.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUsername);
    await prefs.remove(_kClientId);
  }
}