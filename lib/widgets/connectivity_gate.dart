import 'dart:async';
import 'package:flutter/material.dart';
import '../utils/connectivity_service.dart';
import 'no_network_screen.dart';

/// Wraps the entire app. The instant the device loses network, this
/// overlays [NoNetworkScreen] on top of whatever's currently showing — and
/// removes it the instant connection is back.
///
/// Important: the app underneath (`widget.child`) is never rebuilt or
/// unmounted here, it just gets covered/uncovered. That's what avoids any
/// "lag/refresh" feeling — nothing re-fetches, no navigation stack is
/// touched, the overlay just toggles based on the connectivity stream.
class ConnectivityGate extends StatefulWidget {
  final Widget child;
  const ConnectivityGate({super.key, required this.child});

  @override
  State<ConnectivityGate> createState() => _ConnectivityGateState();
}

class _ConnectivityGateState extends State<ConnectivityGate> {
  bool _connected = true;
  late final StreamSubscription<bool> _sub;

  @override
  void initState() {
    super.initState();
    _connected = ConnectivityService.instance.isConnected;

    // Verify once on launch, in case the first connectivity event hasn't
    // fired yet (e.g. app opened while already offline).
    ConnectivityService.instance.checkNow().then((connected) {
      if (mounted) setState(() => _connected = connected);
    });

    _sub = ConnectivityService.instance.onStatusChange.listen((connected) {
      if (mounted) setState(() => _connected = connected);
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  void _retry() => ConnectivityService.instance.checkNow();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (!_connected) Positioned.fill(child: NoNetworkScreen(onRetry: _retry)),
      ],
    );
  }
}