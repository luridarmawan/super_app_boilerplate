import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api_config.dart';

/// Auth Interceptor
/// Automatically adds authentication headers to all requests
/// Handles token refresh and 401 responses
class AuthInterceptor extends Interceptor {
  static const String _retriedExtraKey = '_authRetried';

  final Ref? ref;
  final Dio? dio;
  final Future<String?> Function()? getToken;
  final Future<String?> Function()? refreshToken;
  final VoidCallback? onUnauthorized;

  AuthInterceptor({
    this.ref,
    this.dio,
    this.getToken,
    this.refreshToken,
    this.onUnauthorized,
  });

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Skip auth for requests that don't need it
    if (options.extra['skipAuth'] == true) {
      return handler.next(options);
    }

    // Preserve explicit Authorization header on retried requests; otherwise load current token.
    final hasAuthHeader = options.headers['Authorization'] != null &&
        options.headers['Authorization'].toString().isNotEmpty;
    if (!hasAuthHeader && getToken != null) {
      final token = await getToken!();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }

    // Add default headers without clobbering explicit per-request headers (e.g. multipart Content-Type).
    ApiConfig.defaultHeaders.forEach((key, value) {
      options.headers.putIfAbsent(key, () => value);
    });

    handler.next(options);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final skipAuth = options.extra['skipAuth'] == true;
    final alreadyRetried = options.extra[_retriedExtraKey] == true;

    // Handle 401 Unauthorized (only once per request, and never for skipAuth calls)
    if (err.response?.statusCode == 401 && !skipAuth) {
      if (!alreadyRetried && refreshToken != null) {
        try {
          final newToken = await refreshToken!();
          if (newToken != null && newToken.isNotEmpty) {
            final retryOptions = options.copyWith(
              headers: Map<String, dynamic>.from(options.headers)
                ..['Authorization'] = 'Bearer $newToken',
              extra: Map<String, dynamic>.from(options.extra)
                ..[_retriedExtraKey] = true,
            );

            // Reuse the configured Dio instance when available so baseUrl, timeouts,
            // and cookie interceptors are preserved; the _retriedExtraKey flag prevents loops.
            final retryClient = dio ??
                Dio(
                  BaseOptions(
                    baseUrl: options.baseUrl,
                    connectTimeout: options.connectTimeout,
                    receiveTimeout: options.receiveTimeout,
                    sendTimeout: options.sendTimeout,
                    validateStatus: options.validateStatus,
                  ),
                );
            final response = await retryClient.fetch(retryOptions);
            return handler.resolve(response);
          }
        } on DioException catch (retryErr) {
          // If we used the fallback Dio (without this interceptor), notify unauthorized here.
          // When reusing `dio`, the inner onError already invoked onUnauthorized once.
          if (dio == null && retryErr.response?.statusCode == 401) {
            onUnauthorized?.call();
          }
          return handler.next(retryErr);
        } catch (_) {
          // Token refresh failed; fall through to onUnauthorized.
        }
      }

      // Call unauthorized callback
      onUnauthorized?.call();
    }

    handler.next(err);
  }
}

/// Token storage abstraction
abstract class TokenStorage {
  Future<String?> getAccessToken();
  Future<String?> getRefreshToken();
  Future<void> saveTokens({required String accessToken, String? refreshToken});
  Future<void> clearTokens();
}

/// Simple in-memory token storage (for demo/testing)
/// Replace with SharedPreferences or secure storage in production
class InMemoryTokenStorage implements TokenStorage {
  String? _accessToken;
  String? _refreshToken;

  @override
  Future<String?> getAccessToken() async => _accessToken;

  @override
  Future<String?> getRefreshToken() async => _refreshToken;

  @override
  Future<void> saveTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  @override
  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
  }
}
