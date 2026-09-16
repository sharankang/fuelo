/// Single source of truth for the backend address.
///
/// The LAN-IP gotcha (docs/conventions.md): on a physical phone `localhost`
/// means the phone, not the Mac. So a real device must use the Mac's LAN IP,
/// with the phone and the Mac on the same Wi-Fi, and uvicorn bound to 0.0.0.0.
/// An Android emulator reaches the Mac's localhost at 10.0.2.2 instead.
///
/// Switching between the two is a one-line change here, or an override at run
/// time with: flutter run --dart-define=FUELO_API_BASE_URL=http://host:8000
class ApiConfig {
  const ApiConfig._();

  /// The Mac's LAN IP. Find it with: ipconfig getifaddr en0
  static const String lanBaseUrl = 'http://192.168.3.94:8000';

  /// Loopback as seen from an Android emulator.
  static const String emulatorBaseUrl = 'http://10.0.2.2:8000';

  /// Flip this to emulatorBaseUrl when running on an emulator instead of a phone.
  static const String _defaultBaseUrl = lanBaseUrl;

  static const String baseUrl = String.fromEnvironment(
    'FUELO_API_BASE_URL',
    defaultValue: _defaultBaseUrl,
  );
}
