import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/network/api_client.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'ENVIRONMENT=development\nAUTH_USE_COOKIE=false\n');
  });

  group('ApiClient + AuthInterceptor 401 handling', () {
    test('refreshes token once on 401 and retries with new Bearer token', () async {
      var currentToken = 'expired-token';
      var refreshCalls = 0;
      var unauthorizedCalls = 0;

      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => currentToken,
        refreshAccessToken: () async {
          refreshCalls++;
          currentToken = 'fresh-token';
          return currentToken;
        },
        onUnauthorized: () => unauthorizedCalls++,
      );

      final adapter = _StubAdapter((options) async {
        final auth = options.headers['Authorization'];
        if (auth == 'Bearer fresh-token') {
          return _jsonResponse(200, {'ok': true});
        }
        return _jsonResponse(401, {'message': 'Token expired'});
      });
      client.dio.httpClientAdapter = adapter;

      final response = await client.dio.get('/v1/profile');

      expect(response.statusCode, 200);
      expect(refreshCalls, 1);
      expect(unauthorizedCalls, 0);
      expect(adapter.requests.length, 2);
      expect(adapter.requests[0].headers['Authorization'], 'Bearer expired-token');
      expect(adapter.requests[1].headers['Authorization'], 'Bearer fresh-token');
      expect(adapter.requests[1].baseUrl, 'https://api.example.com');
    });

    test('triggers onUnauthorized without looping when retried request still returns 401', () async {
      var refreshCalls = 0;
      var unauthorizedCalls = 0;

      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'old-token',
        refreshAccessToken: () async {
          refreshCalls++;
          return 'still-invalid-token';
        },
        onUnauthorized: () => unauthorizedCalls++,
      );

      final adapter = _StubAdapter((_) async => _jsonResponse(401, {'message': 'Unauthorized'}));
      client.dio.httpClientAdapter = adapter;

      await expectLater(client.dio.get('/v1/secret'), throwsA(isA<DioException>()));
      expect(refreshCalls, 1);
      expect(unauthorizedCalls, 1);
      expect(adapter.requests.length, 2);
    });

    test('triggers onUnauthorized when refresh returns null', () async {
      var unauthorizedCalls = 0;

      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'expired-token',
        refreshAccessToken: () async => null,
        onUnauthorized: () => unauthorizedCalls++,
      );

      final adapter = _StubAdapter((_) async => _jsonResponse(401, {'message': 'Unauthorized'}));
      client.dio.httpClientAdapter = adapter;

      await expectLater(client.dio.get('/v1/secret'), throwsA(isA<DioException>()));
      expect(unauthorizedCalls, 1);
      expect(adapter.requests.length, 1);
    });

    test('keeps 403/404 readable without triggering refresh and respects skipAuth', () async {
      var refreshCalls = 0;

      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'token-123',
        refreshAccessToken: () async {
          refreshCalls++;
          return 'new-token';
        },
      );

      final adapter = _StubAdapter((options) async {
        if (options.path == '/public') {
          return _jsonResponse(401, {'message': 'Unauthorized'});
        }
        return _jsonResponse(403, {'message': 'Forbidden'});
      });
      client.dio.httpClientAdapter = adapter;

      final forbidden = await client.dio.get('/v1/forbidden');
      expect(forbidden.statusCode, 403);
      expect(refreshCalls, 0);

      await expectLater(
        client.dio.get('/public', options: Options(extra: {'skipAuth': true})),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests.last.headers['Authorization'], isNull);
      expect(refreshCalls, 0);
    });
  });
}
