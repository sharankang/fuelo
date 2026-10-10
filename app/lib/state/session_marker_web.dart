import 'package:web/web.dart' as web;

/// Web: sessionStorage is scoped to the browsing context, which is the closest
/// thing the browser has to a process. It survives a reload of the tab, so a
/// refresh keeps the pantry, and it dies with the tab, so opening the app fresh
/// starts a new session the way relaunching on a phone does.
///
/// Storage can throw when a browser blocks it, in private mode or behind a
/// cookie policy. Treating a failed read as "not started" keeps the old
/// behaviour of clearing on load, which is the safe direction to fail in: the
/// user sees ticks clear rather than keeping stale ones they no longer have.
class SessionMarker {
  static const _key = 'fuelo_session_started';

  static bool hasStarted() {
    try {
      return web.window.sessionStorage.getItem(_key) == '1';
    } catch (_) {
      return false;
    }
  }

  static void markStarted() {
    try {
      web.window.sessionStorage.setItem(_key, '1');
    } catch (_) {
      // Nothing to do. The next launch simply starts a session again.
    }
  }

  static void clear() {
    try {
      web.window.sessionStorage.removeItem(_key);
    } catch (_) {
      // See markStarted.
    }
  }
}
