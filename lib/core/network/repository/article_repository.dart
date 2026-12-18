import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api_client.dart';
import '../api_config.dart';
import '../repository/base_repository.dart';
import '../models/base_response.dart';
import '../../constants/app_info.dart';
import '../../utils/html_utils.dart';

/// Article Model
/// Model untuk data artikel dari API
class ArticleModel {
  final String id;
  final String title;
  final String? excerpt;
  final String? imageUrl;
  final String? author;
  final DateTime? publishedAt;
  final String? category;
  final String? slug;

  const ArticleModel({
    required this.id,
    required this.title,
    this.excerpt,
    this.imageUrl,
    this.author,
    this.publishedAt,
    this.category,
    this.slug,
    this.content,
    this.prev,
    this.next,
    this.related,
  });

  final String? content;
  final ArticleModel? prev;
  final ArticleModel? next;
  final List<ArticleModel>? related;

  /// Parse from JSON
  factory ArticleModel.fromJson(Map<String, dynamic> json) {
    final rawExcerpt = json['excerpt'] as String?;
    final rawCategory = json['category'] as String?;
    return ArticleModel(
      id: json['id']?.toString() ?? '',
      title: unescapeHtml(json['title'] as String? ?? ''),
      excerpt: rawExcerpt != null ? unescapeHtml(rawExcerpt) : null,
      imageUrl: json['imageUrl'] as String?,
      author: json['author'] as String?,
      publishedAt: json['publishedAt'] != null
          ? DateTime.tryParse(json['publishedAt'] as String)
          : null,
      category: rawCategory != null ? unescapeHtml(rawCategory) : null,
      slug: json['slug'] as String?,
      content: json['content'] as String?,
      prev: json['prev'] is Map<String, dynamic> ? ArticleModel.fromJson(json['prev'] as Map<String, dynamic>) : null,
      next: json['next'] is Map<String, dynamic> ? ArticleModel.fromJson(json['next'] as Map<String, dynamic>) : null,
      related: (json['related'] is List)
          ? (json['related'] as List)
              .whereType<Map<String, dynamic>>()
              .map((i) => ArticleModel.fromJson(i))
              .toList()
          : null,
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'excerpt': excerpt,
        'imageUrl': imageUrl,
        'author': author,
        'publishedAt': publishedAt?.toIso8601String(),
        'category': category,
        'slug': slug,
        'content': content,
        'prev': prev?.toJson(),
        'next': next?.toJson(),
        'related': related?.map((r) => r.toJson()).toList(),
      };
}

/// Article Repository
/// Repository untuk mengambil data artikel dari API
class ArticleRepository extends BaseRepository {
  /// Base URL untuk API artikel
  /// Configured via ARTICLE_API_URL in .env file
  static String get _articleLastApiUrl => AppInfo.articleLastApiURL;

  /// Timeout singkat agar widget artikel di dashboard gagal cepat bila API
  /// tidak bisa diakses.
  static const Duration defaultRequestTimeout = Duration(seconds: 5);

  final Duration requestTimeout;

  ArticleRepository({
    required super.apiClient,
    this.requestTimeout = defaultRequestTimeout,
  });

