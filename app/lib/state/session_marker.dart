/// Has this run of the app already started a pantry session?
///
/// See SessionMarker in the two conditional implementations beside this file.
///
/// A tick means "I have this right now" and is cleared when a new session
/// starts (docs/data-model.md). The trigger is POST /me/session/start, so the
/// question of when to call it is the question of what counts as a new session.
///
/// Two things must be true at once:
///   - a new login always starts a new session, so the ticks of the previous
///     user or the previous sitting never leak into it;
///   - moving around the app never does, which on web includes reloading the
///     page. A reload rebuilds every provider from scratch and used to look
///     exactly like a cold start, so a user who refreshed lost a pantry they
///     had just filled in.
///
/// The marker is what separates the two. It lives for as long as the run does
/// and no longer: a field on web, backed by sessionStorage so it survives a
/// reload of the same tab, and a plain static on mobile, where a process launch
/// is already a clean slate. Closing the tab or killing the app ends the run,
/// and the next start is a cold start again.
library;

export 'session_marker_io.dart' if (dart.library.js_interop) 'session_marker_web.dart';
