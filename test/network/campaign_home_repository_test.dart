import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/core/network/api_client.dart';
import 'package:super_app/core/network/models/base_response.dart';
import 'package:super_app/core/network/repository/base_repository.dart';
import 'package:super_app/core/network/repository/campaign_home_repository.dart';
import 'package:super_app/core/services/prefs_service.dart';
import 'package:super_app/features/auth/login_screen.dart';
import 'package:super_app/features/campaign/campaign_home_screen.dart';
import 'package:super_app/features/splash/splash_screen.dart';
import 'package:super_app/main.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Future<void>? cancelFuture,
  ) _handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

class _TestRepository extends BaseRepository {
  _TestRepository({required super.apiClient});
}

class _PendingCampaignHomeRepository extends CampaignHomeRepository {
  _PendingCampaignHomeRepository(this._completer)
      : super(apiClient: ApiClient(baseUrl: 'https://example.com'));

  final Completer<BaseResponse<List<CampaignHomeItem>>> _completer;

  @override
  Future<BaseResponse<List<CampaignHomeItem>>> getCampaignHome() =>
      _completer.future;
}

class _FixedCampaignHomeRepository extends CampaignHomeRepository {
  _FixedCampaignHomeRepository(this._response)
      : super(apiClient: ApiClient(baseUrl: 'https://example.com'));

  final BaseResponse<List<CampaignHomeItem>> _response;

