import 'package:flutter/foundation.dart' show kIsWeb;

/// Single source of truth for the backend address.
///
/// The right address depends on where the app is running, which is why this is
/// chosen by platform rather than being one constant:
///
///   web       A browser on this Mac reaches the backend on localhost directly.
///             No LAN IP, and no macOS firewall exception, because nothing
///             crosses the network boundary.
///   emulator  An Android emulator reaches the Mac's localhost at 10.0.2.2.
///   phone     A physical phone must use the Mac's LAN IP, with phone and Mac
///             on the same Wi-Fi and uvicorn bound to 0.0.0.0. On a phone
///             `localhost` means the phone itself, which is the classic trap.
///
/// Port 8010, not 8000: on this Mac port 8000 is held by an unrelated SSH
/// tunnel, so Fuelo moved off it. Run uvicorn with --port 8010, or use
/// docker compose, which publishes 8010 already.
///
/// Override any of it at run time with:
///   flutter run --dart-define=FUELO_API_BASE_URL=http://host:8010
class ApiConfig {
  const ApiConfig._();

  static const int port = 8010;

  /// Loopback as seen by a browser on the machine running the backend.
  static const String webBaseUrl = 'http://localhost:$port';

  /// Loopback as seen from an Android emulator.
  static const String emulatorBaseUrl = 'http://10.0.2.2:$port';

  /// The Mac's LAN IP. Find it with: ipconfig getifaddr en0
  static const String lanBaseUrl = 'http://192.168.3.94:$port';

  /// Which address mobile builds use. Flip to emulatorBaseUrl for the emulator.
  /// Web ignores this entirely.
  static const String _mobileBaseUrl = lanBaseUrl;

  static const String _override = String.fromEnvironment('FUELO_API_BASE_URL');

  /// An explicit --dart-define always wins, so a one-off run needs no edit here.
  static String get baseUrl {
    if (_override.isNotEmpty) return _override;
    return kIsWeb ? webBaseUrl : _mobileBaseUrl;
  }

  /// Shown on the auth and settings screens so it is obvious which backend the
  /// running build is pointed at.
  static String get describedTarget => kIsWeb ? 'web' : 'mobile';
}
