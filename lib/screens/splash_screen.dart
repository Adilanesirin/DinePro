import 'package:flutter/material.dart';
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import '../utils/session_storage.dart';
import 'license_screen.dart';
import 'login_screen.dart';
import 'home_screen.dart'; 
import 'main_shell.dart';
import 'package:package_info_plus/package_info_plus.dart';


class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  String _appVersion = '';
  late final AnimationController _imageController;
  late final AnimationController _textController;
  late final AnimationController _buttonController;

  late final Animation<double> _imageFade;
  late final Animation<double> _imageScale;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _buttonScale;

  @override
  void initState() {
    super.initState();
    _loadVersion();

    // Image: fade + spring-like scale
    _imageController = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _imageFade = CurvedAnimation(parent: _imageController, curve: Curves.easeOut);
    _imageScale = Tween<double>(begin: 0.85, end: 1.0)
        .animate(CurvedAnimation(parent: _imageController, curve: Curves.easeOutBack));

    // Text: fade + slide up
    _textController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _textFade = CurvedAnimation(parent: _textController, curve: Curves.easeOut);
    _textSlide = Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero)
        .animate(CurvedAnimation(parent: _textController, curve: Curves.easeOut));

    // Button: pop in
    _buttonController = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _buttonScale = CurvedAnimation(parent: _buttonController, curve: Curves.elasticOut);

    _runSequence();
  }
  Future<void> _loadVersion() async {
  final info = await PackageInfo.fromPlatform();
  setState(() {
    _appVersion = 'v${info.version}';   // e.g. "v1.0.0"
  });
}

  Future<void> _runSequence() async {
    await _imageController.forward();
    await _textController.forward();
    await _buttonController.forward();
  }

  @override
  void dispose() {
    _imageController.dispose();
    _textController.dispose();
    _buttonController.dispose();
    super.dispose();
  }

  Future<void> _handleNext() async {
    final hasLicense = await LicenseStorage.hasLicense();

    if (!hasLicense) {
      // No license saved yet -> must activate first.
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LicenseScreen()),
      );
      return;
    }

   final hasSession = await SessionStorage.hasSession();
    if (hasSession) {
      // License present AND already logged in -> go straight to Home.
      final username = await SessionStorage.getUsername();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => MainShell(username: username ?? '')),
      );
      return;
    }

    // License present but not logged in -> Login (Client ID auto-fills there).
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        // ── Gradient now built entirely from the app's own theme colors ──
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.primaryLight,
              AppColors.primary,
              AppColors.primaryDark,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 20),

              // ── Top dots ──
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.5), borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 20, height: 6,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)),
                  ),
                ],
              ),

              const Spacer(),

              // ── Food image, with the brand logo badged on top in its own white circle ──
              FadeTransition(
                opacity: _imageFade,
                child: ScaleTransition(
                  scale: _imageScale,
                  child: SizedBox(
                    width: width * 0.60,
                    height: width * 0.60,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Outline ring
                        Container(
                          width: width * 0.60,
                          height: width * 0.60,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withOpacity(0.3), width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primaryDark.withOpacity(0.35),
                                blurRadius: 24,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          // Food image
                          child: Container(
                            width: width * 0.52,
                            height: width * 0.52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withOpacity(0.5), width: 3),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.asset('assets/food2.jpg', fit: BoxFit.cover),
                          ),
                        ),
                        // Logo badge — white circle centered directly over the food image
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.center,
                            child: Container(
                              width: width * 0.34,
                              height: width * 0.34,
                              padding: EdgeInsets.all(width * 0.012),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.primaryDark.withOpacity(0.12), width: 2),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.25),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                             child: ClipOval(
                                child: Transform.scale(
                                  scale: 1.35,
                                  child: Image.asset('assets/Green.png', fit: BoxFit.cover),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 32),

              // ── Text content ──
              FadeTransition(
                opacity: _textFade,
                child: SlideTransition(
                  position: _textSlide,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      children: [
                        // Tag
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withOpacity(0.35)),
                          ),
                          child: const Text(
                            '✦ RESTAURANT MANAGEMENT',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 2),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Headline — rich solid white throughout
                        RichText(
                          textAlign: TextAlign.center,
                          text: TextSpan(
                            children: [
                              TextSpan(text: 'Dine', style: headlineFont(fontSize: 44, color: Colors.white, height: 1.1)),
                              TextSpan(text: 'PRO', style: headlineFont(fontSize: 44, color: Colors.white, height: 1.1)),
                              TextSpan(text: '.', style: headlineFont(fontSize: 44, color: Colors.white, height: 1.1)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Subtext — short and simple, with a bit more detail
                        Text(
                          'Built for restaurant owners to manage sales, summaries, and reports with ease.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: Colors.white.withOpacity(0.94), height: 1.5, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 32),

              // ── Arrow button ──
              ScaleTransition(
                scale: _buttonScale,
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _handleNext,
                      child: Container(
                        width: 64, height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [AppColors.primaryLight, AppColors.primaryDark],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primaryDark.withOpacity(0.4),
                              blurRadius: 16,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: const Icon(Icons.chevron_right, color: Colors.white, size: 36),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'GET STARTED',
                      style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.9), letterSpacing: 1.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),

              const Spacer(),

              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  children: [
                    Text(
                      _appVersion,
                      style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.7), letterSpacing: 1, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    RichText(
                      text: TextSpan(
                        style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.7), letterSpacing: 0.5, fontWeight: FontWeight.w500),
                        children: [
                          const TextSpan(text: 'Powered by '),
                          TextSpan(text: 'IMCB SOLUTIONS LLP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}