  Future<Response> _fetchPublicContent(
    String url, {
    required String apiName,
  }) {
    final cancelToken = CancelToken();
    return fetchWithCloudflareRetry(
      () => dio.get(
        url,
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: requestTimeout,
          receiveTimeout: requestTimeout,
          headers: {
            'User-Agent': ApiConfig.browserUserAgent,
            'Accept': 'application/json, text/plain, */*',
            'Accept-Language': 'en-US,en;q=0.9,id;q=0.8',
          },
          extra: const {
            'skipAuth': true,
            'noRetry': true,
          },
        ),
      ),
      apiName: apiName,
      maxRetries: 1,
    ).timeout(
      requestTimeout,
      onTimeout: () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('$apiName request timed out');
        }
        throw TimeoutException(
          '$apiName request timed out after ${requestTimeout.inMilliseconds}ms',
          requestTimeout,
        );
      },
    );
  }

  /// Ambil semua artikel
  ///
  /// Contoh penggunaan:
  /// ```dart
  /// final response = await articleRepository.getArticles();
  /// if (response.success && response.data != null) {
  ///   for (final article in response.data!) {
  ///     print(article.title);
  ///   }
  /// }
  /// ```
  Future<BaseResponse<List<ArticleModel>>> getArticles() async {
    try {
      final url = _articleLastApiUrl.trim();
      if (url.isEmpty) {
        return BaseResponse.success(data: const <ArticleModel>[]);
      }

      final response = await _fetchPublicContent(url, apiName: 'Article');

      if (response.statusCode == 200 && response.data != null) {
        final List<ArticleModel> articles = [];

        // Parse response (array langsung)
        if (response.data is List) {
          for (final item in response.data) {
            if (item is Map<String, dynamic>) {
              articles.add(ArticleModel.fromJson(item));
            }
          }
        }

        return BaseResponse.success(
          data: articles,
          statusCode: response.statusCode,
        );
      }

      return BaseResponse.error(
        message: 'Failed to fetch articles',
        statusCode: response.statusCode,
      );
    } catch (e) {
      return BaseResponse.error(
        message: 'Error fetching articles: ${e.toString()}',
      );
    }
  }

  /// Ambil artikel berdasarkan ID
  Future<BaseResponse<ArticleModel>> getArticleById(String id) async {
    try {
      final response = await getArticles();

      if (response.success && response.data != null) {
        final article = response.data!.firstWhere(
          (a) => a.id == id,
          orElse: () => throw Exception('Article not found'),
        );
        return BaseResponse.success(data: article);
      }

      return BaseResponse.error(message: 'Article not found');
    } catch (e) {
      return BaseResponse.error(message: e.toString());
    }
  }

  /// Ambil detail artikel berdasarkan slug
  Future<BaseResponse<ArticleModel>> getArticleBySlug(String slug) async {
    try {
      final url = AppInfo.articleApiURL.replaceAll('{slug}', slug).trim();
      if (url.isEmpty) {
        return BaseResponse.error(message: 'Article URL is not configured');
      }

      final response = await _fetchPublicContent(url, apiName: 'Article Detail');

      if (response.statusCode == 200 && response.data != null) {
        dynamic data = response.data;
        
        // Handle if response is wrapped in a "data" field
        if (data is Map<String, dynamic> && data.containsKey('data')) {
          data = data['data'];
        }
        
        // Handle if response is a list (take first item)
        if (data is List && data.isNotEmpty) {
          data = data.first;
        }

        if (data is Map<String, dynamic>) {
          return BaseResponse.success(
            data: ArticleModel.fromJson(data),
            statusCode: response.statusCode,
          );
        }
      }

      return BaseResponse.error(
        message: 'Failed to fetch article detail',
        statusCode: response.statusCode,
      );
    } catch (e) {
      return BaseResponse.error(
        message: 'Error fetching article detail: ${e.toString()}',
      );
    }
  }

  /// Ambil artikel rekomendasi
  Future<BaseResponse<List<ArticleModel>>> getRecommendedArticles() async {
    try {
      final url = AppInfo.articleRecommendationApiURL.trim();
      if (url.isEmpty) {
        return BaseResponse.success(data: const <ArticleModel>[]);
      }

      final response = await _fetchPublicContent(
        url,
        apiName: 'Article Recommendation',
      );

      if (response.statusCode == 200 && response.data != null) {
        final List<ArticleModel> articles = [];

        if (response.data is List) {
          for (final item in response.data) {
            if (item is Map<String, dynamic>) {
              articles.add(ArticleModel.fromJson(item));
            }
          }
        }

        return BaseResponse.success(
          data: articles,
          statusCode: response.statusCode,
        );
      }

      return BaseResponse.error(
        message: 'Failed to fetch recommended articles',
        statusCode: response.statusCode,
      );
    } catch (e) {
      return BaseResponse.error(
        message: 'Error fetching recommended articles: ${e.toString()}',
      );
    }
  }

  /// Ambil artikel cover story
  Future<BaseResponse<List<ArticleModel>>> getCoverStoryArticles() async {
    try {
      final url = AppInfo.articleCoverApiURL.trim();
      if (url.isEmpty) {
        return BaseResponse.success(data: const <ArticleModel>[]);
      }

      final response = await _fetchPublicContent(
        url,
        apiName: 'Article Cover Story',
      );

      if (response.statusCode == 200 && response.data != null) {
        final List<ArticleModel> articles = [];

        if (response.data is List) {
          for (final item in response.data) {
            if (item is Map<String, dynamic>) {
              articles.add(ArticleModel.fromJson(item));
            }
          }
        }

        return BaseResponse.success(
          data: articles,
          statusCode: response.statusCode,
        );
      }

      return BaseResponse.error(
        message: 'Failed to fetch cover story articles',
        statusCode: response.statusCode,
      );
    } catch (e) {
      return BaseResponse.error(
        message: 'Error fetching cover story articles: ${e.toString()}',
      );
    }
  }
}