  @override
  Future<BaseResponse<List<CampaignHomeItem>>> getCampaignHome() async =>
      _response;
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
    dotenv.testLoad(
      fileInput: '''
ENVIRONMENT=development
AUTH_USE_COOKIE=false
CAMPAIGN_API_URL=https://api.example.com/campaign/
''',
    );
  });

  group('BaseRepository.fetchWithCloudflareRetry', () {
    test('does not retry transport/timeout DioExceptions', () async {
      final client = ApiClient(baseUrl: 'https://api.example.com');
      final repo = _TestRepository(apiClient: client);
      var attempts = 0;

      await expectLater(
        repo.fetchWithCloudflareRetry(
          () async {
            attempts++;
            throw DioException(
              requestOptions: RequestOptions(path: '/campaign'),
              type: DioExceptionType.connectionTimeout,
            );
          },
          apiName: 'TestTimeout',
          maxRetries: 3,
          retryDelayMs: 1,
        ),
        throwsA(isA<DioException>()),
      );

      expect(attempts, 1);
    });

    test('retries Cloudflare HTML challenge and returns subsequent JSON response', () async {
      final client = ApiClient(baseUrl: 'https://api.example.com');
      final repo = _TestRepository(apiClient: client);
      var attempts = 0;

      final response = await repo.fetchWithCloudflareRetry(
        () async {
          attempts++;
          if (attempts == 1) {
            return Response(
              requestOptions: RequestOptions(path: '/banner'),
              statusCode: 200,
              headers: Headers.fromMap({
                Headers.contentTypeHeader: ['text/html; charset=utf-8'],
              }),
              data: '<html><body>Checking your browser...</body></html>',
            );
          }
          return Response(
            requestOptions: RequestOptions(path: '/banner'),
            statusCode: 200,
            headers: Headers.fromMap({
              Headers.contentTypeHeader: [Headers.jsonContentType],
            }),
            data: const {'ok': true},
          );
        },
        apiName: 'TestCloudflare',
        maxRetries: 3,
        retryDelayMs: 1,
      );

      expect(attempts, 2);
      expect(response.statusCode, 200);
      expect(response.data, const {'ok': true});
    });
  });

  group('CampaignHomeRepository', () {
    test('fails fast when server hangs and does not retry or send auth header', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'secret-token',
      );
      var cancelled = false;
      final adapter = _StubAdapter((options, cancelFuture) {
        final completer = Completer<ResponseBody>();
        cancelFuture?.then((_) {
          cancelled = true;
          if (!completer.isCompleted) {
            completer.completeError(
              DioException.requestCancelled(
                requestOptions: options,
                reason: 'cancelled',
              ),
            );
          }
        });
        return completer.future;
      });
      client.dio.httpClientAdapter = adapter;

      final repo = CampaignHomeRepository(
        apiClient: client,
        requestTimeout: const Duration(milliseconds: 80),
      );

      final stopwatch = Stopwatch()..start();
      final result = await repo.getCampaignHome();
      stopwatch.stop();

      expect(result.success, isFalse);
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.headers['Authorization'], isNull);
      expect(adapter.requests.single.extra['noRetry'], isTrue);
      expect(adapter.requests.single.extra['skipAuth'], isTrue);
      expect(adapter.requests.single.cancelToken?.isCancelled, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(cancelled, isTrue);
      expect(stopwatch.elapsedMilliseconds, lessThan(1500));
    });

    test('fails fast on connectionTimeout without RetryInterceptor loop', () async {
      final client = ApiClient(baseUrl: 'https://api.example.com');
      final adapter = _StubAdapter((options, _) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        );
      });
      client.dio.httpClientAdapter = adapter;

      final repo = CampaignHomeRepository(
        apiClient: client,
        requestTimeout: const Duration(seconds: 2),
      );

      final result = await repo.getCampaignHome();

      expect(result.success, isFalse);
      expect(adapter.requests.length, 1);
    });

    test('parses home campaign items on 200 response', () async {
      final client = ApiClient(baseUrl: 'https://api.example.com');
      final adapter = _StubAdapter((_, _) async {
        return _jsonResponse(200, {
          'home': [
            {
              'media_url': 'https://cdn.example.com/promo.jpg',
              'title': 'Promo',
              'subtitle': 'Welcome',
              'url': 'https://example.com',
            },
          ],
        });
      });
      client.dio.httpClientAdapter = adapter;

      final repo = CampaignHomeRepository(apiClient: client);
      final result = await repo.getCampaignHome();

      expect(result.success, isTrue);
      expect(result.data, hasLength(1));
      expect(result.data!.first.title, 'Promo');
      expect(adapter.requests.length, 1);
    });
  });

  group('CampaignHomeScreen', () {
    testWidgets('hides loading UI, skips on tap, and calls onComplete once', (tester) async {
      final completer = Completer<BaseResponse<List<CampaignHomeItem>>>();
      var completeCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campaignHomeRepositoryProvider.overrideWithValue(
              _PendingCampaignHomeRepository(completer),
            ),
          ],
          child: MaterialApp(
            home: CampaignHomeScreen(
              onComplete: () => completeCalls++,
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.byType(CampaignHomeScreen));
      await tester.pump();
      expect(completeCalls, 1);

      // Subsequent error completion must not trigger onComplete a second time.
      completer.complete(BaseResponse.error(message: 'timeout'));
      await tester.pump();
      await tester.pump();
      expect(completeCalls, 1);
    });

    testWidgets('skips CampaignHomeScreen completely from SplashScreen when campaign API fails', (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      dotenv.testLoad(
        fileInput: '''
ENVIRONMENT=development
APP_NAME=Super App Test
ENABLE_SPLASH_SCREEN=true
SPLASH_DURATION=1
SPLASH_BACKGROUND=
REMOTE_CONFIG_ENABLE=false
ENABLE_GOOGLE_LOGIN=false
AUTH_LOGIN_WITH_USERNAME_AND_PASSWORD_ENABLE=true
''',
      );
      await PrefsService.initialize();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campaignHomeRepositoryProvider.overrideWithValue(
              _FixedCampaignHomeRepository(
                BaseResponse.error(message: 'Connection timed out'),
              ),
            ),
          ],
          child: const SuperApp(),
        ),
      );
      await tester.pump();

      expect(find.byType(SplashScreen), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.byType(CampaignHomeScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('shows CampaignHomeScreen from SplashScreen when campaign API returns items', (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      dotenv.testLoad(
        fileInput: '''
ENVIRONMENT=development
APP_NAME=Super App Test
ENABLE_SPLASH_SCREEN=true
SPLASH_DURATION=0
SPLASH_BACKGROUND=
REMOTE_CONFIG_ENABLE=false
ENABLE_GOOGLE_LOGIN=false
AUTH_LOGIN_WITH_USERNAME_AND_PASSWORD_ENABLE=true
''',
      );
      await PrefsService.initialize();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campaignHomeRepositoryProvider.overrideWithValue(
              _FixedCampaignHomeRepository(
                BaseResponse.success(
                  data: const [
                    CampaignHomeItem(
                      mediaUrl: '',
                      title: 'Welcome Campaign',
                      subtitle: 'Special Offer',
                      url: '',
                    ),
                  ],
                ),
              ),
            ),
          ],
          child: const SuperApp(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(CampaignHomeScreen), findsOneWidget);
      expect(find.text('Welcome Campaign'), findsOneWidget);
    });
  });
}
