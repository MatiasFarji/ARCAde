import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Estimates network time for the current setup, whose branches depend on ARCA.
final class ArcaRequestProgress extends ChangeNotifier {
  ArcaRequestProgress(this.expectedRequests);

  final int expectedRequests;
  static final _zoneKey = Object();
  static ArcaRequestProgress? get current =>
      Zone.current[_zoneKey] as ArcaRequestProgress?;

  Timer? _ticker;
  Stopwatch? _inFlight;
  int? _firstRequestMs;
  int _completed = 0;
  bool _running = false;

  double? get _estimatedRequests {
    final sample = _firstRequestMs;
    if (sample == null) return null;
    final elapsed = _inFlight?.elapsedMilliseconds ?? 0;
    return _completed + min(elapsed / sample, 0.95);
  }

  double? get fraction {
    final estimate = _estimatedRequests;
    return estimate == null ? null : min(estimate / expectedRequests, 0.95);
  }

  int? get remainingSeconds {
    final estimate = _estimatedRequests;
    final sample = _firstRequestMs;
    if (estimate == null || sample == null || estimate >= expectedRequests) {
      return null;
    }
    return max(1, ((expectedRequests - estimate) * sample / 1000).ceil());
  }

  Future<T> run<T>(Future<T> Function() action) async {
    _firstRequestMs = null;
    _completed = 0;
    _running = true;
    try {
      return await runZoned(action, zoneValues: {_zoneKey: this});
    } finally {
      _stop();
    }
  }

  Stopwatch requestStarted() {
    final watch = Stopwatch()..start();
    if (_running) {
      _inFlight = watch;
      _ticker ??= Timer.periodic(
        const Duration(milliseconds: 150),
        (_) => notifyListeners(),
      );
    }
    return watch;
  }

  void requestFinished(Stopwatch watch) {
    watch.stop();
    if (!_running) return;
    _firstRequestMs ??= max(1, watch.elapsedMilliseconds);
    _completed++;
    if (identical(_inFlight, watch)) {
      _inFlight = null;
      _ticker?.cancel();
      _ticker = null;
    }
    notifyListeners();
  }

  void _stop() {
    _running = false;
    _inFlight = null;
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
