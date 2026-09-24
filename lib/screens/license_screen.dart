import 'package:flutter/material.dart';
import '../utils/theme.dart';
import 'login_screen.dart'; 
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:device_info_plus/device_info_plus.dart';
import '../utils/license_storage.dart';

class LicenseScreen extends StatefulWidget {
  const LicenseScreen({super.key});

  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

class _LicenseScreenState extends State<LicenseScreen> with TickerProviderStateMixin {


  final TextEditingController _keyController = TextEditingController();
  final FocusNode _keyFocusNode = FocusNode();

  bool _keyFocused = false;
  bool _loading = false;
  String _error = '';

  late final AnimationController _shakeController;
  late final AnimationController _pulseController;

  final List<Map<String, String>> _features = const [
    {'icon': '📖', 'label': 'Menu Management'},
    {'icon': '📊', 'label': 'Sales Analytics'},
    {'icon': '📈', 'label': 'Sales Summary'},
    {'icon': '🗂️', 'label': 'Category Details'},
    {'icon': '💰', 'label': 'Profit & Loss'},
  ];

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

    _keyFocusNode.addListener(() {
      setState(() => _keyFocused = _keyFocusNode.hasFocus);
      if (_keyFocusNode.hasFocus) {
        _pulseController.repeat(reverse: true);
      } else {
        _pulseController.stop();
        _pulseController.value = 0;
      }
    });
  }

  @override
  void dispose() {
    _keyController.dispose();
    _keyFocusNode.dispose();
    _shakeController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _shake() {
    _shakeController.forward(from: 0);
  }
   // NEW — device ID for binding this license to the device
  Future<String> _getDeviceId() async {
    final deviceInfo = DeviceInfoPlugin();
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        final info = await deviceInfo.androidInfo;
        return info.id;
      } else if (Theme.of(context).platform == TargetPlatform.iOS) {
        final info = await deviceInfo.iosInfo;
        return info.identifierForVendor ?? 'unknown-ios-device';
      }
    } catch (_) {}
    return 'unknown-device';
  }

  // NEW — human-readable device name sent alongside the device ID
  Future<String> _getDeviceName() async {
    final deviceInfo = DeviceInfoPlugin();
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        final info = await deviceInfo.androidInfo;
        return '${info.brand} ${info.model}'.trim();
      } else if (Theme.of(context).platform == TargetPlatform.iOS) {
        final info = await deviceInfo.iosInfo;
        return info.utsname.machine;
      }
    } catch (_) {}
    return 'Unknown Device';
  }

