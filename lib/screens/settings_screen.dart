import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import '../utils/session_storage.dart';
import 'login_screen.dart';
import 'license_screen.dart';

class SettingsScreen extends StatefulWidget {
  final String username;
  const SettingsScreen({super.key, required this.username});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const String _projectUrl = 'https://activate.imcbs.com/mobileapp/api/project/dinepro/';
  static const String _logoutUrl = 'https://activate.imcbs.com/mobileapp/api/project/dinepro/logout/';

  bool _loadingLicense = true;
  String? _licenseError;
  Map<String, dynamic>? _customer;

  bool _loggingOut = false;
  bool _removingLicense = false;
  bool _isDemo = false;

  @override
  void initState() {
    super.initState();
    _fetchLicenseDetails();
    _loadDemoStatus();
  }

  Future<void> _loadDemoStatus() async {
    final demo = await LicenseStorage.isDemo();
    if (mounted) setState(() => _isDemo = demo);
  }

  Future<void> _fetchLicenseDetails() async {
    setState(() {
      _loadingLicense = true;
      _licenseError = null;
    });

    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() {
          _loadingLicense = false;
          _licenseError = 'No active license found on this device.';
        });
        return;
      }

      final response = await http.get(Uri.parse(_projectUrl));
      if (response.statusCode != 200) {
        throw Exception('Server returned ${response.statusCode}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final customers = (data['customers'] as List? ?? []).cast<Map<String, dynamic>>();
      final match = customers.firstWhere(
        (c) => (c['client_id']?.toString() ?? '') == clientId,
        orElse: () => <String, dynamic>{},
      );

      setState(() {
        _loadingLicense = false;
        _customer = match.isEmpty ? null : match;
        if (match.isEmpty) _licenseError = 'License details not found for this device.';
      });
    } catch (e) {
      setState(() {
        _loadingLicense = false;
        _licenseError = 'Unable to load license details. Please check your connection.';
      });
    }
  }

  int? _remainingDays(String? expiryDate) {
    if (expiryDate == null || expiryDate.isEmpty) return null;
    final expiry = DateTime.tryParse(expiryDate);
    if (expiry == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return DateTime(expiry.year, expiry.month, expiry.day).difference(today).inDays;
  }

  String _formatDate(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    final d = DateTime.tryParse(raw);
    if (d == null) return raw;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  // ── Logout flow ──

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Log Out'),
        content: const Text('Do you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Yes', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed == true) _performLogout();
  }

  Future<void> _performLogout() async {
    setState(() => _loggingOut = true);

    try {
      final clientId = await LicenseStorage.getClientId();
      final username = await SessionStorage.getUsername();
      // Logs out only the current user's session — the device license stays active.
      await http
          .post(
            Uri.parse(_logoutUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'client_id': clientId, 'username': username ?? widget.username}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Even if the server call fails, still log the user out locally
      // so they're never stuck signed in on a dead connection.
    }

    await SessionStorage.clear();

    if (!mounted) return;
    setState(() => _loggingOut = false);

    final navigator = Navigator.of(context);

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Logged Out'),
        content: Text('${widget.username} has been logged out successfully.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  // ── Remove license flow ──

  Future<void> _confirmRemoveLicense() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Remove License'),
        content: Text(
          _isDemo
              ? 'This will deactivate your demo license on this device. You\'ll need to enter a license key again to keep using the app. Continue?'
              : 'This will deactivate DinePro on this device. You\'ll need to enter your license key again to keep using the app. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Remove', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed == true) _performRemoveLicense();
  }

  Future<void> _performRemoveLicense() async {
    setState(() => _removingLicense = true);

    await LicenseStorage.clear();
    await SessionStorage.clear();

    if (!mounted) return;
    setState(() => _removingLicense = false);

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LicenseScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // ── Header ──
          Container(
            width: double.infinity,
            color: AppColors.green,
            padding: EdgeInsets.fromLTRB(rs(context, 18), MediaQuery.of(context).padding.top + rs(context, 14), rs(context, 18), rs(context, 18)),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: rs(context, 36),
                    height: rs(context, 36),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 10))),
                    child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                  ),
                ),
                SizedBox(width: rs(context, 12)),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settings', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
                    Text(widget.username, style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6))),
                  ],
                ),
              ],
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              onRefresh: _fetchLicenseDetails,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.all(rs(context, 16)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Account section ──
                    _sectionLabel(context, 'ACCOUNT'),
                    SizedBox(height: rs(context, 10)),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(rs(context, 14)),
                        border: Border.all(color: AppColors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _SettingsTile(
                        icon: Icons.logout,
                        iconBg: const Color(0xFFFDECEA),
                        iconColor: AppColors.error,
                        title: 'Log Out',
                        subtitle: 'Sign out of ${widget.username}\'s session',
                        loading: _loggingOut,
                        onTap: _loggingOut ? null : _confirmLogout,
                        titleColor: AppColors.error,
                      ),
                    ),

                    SizedBox(height: rs(context, 22)),

                    // ── License section ──
                    _sectionLabel(context, 'LICENSE'),
                    SizedBox(height: rs(context, 10)),
                    _buildLicenseCard(context),

                    SizedBox(height: rs(context, 18)),

                    // ── Remove license ──
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(rs(context, 14)),
                        border: Border.all(color: AppColors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _SettingsTile(
                        icon: Icons.delete_outline,
                        iconBg: const Color(0xFFFDECEA),
                        iconColor: AppColors.error,
                        title: 'Remove License',
                        subtitle: 'Deactivate DinePro on this device',
                        loading: _removingLicense,
                        onTap: _removingLicense ? null : _confirmRemoveLicense,
                        titleColor: AppColors.error,
                      ),
                    ),

                    SizedBox(height: rs(context, 24)),
                    Text('Powered by IMCBS LLP',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFCCCCCC), letterSpacing: 0.3)),
                    SizedBox(height: rs(context, 8)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) =>
      Text(text, style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 1.2));

  Widget _buildLicenseCard(BuildContext context) {
    if (_loadingLicense) {
      return Container(
        padding: EdgeInsets.all(rs(context, 24)),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(rs(context, 14)),
          border: Border.all(color: AppColors.border),
        ),
        child: const CircularProgressIndicator(strokeWidth: 2.5),
      );
    }

    if (_licenseError != null || _customer == null) {
      return Container(
        padding: EdgeInsets.all(rs(context, 18)),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(rs(context, 14)),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: rs(context, 26), color: AppColors.error),
            SizedBox(height: rs(context, 8)),
            Text(_licenseError ?? 'License details unavailable.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: rs(context, 12), color: AppColors.error)),
            SizedBox(height: rs(context, 10)),
            TextButton(onPressed: _fetchLicenseDetails, child: const Text('Retry')),
          ],
        ),
      );
    }

    final customer = _customer!;
    final validity = customer['license_validity'] as Map<String, dynamic>? ?? {};
    final expiryDate = validity['expiry_date']?.toString();
    final remaining = _remainingDays(expiryDate);
    final isExpired = remaining != null && remaining < 0;

    Color badgeColor;
    String badgeText;
    if (remaining == null) {
      badgeColor = const Color(0xFFBBBBBB);
      badgeText = 'UNKNOWN';
    } else if (isExpired) {
      badgeColor = AppColors.error;
      badgeText = 'EXPIRED';
    } else if (remaining <= 7) {
      badgeColor = AppColors.error;
      badgeText = '$remaining DAYS LEFT';
    } else if (remaining <= 30) {
      badgeColor = const Color(0xFFE65100);
      badgeText = '$remaining DAYS LEFT';
    } else {
      badgeColor = AppColors.green;
      badgeText = '$remaining DAYS LEFT';
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 14)),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(rs(context, 16)),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEDE8)))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(customer['customer_name']?.toString() ?? '—',
                          style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                      SizedBox(height: rs(context, 3)),
                      Text(customer['package']?.toString() ?? '—',
                          style: TextStyle(fontSize: rs(context, 11), color: AppColors.green, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: rs(context, 8), vertical: rs(context, 4)),
                      decoration: BoxDecoration(color: badgeColor.withOpacity(0.12), borderRadius: BorderRadius.circular(rs(context, 6))),
                      child: Text(badgeText, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: badgeColor, letterSpacing: 0.4)),
                    ),
                    if (_isDemo) ...[
                      SizedBox(height: rs(context, 4)),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: rs(context, 8), vertical: rs(context, 4)),
                        decoration: BoxDecoration(color: Colors.orange.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 6))),
                        child: Text('DEMO LICENSE',
                            style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: Colors.orange[800], letterSpacing: 0.4)),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(rs(context, 16)),
            child: Column(
              children: [
                _detailRow(context, 'Client ID', customer['client_id']?.toString() ?? '—'),
                SizedBox(height: rs(context, 10)),
                _detailRow(context, 'Expiry Date', _formatDate(expiryDate)),
                SizedBox(height: rs(context, 10)),
                _detailRow(context, 'Remaining Days', remaining == null ? '—' : (isExpired ? 'Expired' : '$remaining days')),
                if (_isDemo) ...[
                  SizedBox(height: rs(context, 10)),
                  _detailRow(context, 'License Type', 'Demo'),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: rs(context, 12), color: const Color(0xFFBBBBBB))),
        Text(value, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: AppColors.textPrimary, fontFamily: label == 'Client ID' ? 'monospace' : null)),
      ],
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Color? titleColor;
  final bool loading;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.loading,
    required this.onTap,
    this.titleColor,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: rs(context, 12), horizontal: rs(context, 14)),
        child: Row(
          children: [
            Container(
              width: rs(context, 38),
              height: rs(context, 38),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(rs(context, 10))),
              child: Icon(icon, color: iconColor, size: rs(context, 19)),
            ),
            SizedBox(width: rs(context, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w700, color: titleColor ?? AppColors.textPrimary)),
                  SizedBox(height: rs(context, 2)),
                  Text(subtitle, style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                ],
              ),
            ),
            loading
                ? SizedBox(
                    width: rs(context, 16),
                    height: rs(context, 16),
                    child: CircularProgressIndicator(strokeWidth: 2, color: iconColor),
                  )
                : Icon(Icons.chevron_right, color: const Color(0xFFCCCCCC), size: rs(context, 18)),
          ],
        ),
      ),
    );
  }
}