import 'dart:async';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';

/// Retries [action] with exponential backoff — for writes that matter
/// (milestone approval, feedback submission, lead creation) where a
/// single dropped request on a flaky connection shouldn't just fail
/// silently. Does NOT retry on errors that are certain to fail again
/// (e.g. permission-denied) — only on things that look transient.
///
/// Waits for connectivity before even trying if the device is currently
/// offline, rather than burning through retry attempts against a network
/// that isn't there.
class RetryPolicy {
  static Future<T> run<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 500),
    bool Function(Object error)? shouldRetry,
  }) async {
    await _waitForConnectivity();

    var attempt = 0;
    var delay = initialDelay;
    Object? lastError;

    while (attempt < maxAttempts) {
      try {
        return await action();
      } catch (e) {
        lastError = e;
        final retryable = shouldRetry?.call(e) ?? _defaultShouldRetry(e);
        attempt++;
        if (!retryable || attempt >= maxAttempts) {
          rethrow;
        }
        // Exponential backoff with a little jitter so simultaneous
        // retries (e.g. after reconnecting) don't all land at once.
        final jitterMs = Random().nextInt(200);
        await Future.delayed(delay + Duration(milliseconds: jitterMs));
        delay *= 2;
      }
    }
    throw lastError ?? Exception('Retry failed with no error captured.');
  }

  static bool _defaultShouldRetry(Object error) {
    final message = error.toString().toLowerCase();
    // Don't retry things that will fail the same way every time.
    if (message.contains('permission-denied') ||
        message.contains('unauthenticated') ||
        message.contains('invalid-argument') ||
        message.contains('not-found')) {
      return false;
    }
    return true;
  }

  static Future<void> _waitForConnectivity() async {
    final connectivity = Connectivity();
    final result = await connectivity.checkConnectivity();
    if (!_isConnected(result)) {
      // Wait (briefly) for connectivity to come back rather than firing
      // a request that's guaranteed to fail right now.
      await connectivity.onConnectivityChanged
          .firstWhere(_isConnected)
          .timeout(const Duration(seconds: 8), onTimeout: () => result);
    }
  }

  static bool _isConnected(List<ConnectivityResult> results) {
    return results.any((r) => r != ConnectivityResult.none);
  }
}