Future<void> _handleActivate() async {
    final trimmed = _keyController.text.trim().toUpperCase();
    if (trimmed.isEmpty) {
      setState(() => _error = 'Please enter your license key.');
      _shake();
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final response = await http.get(
        Uri.parse('https://activate.imcbs.com/mobileapp/api/project/dinepro/'),
      );

      if (response.statusCode != 200) {
        throw Exception('Server returned ${response.statusCode}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final customers = (data['customers'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      final demoLicenses = (data['demo_licenses'] as List? ?? [])
          .cast<Map<String, dynamic>>();

      // Check paid licenses first, then fall back to demo licenses.
      var match = customers.firstWhere(
        (c) => (c['license_key'] as String? ?? '').trim().toUpperCase() == trimmed,
        orElse: () => <String, dynamic>{},
      );
      bool isDemo = false;

      if (match.isEmpty) {
        match = demoLicenses.firstWhere(
          (c) => (c['license_key'] as String? ?? '').trim().toUpperCase() == trimmed,
          orElse: () => <String, dynamic>{},
        );
        if (match.isNotEmpty) isDemo = true;
      }

      if (match.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'Invalid license key. Please try again.';
        });
        _shake();
        return;
      }

      // Demo entries may not always carry a 'status' field — treat a missing
      // status as active rather than rejecting the demo key outright.
      final status = match['status'] as String?;
      if (status != null && status != 'Active') {
        setState(() {
          _loading = false;
          _error = 'This license is inactive. Please contact support.';
        });
        _shake();
        return;
      }

            final validity = match['license_validity'] as Map<String, dynamic>? ?? {};
      if (validity['is_expired'] == true) {
        setState(() {
          _loading = false;
          _error = 'This license has expired. Please renew to continue.';
        });
        _shake();
        return;
      }

      // NEW — device binding, skipped for demo licenses
      final deviceId = await _getDeviceId();
      final deviceName = await _getDeviceName();

      if (!isDemo) {
        final registeredDevices =
            (match['registered_devices'] as List? ?? []).cast<Map<String, dynamic>>();

        final alreadyRegistered = registeredDevices
            .any((d) => (d['device_id'] as String? ?? '') == deviceId);

        if (!alreadyRegistered) {
          final summary = match['license_summary'] as Map<String, dynamic>? ?? {};
          final registeredCount = summary['registered_count'] ?? 0;
          final maxDevices = summary['max_devices'] ?? 0;

          if (registeredCount >= maxDevices) {
            setState(() {
              _loading = false;
              _error = 'Maximum devices ($maxDevices) already registered for this license.';
            });
            _shake();
            return;
          }

          final registerResponse = await http.post(
            Uri.parse('https://activate.imcbs.com/mobileapp/api/project/dinepro/license/register/'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'license_key': match['license_key'],
              'device_id': deviceId,
              'device_name': deviceName,
              'client_id': match['client_id'],
            }),
          );

          final registerData = jsonDecode(registerResponse.body) as Map<String, dynamic>;

          if (registerResponse.statusCode != 200 || registerData['success'] != true) {
            setState(() {
              _loading = false;
              _error = registerData['message'] ?? 'Failed to register this device.';
            });
            _shake();
            return;
          }
        }
      }

      await LicenseStorage.save(
        clientId: match['client_id'] ?? '',
        licenseKey: match['license_key'] ?? '',
        customerName: match['customer_name'] ?? '',
        package: match['package'] ?? '',
        expiryDate: validity['expiry_date'] ?? '',
        isDemo: isDemo,
        deviceId: deviceId, // NEW
      );

      setState(() => _loading = false);
      if (!mounted) return;

      final navigator = Navigator.of(context); // capture BEFORE the dialog

      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Activated!'),
          content: Text(
            isDemo
                ? 'Welcome, ${match['customer_name'] ?? 'valued customer'}. You\'re on a DEMO license.'
                : 'Welcome, ${match['customer_name'] ?? 'valued customer'}.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(); // close dialog using its own context
                navigator.pushReplacement(          // navigate using the captured, stable reference
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
      _shake();
    }
  }

  @override
  Widget build(BuildContext context) {
    final imgSize = rs(context, 160);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: KeyboardAvoidingWrapper(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: rs(context, 24)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: rs(context, 20)),

                // ── Top row: title + image ──
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: rs(context, 16)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Activate', style: headlineFont(fontSize: rs(context, 36), height: 1.1)),
                            RichText(
                              text: TextSpan(children: [
                                TextSpan(text: 'License', style: headlineFont(fontSize: rs(context, 36), height: 1.15)),
                                TextSpan(text: '.', style: headlineFont(fontSize: rs(context, 36), color: AppColors.green, height: 1.15)),
                              ]),
                            ),
                            SizedBox(height: rs(context, 8)),
                            Text('Enter the key from your subscription',
                                style: TextStyle(fontSize: rs(context, 13), color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
                          ],
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(rs(context, 10), rs(context, -10)),
                      child: Container(
                        width: imgSize,
                        height: imgSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 12, offset: const Offset(0, 4))],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Image.asset('assets/lisencefd.jpg', fit: BoxFit.cover),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: rs(context, 16)),

                // ── Trust pills ──
                Row(
                  children: [
                    _Pill(text: '🔒  Encrypted'),
                    SizedBox(width: rs(context, 8)),
                    _Pill(text: '✅  Licensed'),
                    SizedBox(width: rs(context, 8)),
                    _Pill(text: '♾  Lifetime'),
                  ],
                ),
                SizedBox(height: rs(context, 24)),

                // ── Key card ──
                AnimatedBuilder(
                  animation: Listenable.merge([_shakeController, _pulseController]),
                  builder: (context, child) {
                    final shakeT = _shakeController.value;
                    final dx = shakeT == 0
                        ? 0.0
                        : (10 * (1 - shakeT)) * (shakeT < 0.5 ? (shakeT * 20 % 2 - 1) : ((1 - shakeT) * 20 % 2 - 1));
                    final scale = 1.0 + (_pulseController.value * 0.01);
                    return Transform.translate(
                      offset: Offset(dx, 0),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.all(rs(context, 18)),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(rs(context, 16)),
                      border: Border.all(
                        color: _error.isNotEmpty
                            ? AppColors.error
                            : (_keyFocused ? AppColors.green : const Color(0xFFE0E0D8)),
                        width: 1.5,
                      ),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 18, offset: const Offset(0, 8))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: rs(context, 8), vertical: rs(context, 4)),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F4E0),
                                borderRadius: BorderRadius.circular(rs(context, 6)),
                                boxShadow: [BoxShadow(color: AppColors.green.withOpacity(0.18), blurRadius: 6, offset: const Offset(0, 2))],
                              ),
                              child: Text('PRO PLAN',
                                  style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: AppColors.green, letterSpacing: 1)),
                            ),
                            Text('DINE-XXXX-YYYY',
                                style: TextStyle(fontSize: rs(context, 12), color: AppColors.textSecondary, letterSpacing: 1, fontFamily: 'monospace')),
                          ],
                        ),
                        SizedBox(height: rs(context, 14)),
                        Container(height: 1, color: const Color(0xFFF0F0EA)),
                        SizedBox(height: rs(context, 14)),
                        TextField(
                          controller: _keyController,
                          focusNode: _keyFocusNode,
                          textCapitalization: TextCapitalization.characters,
                          autocorrect: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _handleActivate(),
                          onChanged: (_) {
                            if (_error.isNotEmpty) setState(() => _error = '');
                          },
                          style: TextStyle(
                            fontSize: rs(context, 15),
                            fontWeight: FontWeight.w700,
                            color: AppColors.green,
                            letterSpacing: 3,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            hintText: 'Enter license key',
                            hintStyle: TextStyle(color: AppColors.textMuted),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        SizedBox(height: rs(context, 10)),
                        Text(
                          _error.isNotEmpty ? _error : 'Key provided with your DinePro purchase email',
                          style: TextStyle(
                            fontSize: rs(context, _error.isNotEmpty ? 12 : 11),
                            color: _error.isNotEmpty ? AppColors.error : AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: rs(context, 16)),

                // ── Activate button ──
                ElevatedButton(
                  onPressed: _loading ? null : _handleActivate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _loading ? const Color(0xFF7DB86A) : AppColors.green,
                    padding: EdgeInsets.symmetric(vertical: rs(context, 16)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 12))),
                    elevation: 4,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 20, height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : Text('Activate Now',
                          style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 0.5)),
                ),
                SizedBox(height: rs(context, 14)),

                SizedBox(height: rs(context, 24)),

                // ── Features section ──
                Container(
                  padding: EdgeInsets.all(rs(context, 18)),
                  margin: EdgeInsets.only(bottom: rs(context, 24)),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(rs(context, 16)),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('WHAT\'S INCLUDED',
                          style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: AppColors.textPrimary, letterSpacing: 0.5)),
                      SizedBox(height: rs(context, 14)),
                      Wrap(
                        spacing: rs(context, 8),
                        runSpacing: rs(context, 8),
                        children: _features.map((f) {
                          return Container(
                            padding: EdgeInsets.symmetric(horizontal: rs(context, 12), vertical: rs(context, 7)),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(rs(context, 20)),
                              border: Border.all(color: const Color(0xFFE8E8E0)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(f['icon']!, style: TextStyle(fontSize: rs(context, 13))),
                                SizedBox(width: rs(context, 6)),
                                Text(f['label']!, style: TextStyle(fontSize: rs(context, 11), color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),

                RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: TextStyle(fontSize: rs(context, 12), color: AppColors.textSecondary, letterSpacing: 0.3, fontWeight: FontWeight.w500),
                    children: [
                      const TextSpan(text: 'Powered by '),
                      TextSpan(text: 'IMCB SOLUTIONS LLP', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.green)),
                    ],
                  ),
                ),
                SizedBox(height: rs(context, 8)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  const _Pill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: rs(context, 13), vertical: rs(context, 7)),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F4E0),
        borderRadius: BorderRadius.circular(rs(context, 20)),
        border: Border.all(color: const Color(0xFFC0DBA8)),
      ),
      child: Text(text, style: TextStyle(fontSize: rs(context, 12), color: AppColors.green, fontWeight: FontWeight.w600)),
    );
  }
}

/// Simple wrapper so the keyboard doesn't cover inputs — Flutter's Scaffold
/// handles most of this automatically via resizeToAvoidBottomInset (default true).
class KeyboardAvoidingWrapper extends StatelessWidget {
  final Widget child;
  const KeyboardAvoidingWrapper({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}