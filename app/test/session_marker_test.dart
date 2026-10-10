import 'package:flutter_test/flutter_test.dart';
import 'package:fuelo/state/session_marker.dart';

/// The rule these pin down is the one A4 states: ticks clear when a new session
/// begins, and moving around the app is not a new session. The marker is what
/// the AuthController asks, so testing the marker tests the decision.
///
/// This runs against the io implementation, where a run is a process. The web
/// implementation answers the same questions against sessionStorage, which is
/// scoped to the tab rather than the process.
void main() {
  setUp(SessionMarker.clear);

  test('a fresh run has not started a session', () {
    expect(SessionMarker.hasStarted(), isFalse);
  });

  test('a started session stays started across repeated checks', () {
    SessionMarker.markStarted();
    expect(SessionMarker.hasStarted(), isTrue);
    // Standing in for a provider rebuilding, a tab change or a refresh: asking
    // again must not flip the answer back.
    expect(SessionMarker.hasStarted(), isTrue);
  });

  test('signing out clears the marker so the next start is a new session', () {
    SessionMarker.markStarted();
    SessionMarker.clear();
    expect(SessionMarker.hasStarted(), isFalse);
  });
}
