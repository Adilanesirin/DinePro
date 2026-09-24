import 'package:shared_preferences/shared_preferences.dart';

class LicenseStorage {
  static const _kClientId = 'license_client_id';
  static const _kLicenseKey = 'license_key';
  static const _kCustomerName = 'license_customer_name';
  static const _kPackage = 'license_package';
  static const _kExpiry = 'license_expiry_date';
  static const _kIsDemo = 'license_is_demo';
  static const _kDeviceId = 'license_device_id';

  static Future<void> save({
    required String clientId,
    required String licenseKey,
    required String customerName,
    required String package,
    required String expiryDate,
    bool isDemo = false,
    required String deviceId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kClientId, clientId);
    await prefs.setString(_kLicenseKey, licenseKey);
    await prefs.setString(_kCustomerName, customerName);
    await prefs.setString(_kPackage, package);
    await prefs.setString(_kExpiry, expiryDate);
    await prefs.setBool(_kIsDemo, isDemo);
    await prefs.setString(_kDeviceId, deviceId);
  }

   static Future<String?> getClientId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kClientId);
  }

  /// The device ID that was registered when this license was activated.
  static Future<String?> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kDeviceId);
  }

  static Future<bool> hasLicense() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kClientId) != null;
  }

  /// True if the currently activated license is a demo license.
  static Future<bool> isDemo() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kIsDemo) ?? false;
  }

  /// Called from Settings when the user removes the license.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kClientId);
    await prefs.remove(_kLicenseKey);
    await prefs.remove(_kCustomerName);
    await prefs.remove(_kPackage);
    await prefs.remove(_kExpiry);
    await prefs.remove(_kIsDemo);
    await prefs.remove(_kDeviceId);
  }
}