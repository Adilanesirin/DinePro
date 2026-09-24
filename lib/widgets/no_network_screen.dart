import 'package:flutter/material.dart';
import '../utils/theme.dart';

/// Full-screen "no internet" state, styled to match the app's green hero
/// gradient (same idea as the Sales/Summary hub headers) instead of the
/// generic purple/blue used in most template versions of this screen.
class NoNetworkScreen extends StatelessWidget {
  final VoidCallback onRetry;
  const NoNetworkScreen({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.primaryDark, AppColors.green],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            // ── Decorative background blobs, echoing the reference art ──
            Positioned(top: rs(context, 50), left: rs(context, 28), child: _dot(context, 24, 0.22)),
            Positioned(top: rs(context, 110), right: rs(context, 50), child: _dot(context, 10, 0.35)),
            Positioned(bottom: rs(context, 130), right: -rs(context, 35), child: _dot(context, 100, 0.10)),
            Positioned(bottom: rs(context, 40), left: -rs(context, 25), child: _dot(context, 80, 0.10)),
            Positioned(top: rs(context, 220), left: rs(context, 16), child: _ring(context, 32)),
            Positioned(bottom: rs(context, 220), right: rs(context, 24), child: _ring(context, 22)),

            // ── Centered white card ──
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: rs(context, 28)),
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(rs(context, 28), rs(context, 40), rs(context, 28), rs(context, 32)),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(rs(context, 28)),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 24, offset: const Offset(0, 10)),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _illustration(context),
                      SizedBox(height: rs(context, 22)),
                      Text('Ooops!', style: headlineFont(fontSize: rs(context, 24), color: AppColors.textPrimary)),
                      SizedBox(height: rs(context, 10)),
                      Text(
                        'It seems there is something wrong with your\ninternet connection. Please connect to the\ninternet and try again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: rs(context, 13), color: AppColors.textSecondary, height: 1.45),
                      ),
                      SizedBox(height: rs(context, 28)),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: onRetry,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.green,
                            foregroundColor: AppColors.white,
                            padding: EdgeInsets.symmetric(vertical: rs(context, 14)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 12))),
                            elevation: 0,
                          ),
                          child: Text(
                            'TRY AGAIN',
                            style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, letterSpacing: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(BuildContext context, double size, double opacity) {
    return Container(
      width: rs(context, size),
      height: rs(context, size),
      decoration: BoxDecoration(color: Colors.white.withOpacity(opacity), shape: BoxShape.circle),
    );
  }

  Widget _ring(BuildContext context, double size) {
    return Container(
      width: rs(context, size),
      height: rs(context, size),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.3), width: 1.4),
      ),
    );
  }

  /// Wifi + cloud + lightning-bolt illustration, in your brand green,
  /// mirroring the reference image's icon composition.
  Widget _illustration(BuildContext context) {
    return SizedBox(
      width: rs(context, 120),
      height: rs(context, 110),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(top: 0, child: Icon(Icons.wifi_rounded, size: rs(context, 28), color: AppColors.green.withOpacity(0.55))),
          Positioned(top: rs(context, 32), child: Icon(Icons.cloud_rounded, size: rs(context, 78), color: AppColors.green.withOpacity(0.16))),
          Positioned(top: rs(context, 48), child: Icon(Icons.bolt_rounded, size: rs(context, 40), color: AppColors.green)),
        ],
      ),
    );
  }
}