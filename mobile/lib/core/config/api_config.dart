import 'package:flutter/foundation.dart';

/// Target backend environment for the SENTINEL-Ward mobile application.
enum ApiEnvironment { local, production }

/// Centralized REST API configuration for SENTINEL-Ward.
///
/// Holds all environment base URLs, API prefix, and timeout settings so no
/// endpoint service hardcodes host URLs directly.
class ApiConfig {
  const ApiConfig({
    required this.environment,
    required this.baseUrl,
    this.apiPrefix = defaultApiPrefix,
    this.requestTimeout = defaultRequestTimeout,
  });

  /// Local development backend URL (`http://127.0.0.1:3000`).
  const ApiConfig.local({this.requestTimeout = defaultRequestTimeout})
    : environment = ApiEnvironment.local,
      baseUrl = localBaseUrl,
      apiPrefix = defaultApiPrefix;

  /// Production Railway backend URL.
  const ApiConfig.production({this.requestTimeout = defaultRequestTimeout})
    : environment = ApiEnvironment.production,
      baseUrl = productionBaseUrl,
      apiPrefix = defaultApiPrefix;

  /// Resolves configuration from `--dart-define` flags, defaulting to the
  /// deployed Railway production backend while preserving explicit local overrides.
  factory ApiConfig.fromEnvironment() {
    const String envOverride = String.fromEnvironment('SENTINEL_API_ENV');
    const String urlOverride = String.fromEnvironment('SENTINEL_API_BASE_URL');

    return ApiConfig.resolve(
      envOverride: envOverride,
      urlOverride: urlOverride,
    );
  }

  /// Resolves an [ApiConfig] from explicit environment and base URL overrides.
  ///
  /// Defaults to [ApiEnvironment.production] (`https://miniproject-new-production.up.railway.app`)
  /// so debug, profile, and release Android builds reach the deployed Railway
  /// backend out of the box. Local development (`http://127.0.0.1:3000`) can
  /// be selected via `--dart-define=SENTINEL_API_ENV=local` or
  /// `--dart-define=SENTINEL_API_BASE_URL=...`.
  @visibleForTesting
  factory ApiConfig.resolve({
    String envOverride = '',
    String urlOverride = '',
  }) {
    final normalizedEnv = envOverride.trim().toLowerCase();
    final normalizedUrl = urlOverride.trim();

    final ApiEnvironment resolvedEnv;
    if (normalizedEnv == 'local') {
      resolvedEnv = ApiEnvironment.local;
    } else if (normalizedEnv == 'production') {
      resolvedEnv = ApiEnvironment.production;
    } else if (normalizedUrl.isNotEmpty && _looksLocalUrl(normalizedUrl)) {
      resolvedEnv = ApiEnvironment.local;
    } else {
      resolvedEnv = ApiEnvironment.production;
    }

    final String resolvedUrl = normalizedUrl.isNotEmpty
        ? _stripTrailingSlash(normalizedUrl)
        : (resolvedEnv == ApiEnvironment.production
              ? productionBaseUrl
              : localBaseUrl);

    final parsedResolved = Uri.tryParse(resolvedUrl);
    final allowsLocalHttp =
        !kReleaseMode &&
        resolvedEnv == ApiEnvironment.local &&
        _looksLocalUrl(resolvedUrl);
    final scheme = parsedResolved?.scheme.toLowerCase();
    if (parsedResolved == null ||
        parsedResolved.host.isEmpty ||
        parsedResolved.userInfo.isNotEmpty ||
        parsedResolved.hasQuery ||
        parsedResolved.hasFragment ||
        (scheme != 'https' && !(allowsLocalHttp && scheme == 'http'))) {
      throw ArgumentError.value(
        resolvedUrl,
        'urlOverride',
        'API base URL must be an HTTPS origin or a local HTTP URL in a development build.',
      );
    }

    return ApiConfig(environment: resolvedEnv, baseUrl: resolvedUrl);
  }

  static bool _looksLocalUrl(String url) {
    final parsed = Uri.tryParse(url);
    final host = parsed?.host.toLowerCase() ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '10.0.2.2';
  }

  static const String localBaseUrl = 'http://127.0.0.1:3000';
  static const String productionBaseUrl =
      'https://miniproject-new-production.up.railway.app';
  static const String defaultApiPrefix = '/api';
  static const String defaultWebSocketPath = '/ws';
  static const Duration defaultRequestTimeout = Duration(seconds: 15);

  final ApiEnvironment environment;
  final String baseUrl;
  final String apiPrefix;
  final Duration requestTimeout;

  /// Builds a normalized [Uri] under `<baseUrl><apiPrefix><path>`.
  Uri buildUri(String path, {Map<String, String>? queryParameters}) {
    final normalizedBase = _stripTrailingSlash(baseUrl);
    final normalizedPrefix = apiPrefix.startsWith('/')
        ? apiPrefix
        : '/$apiPrefix';
    final normalizedPath = path.startsWith('/') ? path : '/$path';

    final uri = Uri.parse('$normalizedBase$normalizedPrefix$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: queryParameters);
  }

  /// Builds the WebSocket endpoint [Uri] (`ws://.../ws` or `wss://.../ws`).
  Uri buildWebSocketUri([String path = defaultWebSocketPath]) {
    final httpUri = Uri.parse(_stripTrailingSlash(baseUrl));
    final String wsScheme = switch (httpUri.scheme.toLowerCase()) {
      'https' || 'wss' => 'wss',
      _ => 'ws',
    };
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return httpUri.replace(
      scheme: wsScheme,
      path: normalizedPath,
      queryParameters: null,
    );
  }

  static String _stripTrailingSlash(String value) {
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }
}
