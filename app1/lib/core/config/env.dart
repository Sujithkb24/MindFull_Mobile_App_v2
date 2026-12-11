class Env {
  static const flavor = String.fromEnvironment('FLAVOR', defaultValue: 'dev');
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8000/api/v1');
  static const useEmulators =
      bool.fromEnvironment('USE_EMULATORS', defaultValue: true);
  static const emulatorHost =
      String.fromEnvironment('EMULATOR_HOST', defaultValue: '10.0.2.2');
  static bool get isProd => flavor == 'prod';
  static bool get isDev => flavor == 'dev';
}
