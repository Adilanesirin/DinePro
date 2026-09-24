import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Exposes the device's current network transport and changes to it.
///
/// `connectivity_plus` reports whether the device has a network connection;
/// it does not guarantee that a remote server is reachable.
class ConnectivityService {
  ConnectivityService._() {
    _subscription = _connectivity.onConnectivityChanged.listen(_updateStatus);
  }

  static final ConnectivityService instance = ConnectivityService._();

  final Connectivity _connectivity = Connectivity();
  final StreamController<bool> _statusController =
      StreamController<bool>.broadcast();
  late final StreamSubscription<List<ConnectivityResult>> _subscription;

  bool _isConnected = true;

  bool get isConnected => _isConnected;

  Stream<bool> get onStatusChange => _statusController.stream.distinct();

  /// Refreshes the current connection state and notifies listeners if it changed.
  Future<bool> checkNow() async {
    final results = await _connectivity.checkConnectivity();
    _updateStatus(results);
    return _isConnected;
  }

  void _updateStatus(List<ConnectivityResult> results) {
    final connected = results.any((result) => result != ConnectivityResult.none);
    if (_isConnected == connected) return;

    _isConnected = connected;
    _statusController.add(connected);
  }
}
