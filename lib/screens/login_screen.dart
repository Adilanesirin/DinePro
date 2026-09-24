import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import '../utils/session_storage.dart';
import 'home_screen.dart';
import 'main_shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with TickerProviderStateMixin {
  static const List<String> _greetings = ['Welcome back', 'Good morning', 'Hello, Owner', 'Ready to serve'];

  static const String _loginUrl = 'https://dineprosyncapi.imcbs.com/api/mobile/login/';

  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  final FocusNode _userFocus = FocusNode();
  final FocusNode _passFocus = FocusNode();

  bool _userFocused = false;
  bool _passFocused = false;
  bool _showPass = false;
  bool _loading = false;
  bool _checkingSession = true;
  String _error = '';
  String? _clientId;
  int _greetIndex = 0;
  Timer? _greetTimer;

  // Top banner (success / failure)
  bool _bannerVisible = false;
  bool _bannerIsSuccess = false;
  String _bannerMessage = '';
  Timer? _bannerTimer;

  late final AnimationController _shakeController;
  late final AnimationController _formController;
  late final AnimationController _arrowController;
  late final AnimationController _greetController;

  @override
  void initState() {
    super.initState();

    _shakeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _formController = AnimationController(vsync: this, duration: const Duration(milliseconds: 500))..forward();
    _arrowController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat(reverse: true);
    _greetController = AnimationController(vsync: this, duration: const Duration(milliseconds: 250), value: 1);

    _userFocus.addListener(_onUserFocusChange);
    _passFocus.addListener(_onPassFocusChange);

    _greetTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!mounted || _userFocused || _passFocused) return;
      await _greetController.reverse();
      if (!mounted || _userFocused || _passFocused) return;
      setState(() => _greetIndex = (_greetIndex + 1) % _greetings.length);
      await _greetController.forward();
    });

    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // Client ID comes from the activated license — read-only, never typed by the user.
    final storedClientId = await LicenseStorage.getClientId();

    // If a session already exists (app refresh / back navigation), skip the form entirely.
    final hasSession = await SessionStorage.hasSession();
    if (hasSession && mounted) {
      final username = await SessionStorage.getUsername();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => MainShell(username: username ?? '')),
        );

      return;
    }

    if (mounted) {
      setState(() {
        _clientId = storedClientId;
        _checkingSession = false;
      });
    }
  }

  void _onUserFocusChange() {
    if (!mounted) return;
    setState(() => _userFocused = _userFocus.hasFocus);
  }

  void _onPassFocusChange() {
    if (!mounted) return;
    setState(() => _passFocused = _passFocus.hasFocus);
  }

  @override
  void dispose() {
    _userFocus.removeListener(_onUserFocusChange);
    _passFocus.removeListener(_onPassFocusChange);
    _userController.dispose();
    _passController.dispose();
    _userFocus.dispose();
    _passFocus.dispose();
    _shakeController.dispose();
    _formController.dispose();
    _arrowController.dispose();
    _greetController.dispose();
    _greetTimer?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _shake() => _shakeController.forward(from: 0);

  void _showBanner({required String message, required bool isSuccess, Duration duration = const Duration(seconds: 3)}) {
    _bannerTimer?.cancel();
    setState(() {
      _bannerMessage = message;
      _bannerIsSuccess = isSuccess;
      _bannerVisible = true;
    });
    _bannerTimer = Timer(duration, () {
      if (mounted) setState(() => _bannerVisible = false);
    });
  }

  Future<void> _handleLogin() async {
    final clientId = _clientId ?? '';
    final username = _userController.text.trim();
    final password = _passController.text.trim();

    if (clientId.isEmpty) {
      _showBanner(message: 'No active license found. Please activate your license again.', isSuccess: false);
      _shake();
      return;
    }

    if (username.isEmpty || password.isEmpty) {
      _shake();
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Missing fields'),
          content: const Text('Please enter your username and password.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final response = await http.post(
        Uri.parse(_loginUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'client_id': clientId, 'id': username, 'pass': password}),
      );

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode == 200 && body['success'] == true) {
        final loggedInId = body['id']?.toString() ?? username;
        await SessionStorage.save(username: loggedInId, clientId: clientId);

        if (!mounted) return;
        setState(() => _loading = false);
        _greetTimer?.cancel();
        _arrowController.stop();
        _greetController.stop();

        _showBanner(message: 'Welcome back, $loggedInId!', isSuccess: true, duration: const Duration(milliseconds: 900));

        await Future.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => MainShell(username: loggedInId)),
        );
        return;
      }

      // Use the server's own message — "Invalid credentials", "client_id, id and pass are required", etc.
      // Only fall back to a generic line if the server didn't send one at all.
      final message = (body['error']?.toString().trim().isNotEmpty ?? false)
          ? body['error'].toString()
          : 'Sign in failed. Please try again.';

      setState(() {
        _loading = false;
        _error = message;
      });
      _showBanner(message: message, isSuccess: false);
      _shake();
    } catch (e) {
      const message = 'Unable to connect. Please check your internet connection.';
      setState(() {
        _loading = false;
        _error = message;
      });
      _showBanner(message: message, isSuccess: false);
      _shake();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingSession) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: rs(context, 24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: rs(context, 28)),

                  // ── Header ──
                  FadeTransition(
                    opacity: _greetController,
                    child: Text(_greetings[_greetIndex],
                        style: TextStyle(fontSize: rs(context, 15), color: AppColors.green, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                  ),
                  SizedBox(height: rs(context, 6)),
                  Text('Sign', style: headlineFont(fontSize: rs(context, 42), height: 1.1)),
                  RichText(
                    text: TextSpan(children: [
                      TextSpan(text: 'In', style: headlineFont(fontSize: rs(context, 42), height: 1.15)),
                      TextSpan(text: '.', style: headlineFont(fontSize: rs(context, 42), color: AppColors.green, height: 1.15)),
                    ]),
                  ),
                  SizedBox(height: rs(context, 6)),
                  Text('Access your DinePro dashboard', style: TextStyle(fontSize: rs(context, 13), color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
                  SizedBox(height: rs(context, 14)),
                  Container(width: rs(context, 40), height: rs(context, 3), decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(2))),
                  SizedBox(height: rs(context, 18)),

                  // ── Client ID — read-only chip, not an input ──
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 10)),
                    decoration: BoxDecoration(
                      color: AppColors.green.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(rs(context, 10)),
                      border: Border.all(color: AppColors.green.withOpacity(0.25)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.badge_outlined, size: rs(context, 15), color: AppColors.green),
                        SizedBox(width: rs(context, 8)),
                        Text('Client ID', style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: AppColors.green)),
                        SizedBox(width: rs(context, 6)),
                        Text(':', style: TextStyle(fontSize: rs(context, 11), color: AppColors.green)),
                        SizedBox(width: rs(context, 6)),
                        Expanded(
                          child: Text(
                            _clientId?.isNotEmpty == true ? _clientId! : 'Not activated',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: AppColors.textPrimary, letterSpacing: 0.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: rs(context, 20)),

                  // ── Form ──
                  AnimatedBuilder(
                    animation: Listenable.merge([_formController, _shakeController]),
                    builder: (context, child) {
                      final formT = _formController.value;
                      final shakeT = _shakeController.value;
                      final dx = shakeT == 0 ? 0.0 : (10 * (1 - shakeT)) * (shakeT < 0.5 ? 1 : -1);
                      return Opacity(
                        opacity: formT,
                        child: Transform.translate(
                          offset: Offset(dx, (1 - formT) * rs(context, 40)),
                          child: child,
                        ),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('USERNAME', style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 1.3)),
                        SizedBox(height: rs(context, 7)),
                        _buildField(
                          controller: _userController,
                          focusNode: _userFocus,
                          focused: _userFocused,
                          icon: Icons.person_outline,
                          hint: 'Enter your username',
                        ),
                        SizedBox(height: rs(context, 16)),

                        Text('PASSWORD', style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 1.3)),
                        SizedBox(height: rs(context, 7)),
                        _buildField(
                          controller: _passController,
                          focusNode: _passFocus,
                          focused: _passFocused,
                          icon: Icons.lock_outline,
                          hint: 'Enter your password',
                          obscure: !_showPass,
                          onSubmit: (_) => _handleLogin(),
                          trailing: GestureDetector(
                            onTap: () => setState(() => _showPass = !_showPass),
                            child: Icon(_showPass ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: rs(context, 18), color: AppColors.textMuted),
                          ),
                        ),

                        if (_error.isNotEmpty) ...[
                          SizedBox(height: rs(context, 10)),
                          Row(
                            children: [
                              Icon(Icons.error_outline, size: rs(context, 13), color: AppColors.error),
                              SizedBox(width: rs(context, 5)),
                              Expanded(
                                child: Text(_error, style: TextStyle(fontSize: rs(context, 12), color: AppColors.error, fontWeight: FontWeight.w500)),
                              ),
                            ],
                          ),
                        ],

                        SizedBox(height: rs(context, 22)),

                        ElevatedButton(
                          onPressed: _loading ? null : _handleLogin,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _loading ? const Color(0xFF7DB86A) : AppColors.green,
                            padding: EdgeInsets.symmetric(vertical: rs(context, 15), horizontal: rs(context, 20)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 12))),
                            elevation: 4,
                          ),
                          child: _loading
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('Sign In', style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 0.4)),
                                    AnimatedBuilder(
                                      animation: _arrowController,
                                      builder: (context, child) => Transform.translate(
                                        offset: Offset(_arrowController.value * rs(context, 4), 0),
                                        child: child,
                                      ),
                                      child: Container(
                                        width: rs(context, 30),
                                        height: rs(context, 30),
                                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.22), shape: BoxShape.circle),
                                        child: const Icon(Icons.arrow_forward, color: Colors.white, size: 16),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        SizedBox(height: rs(context, 28)),
                      ],
                    ),
                  ),

                  // ── Divider ──
                  Row(
                    children: [
                      Expanded(child: Container(height: 1, color: const Color(0xFFE8E8E0))),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: rs(context, 10)),
                        child: Text('DinePro', style: TextStyle(fontSize: rs(context, 11), color: AppColors.textMuted, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
                      ),
                      Expanded(child: Container(height: 1, color: const Color(0xFFE8E8E0))),
                    ],
                  ),
                  SizedBox(height: rs(context, 20)),

                  // ── Built for restaurant owners ──
                  Container(
                    padding: EdgeInsets.all(rs(context, 12)),
                    decoration: BoxDecoration(
                      color: AppColors.green.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(rs(context, 18)),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 14)),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(rs(context, 14)),
                        border: Border.all(color: AppColors.green.withOpacity(0.18)),
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3))],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: rs(context, 46),
                            height: rs(context, 46),
                            decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(rs(context, 13))),
                            child: Icon(Icons.verified_rounded, color: Colors.white, size: rs(context, 24)),
                          ),
                          SizedBox(width: rs(context, 14)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Built for restaurant owners',
                                    style: TextStyle(fontSize: rs(context, 14.5), fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                                SizedBox(height: rs(context, 3)),
                                Text('Simple, powerful & reliable',
                                    style: TextStyle(fontSize: rs(context, 11.5), fontWeight: FontWeight.w600, color: AppColors.green)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: rs(context, 26)),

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
                  SizedBox(height: rs(context, 20)),
                ],
              ),
            ),
            _buildTopBanner(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBanner() {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      top: _bannerVisible ? rs(context, 12) : -rs(context, 100),
      left: rs(context, 16),
      right: rs(context, 16),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: _bannerVisible ? 1 : 0,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 14)),
            decoration: BoxDecoration(
              color: _bannerIsSuccess ? AppColors.green : AppColors.error,
              borderRadius: BorderRadius.circular(rs(context, 12)),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Row(
              children: [
                Icon(
                  _bannerIsSuccess ? Icons.check_circle_outline : Icons.error_outline,
                  color: Colors.white,
                  size: rs(context, 18),
                ),
                SizedBox(width: rs(context, 10)),
                Expanded(
                  child: Text(
                    _bannerMessage,
                    style: TextStyle(color: Colors.white, fontSize: rs(context, 13), fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required bool focused,
    required IconData icon,
    required String hint,
    bool obscure = false,
    Widget? trailing,
    void Function(String)? onSubmit,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 4)),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 12)),
        border: Border.all(color: focused ? AppColors.green : const Color(0xFFE8E8E0), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: focused ? AppColors.green.withOpacity(0.16) : Colors.black.withOpacity(0.06),
            blurRadius: focused ? 8 : 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, size: rs(context, 18), color: focused ? AppColors.green : AppColors.textSecondary),
          SizedBox(width: rs(context, 10)),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscure,
              autocorrect: false,
              onSubmitted: onSubmit,
              style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w500, color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: AppColors.textMuted),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: rs(context, 13)),
              ),
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }
}