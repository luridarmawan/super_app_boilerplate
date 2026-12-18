import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_app/core/l10n/app_localizations.dart';
import 'package:super_app/core/network/api_client.dart';
import 'package:super_app/core/network/models/base_response.dart';
import 'package:super_app/core/network/repository/article_repository.dart';
import 'package:super_app/core/network/repository/banner_repository.dart';
import 'package:super_app/features/dashboard/widgets/article_list.dart';
import 'package:super_app/features/dashboard/widgets/article_recommendation.dart';
import 'package:super_app/features/dashboard/widgets/banner_carousel.dart';

class _HangingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    final completer = Completer<ResponseBody>();
    cancelFuture?.then((_) {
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
  }

  @override
  void close({bool force = false}) {}
}

class _FixedBannerRepository extends BannerRepository {
  _FixedBannerRepository(this._response)
      : super(apiClient: ApiClient(baseUrl: 'https://example.com'));

  final BaseResponse<List<BannerModel>> _response;

  @override
  Future<BaseResponse<List<BannerModel>>> getBanners() async => _response;
}

class _FixedArticleRepository extends ArticleRepository {
  _FixedArticleRepository({
    required this.articlesResponse,
    required this.recommendedResponse,
  }) : super(apiClient: ApiClient(baseUrl: 'https://example.com'));

  final BaseResponse<List<ArticleModel>> articlesResponse;
  final BaseResponse<List<ArticleModel>> recommendedResponse;

  @override
  Future<BaseResponse<List<ArticleModel>>> getArticles() async =>
      articlesResponse;

  @override
  Future<BaseResponse<List<ArticleModel>>> getRecommendedArticles() async =>
      recommendedResponse;
}

Widget _wrapWithMaterial(Widget child, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: const Locale('en', 'US'),
      supportedLocales: const [Locale('en', 'US')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    ),
  );
}

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput: '''
ENVIRONMENT=development
AUTH_USE_COOKIE=false
BANNER_API_URL=https://api.example.com/banner/
ARTICLE_LAST_API_URL=https://api.example.com/last_article/
ARTICLE_RECOMMENDATION_API_URL=https://api.example.com/article-random/
''',
    );
  });

  group('BannerRepository & ArticleRepository fail-fast timeouts', () {
    test('BannerRepository fails fast when server hangs without retry or auth', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'secret-token',
      );
      final adapter = _HangingAdapter();
      client.dio.httpClientAdapter = adapter;

      final repo = BannerRepository(
        apiClient: client,
        requestTimeout: const Duration(milliseconds: 80),
      );

      final result = await repo.getBanners();

      expect(result.success, isFalse);
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.headers['Authorization'], isNull);
      expect(adapter.requests.single.extra['noRetry'], isTrue);
      expect(adapter.requests.single.extra['skipAuth'], isTrue);
      expect(adapter.requests.single.cancelToken?.isCancelled, isTrue);
    });

    test('ArticleRepository fails fast when server hangs for latest and recommended', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        getAccessToken: () async => 'secret-token',
      );
      final adapter = _HangingAdapter();
      client.dio.httpClientAdapter = adapter;

      final repo = ArticleRepository(
        apiClient: client,
        requestTimeout: const Duration(milliseconds: 80),
      );

      final latest = await repo.getArticles();
      final recommended = await repo.getRecommendedArticles();

      expect(latest.success, isFalse);
      expect(recommended.success, isFalse);
      expect(adapter.requests.length, 2);
      for (final req in adapter.requests) {
        expect(req.headers['Authorization'], isNull);
        expect(req.extra['noRetry'], isTrue);
        expect(req.extra['skipAuth'], isTrue);
        expect(req.cancelToken?.isCancelled, isTrue);
      }
    });
  });

  group('Dashboard content widgets hide when API fails or returns empty', () {
    testWidgets('BannerCarouselFromApi hides on error and empty data', (tester) async {
      await tester.pumpWidget(
        _wrapWithMaterial(
          const BannerCarouselFromApi(bottomSpacing: 24),
          [
            bannerRepositoryProvider.overrideWithValue(
              _FixedBannerRepository(BaseResponse.error(message: 'timeout')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BannerCarousel), findsNothing);
      expect(find.text('Offline Mode'), findsNothing);
      expect(tester.getSize(find.byType(BannerCarouselFromApi)).height, 0);

      await tester.pumpWidget(
        _wrapWithMaterial(
          const BannerCarouselFromApi(bottomSpacing: 24),
          [
            bannerRepositoryProvider.overrideWithValue(
              _FixedBannerRepository(BaseResponse.success(data: const [])),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BannerCarousel), findsNothing);
      expect(tester.getSize(find.byType(BannerCarouselFromApi)).height, 0);
    });

    testWidgets('ArticleListFromApi and ArticleRecommendation hide on error and empty data', (tester) async {
      await tester.pumpWidget(
        _wrapWithMaterial(
          const Column(
            children: [
              ArticleListFromApi(
                title: 'Latest News',
                isHorizontal: true,
                bottomSpacing: 24,
              ),
              ArticleRecommendation(),
            ],
          ),
          [
            articleRepositoryProvider.overrideWithValue(
              _FixedArticleRepository(
                articlesResponse: BaseResponse.error(message: 'timeout'),
                recommendedResponse: BaseResponse.error(message: 'timeout'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ArticleList), findsNothing);
      expect(find.text('Latest News'), findsNothing);
      expect(find.text('Failed to load articles'), findsNothing);
      expect(find.text('Failed to load recommendations'), findsNothing);
      expect(tester.getSize(find.byType(ArticleListFromApi)).height, 0);
      expect(tester.getSize(find.byType(ArticleRecommendation)).height, 0);
    });

    testWidgets('ArticleListFromApi and ArticleRecommendation render when data is available', (tester) async {
      const sample = [
        ArticleModel(
          id: '1',
          title: 'Archery Championship',
          slug: 'archery-championship',
        ),
      ];

      await tester.pumpWidget(
        _wrapWithMaterial(
          const Column(
            children: [
              ArticleListFromApi(
                title: 'Latest News',
                isHorizontal: true,
                bottomSpacing: 24,
              ),
              ArticleRecommendation(),
            ],
          ),
          [
            articleRepositoryProvider.overrideWithValue(
              _FixedArticleRepository(
                articlesResponse: BaseResponse.success(data: sample),
                recommendedResponse: BaseResponse.success(data: sample),
              ),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(ArticleList), findsNWidgets(2));
      expect(find.text('Latest News'), findsOneWidget);
      expect(find.text('Archery Championship'), findsNWidgets(2));
    });
  });
}
