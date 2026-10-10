/// Mobile and desktop: the run is the process, so a plain static is exactly as
/// long-lived as the run. Riverpod can rebuild the notifier as often as it
/// likes without the flag resetting, which is the guard against a provider
/// re-initialisation being mistaken for a new session.
class SessionMarker {
  static bool _started = false;

  static bool hasStarted() => _started;

  static void markStarted() => _started = true;

  static void clear() => _started = false;
}