/// Article Repository Provider
/// Menggunakan Riverpod untuk dependency injection
final articleRepositoryProvider = Provider<ArticleRepository>((ref) {
  return ArticleRepository(apiClient: ref.watch(apiClientProvider));
});

/// Articles State Provider
/// StateNotifier untuk mengelola state artikel dengan loading, error, dan data
class ArticlesNotifier extends StateNotifier<AsyncValue<List<ArticleModel>>> {
  final ArticleRepository _repository;

  ArticlesNotifier(this._repository) : super(const AsyncValue.loading()) {
    // Auto-fetch saat provider dibuat
    fetchArticles();
  }

  /// Fetch articles dari API
  Future<void> fetchArticles() async {
    state = const AsyncValue.loading();

    final response = await _repository.getArticles();

    if (response.success && response.data != null) {
      state = AsyncValue.data(response.data!);
    } else {
      state = AsyncValue.error(
        response.message ?? 'Failed to fetch articles',
        StackTrace.current,
      );
    }
  }

  /// Refresh articles
  Future<void> refresh() async {
    await fetchArticles();
  }
}

/// Articles Provider
/// Provider untuk mengakses daftar artikel dengan auto-fetch
final articlesProvider =
    StateNotifierProvider<ArticlesNotifier, AsyncValue<List<ArticleModel>>>(
  (ref) => ArticlesNotifier(ref.watch(articleRepositoryProvider)),
);

/// Recommended Articles Notifier
class RecommendedArticlesNotifier extends StateNotifier<AsyncValue<List<ArticleModel>>> {
  final ArticleRepository _repository;

  RecommendedArticlesNotifier(this._repository) : super(const AsyncValue.loading()) {
    fetchArticles();
  }

  Future<void> fetchArticles() async {
    state = const AsyncValue.loading();
    final response = await _repository.getRecommendedArticles();

    if (response.success && response.data != null) {
      state = AsyncValue.data(response.data!);
    } else {
      state = AsyncValue.error(
        response.message ?? 'Failed to fetch recommended articles',
        StackTrace.current,
      );
    }
  }

  Future<void> refresh() async {
    await fetchArticles();
  }
}

/// Recommended Articles Provider
final recommendedArticlesProvider =
    StateNotifierProvider<RecommendedArticlesNotifier, AsyncValue<List<ArticleModel>>>(
  (ref) => RecommendedArticlesNotifier(ref.watch(articleRepositoryProvider)),
);

/// Article Detail Provider (Lazy Load)
final articleDetailProvider = FutureProvider.family<ArticleModel, String>((ref, slug) async {
  final repository = ref.watch(articleRepositoryProvider);
  final response = await repository.getArticleBySlug(slug);
  
  if (response.success && response.data != null) {
    return response.data!;
  }
  
  throw Exception(response.message ?? 'Failed to load article detail');
});

/// Cover Story Articles Notifier
class CoverStoryArticlesNotifier extends StateNotifier<AsyncValue<List<ArticleModel>>> {
  final ArticleRepository _repository;

  CoverStoryArticlesNotifier(this._repository) : super(const AsyncValue.loading()) {
    fetchArticles();
  }

  Future<void> fetchArticles() async {
    state = const AsyncValue.loading();
    final response = await _repository.getCoverStoryArticles();

    if (response.success && response.data != null) {
      state = AsyncValue.data(response.data!);
    } else {
      state = AsyncValue.error(
        response.message ?? 'Failed to fetch cover story articles',
        StackTrace.current,
      );
    }
  }

  Future<void> refresh() async {
    await fetchArticles();
  }
}

/// Cover Story Articles Provider
final coverStoryArticlesProvider =
    StateNotifierProvider<CoverStoryArticlesNotifier, AsyncValue<List<ArticleModel>>>(
  (ref) => CoverStoryArticlesNotifier(ref.watch(articleRepositoryProvider)),
);
