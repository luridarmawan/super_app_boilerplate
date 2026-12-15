import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/token_refresh_service.dart';
import '../config/app_config.dart';
import '../constants/app_info.dart';
import 'api_config.dart';
import 'cookie/cookie_manager.dart';
import 'interceptors/auth_interceptor.dart';
import 'interceptors/logging_interceptor.dart';
import 'interceptors/error_interceptor.dart';

/// API Client
/// Centralized Dio instance with pre-configured interceptors
class ApiClient {
  late final Dio _dio;
  final TokenStorage _tokenStorage;
  final Future<String?> Function()? _getAccessToken;
  final Future<String?> Function()? _refreshAccessToken;

  Dio get dio => _dio;

  ApiClient({
    String? baseUrl,
    TokenStorage? tokenStorage,
    Future<String?> Function()? getAccessToken,
    Future<String?> Function()? refreshAccessToken,
    List<Interceptor>? additionalInterceptors,
    void Function()? onUnauthorized,
  })  : _tokenStorage = tokenStorage ?? InMemoryTokenStorage(),
        _getAccessToken = getAccessToken,
        _refreshAccessToken = refreshAccessToken {
    _dio = _createDio(
      baseUrl: baseUrl,
      onUnauthorized: onUnauthorized,
    );

    // Add additional interceptors if provided
    if (additionalInterceptors != null) {
      for (final interceptor in additionalInterceptors) {
        _dio.interceptors.add(interceptor);
      }
    }
  }

  Future<String?> _resolveAccessToken() async {
    final stored = await _tokenStorage.getAccessToken();
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    return _getAccessToken?.call();
  }

  Dio _createDio({
    String? baseUrl,
    void Function()? onUnauthorized,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? ApiConfig.fullBaseUrl,
        connectTimeout: Duration(milliseconds: ApiConfig.connectTimeout),
        receiveTimeout: Duration(milliseconds: ApiConfig.receiveTimeout),
        sendTimeout: Duration(milliseconds: ApiConfig.sendTimeout),
        headers: ApiConfig.defaultHeaders,
        responseType: ResponseType.json,
        // Keep 4xx (e.g. 400/403/404) readable by BaseRepository, but reject 401
        // so AuthInterceptor.onError can refresh tokens and retry.
        validateStatus: (status) =>
            status != null && status < 500 && status != 401,
      ),
    );

    // Add interceptors in order
    // 1. Cookie interceptor (if enabled via AUTH_USE_COOKIE=true)
    if (AppInfo.authUseCookie) {
      final cookieInterceptor = CookieManager.instance.createInterceptor();
      if (cookieInterceptor != null) {
        dio.interceptors.add(cookieInterceptor);
      }
    }

    // 2. Timing interceptor (records start time)
    dio.interceptors.add(RequestTimingInterceptor());

    // 3. Common headers interceptor
    dio.interceptors.add(CommonHeadersInterceptor());

    // 4. Auth interceptor
    dio.interceptors.add(
      AuthInterceptor(
        dio: dio,
        getToken: _resolveAccessToken,
        refreshToken: _refreshAccessToken,
        onUnauthorized: onUnauthorized,
      ),
    );

    // 5. Retry interceptor
    dio.interceptors.add(
      RetryInterceptor(
        dio: dio,
        maxRetries: 3,
      ),
    );

    // 6. Error interceptor
    dio.interceptors.add(ErrorInterceptor());

    // 7. Logging interceptor (should be last to capture final request/response)
    dio.interceptors.add(
      LoggingInterceptor(
        enableLogging: ApiConfig.enableLogging,
      ),
    );

    return dio;
  }

  /// Token storage access
  TokenStorage get tokenStorage => _tokenStorage;

  /// Save tokens after successful login
  Future<void> saveTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    await _tokenStorage.saveTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  /// Clear tokens on logout
  Future<void> clearTokens() async {
    await _tokenStorage.clearTokens();
  }

  /// Clear all cookies (if cookie management is enabled)
  Future<void> clearCookies() async {
    if (AppInfo.authUseCookie) {
      await CookieManager.instance.clearCookies();
    }
  }

  /// Cancel all pending requests
  void cancelAllRequests([CancelToken? cancelToken]) {
    cancelToken?.cancel('Cancelled by user');
  }
}

/// API Client Provider
/// Provides a singleton instance of ApiClient through Riverpod, wired to
/// [authServiceProvider] for access tokens/refresh and [TokenRefreshService] for auto-logout.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: EnvironmentConfig.current.baseUrl,
    getAccessToken: () async => ref.read(authServiceProvider).accessToken,
    refreshAccessToken: () => ref.read(authServiceProvider).refreshAccessToken(),
    onUnauthorized: () {
      if (kDebugMode) {
        debugPrint('[ApiClient] 401 Unauthorized after refresh - expiring session');
      }
      TokenRefreshService.instance.expireSession();
    },
  );
});

/// Dio Provider
/// Direct access to Dio instance if needed
final dioProvider = Provider<Dio>((ref) {
  return ref.watch(apiClientProvider).dio;
});

/// Cookie Manager Provider
/// Access to cookie manager for modules that need cookie data
final cookieManagerProvider = Provider<CookieManager>((ref) {
  return CookieManager.instance;
});

