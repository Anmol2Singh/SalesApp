import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';

final connectivityProvider = StreamProvider<List<ConnectivityResult>>((ref) {
  return Connectivity().onConnectivityChanged;
});

class NetworkStatusNotifier extends StateNotifier<bool> {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _periodicCheck;
  int _checkVersion = 0;

  NetworkStatusNotifier() : super(true) {
    _init();
  }

  Future<void> _init() async {
    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      _evaluateInternet(results, ++_checkVersion);
    });
    await checkConnection();
    if (!mounted) return;
    _periodicCheck = Timer.periodic(const Duration(seconds: 10), (_) {
      checkConnection();
    });
  }

  Future<void> checkConnection() async {
    final version = ++_checkVersion;
    try {
      final results = await _connectivity.checkConnectivity();
      if (mounted && version == _checkVersion) {
        await _evaluateInternet(results, version);
      }
    } catch (_) {}
  }

  Future<void> _evaluateInternet(
      List<ConnectivityResult> results, int version) async {
    final hasConnection =
        results.isNotEmpty && results.any((r) => r != ConnectivityResult.none);
    if (!hasConnection) {
      if (mounted && state != false) state = false;
      return;
    }

    if (kIsWeb) {
      // In web browsers, window.navigator.onLine determines network status.
      // InternetAddress.lookup is from dart:io and throws UnsupportedOperation on Web.
      if (mounted && state != true) state = true;
      return;
    }

    // Numeric IP literals resolve locally even on disconnected networks.
    bool reachable = false;
    for (final host in [Uri.parse(AppConfig.supabaseUrl).host, 'google.com']) {
      try {
        final addresses = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 2));
        reachable = addresses.any((address) => address.rawAddress.isNotEmpty);
      } catch (_) {}
      if (!mounted || version != _checkVersion) return;
      if (reachable) break;
    }
    if (state != reachable) state = reachable;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _periodicCheck?.cancel();
    super.dispose();
  }
}

final isOnlineProvider =
    StateNotifierProvider<NetworkStatusNotifier, bool>((ref) {
  return NetworkStatusNotifier();
});
