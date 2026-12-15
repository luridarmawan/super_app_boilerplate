import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/auth/auth_interface.dart';
import 'package:super_app/core/auth/wordpress_jwt_helper.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('WordPressJwtHelper', () {
    test('detects WordPress REST and Simple JWT Login URLs and extracts base URL', () {
      expect(
        WordPressJwtHelper.isWordPressApi('https://site.id/wp-json/simple-jwt-login/v1/auth'),
        isTrue,
      );
      expect(
        WordPressJwtHelper.isWordPressApi('https://site.id/?rest_route=/simple-jwt-login/v1/auth'),
        isTrue,
      );
      expect(
        WordPressJwtHelper.isWordPressApi('https://api.example.com/v1/auth/login'),
        isFalse,
      );
      expect(
        WordPressJwtHelper.getWordPressBaseUrl('https://site.id/blog/wp-json/jwt-login/v1/auth'),
        'https://site.id/blog',
      );
    });

    test('generateSecurePassword produces strong, non-repeating random passwords', () {
      final p1 = WordPressJwtHelper.generateSecurePassword();
      final p2 = WordPressJwtHelper.generateSecurePassword();

      expect(p1.length, 24);
      expect(p2.length, 24);
      expect(p1, isNot(equals(p2)));
      expect(RegExp(r'[A-Z]').hasMatch(p1), isTrue);
      expect(RegExp(r'[a-z]').hasMatch(p1), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(p1), isTrue);
    });

    test('shouldAttemptAutoRegister matches Simple JWT Login errorCode 74 and 403/404, skips 5xx', () {
      DioException makeErr(int status, dynamic data) => DioException(
            requestOptions: RequestOptions(path: '/auth/google'),
            response: Response(
              requestOptions: RequestOptions(path: '/auth/google'),
              statusCode: status,
              data: data,
            ),
          );

      expect(
        WordPressJwtHelper.shouldAttemptAutoRegister(
          makeErr(400, {
            'success': false,
            'data': {'message': 'Wrong user credentials.', 'errorCode': 74},
          }),
        ),
        isTrue,
      );
      expect(
        WordPressJwtHelper.shouldAttemptAutoRegister(makeErr(404, {'message': 'Not found'})),
        isTrue,
      );
      expect(
        WordPressJwtHelper.shouldAttemptAutoRegister(makeErr(500, {'message': 'Server error'})),
        isFalse,
      );
    });

    test('enrichProfileFromWordPress fills WP profile while preserving Google photo', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          expect(options.uri.toString(), 'https://site.id/wp-json/wp/v2/users/me');
          expect(options.headers['Authorization'], 'Bearer wp-jwt');
          return ResponseBody.fromString(
            jsonEncode({
              'id': 99,
              'name': 'WP Display Name',
              'avatar_urls': {'48': 'https://gravatar.example/48.png'},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

      final googleUser = AuthUser(
        uid: 'tmp',
        email: 'u@site.id',
        displayName: 'Old',
        photoUrl: 'https://lh3.googleusercontent.com/me.png',
        isGoogleLogin: true,
        jwt: 'wp-jwt',
      );
      final enrichedGoogle = await WordPressJwtHelper.enrichProfileFromWordPress(
        user: googleUser,
        jwt: 'wp-jwt',
        sourceUrl: 'https://site.id/wp-json/simple-jwt-login/v1/auth',
        dio: dio,
      );
      expect(enrichedGoogle.uid, '99');
      expect(enrichedGoogle.displayName, 'WP Display Name');
      expect(enrichedGoogle.photoUrl, 'https://lh3.googleusercontent.com/me.png');

      final regularUser = AuthUser(uid: 'tmp', email: 'u@site.id', jwt: 'wp-jwt');
      final enrichedRegular = await WordPressJwtHelper.enrichProfileFromWordPress(
        user: regularUser,
        jwt: 'wp-jwt',
        sourceUrl: 'https://site.id/wp-json/simple-jwt-login/v1/auth',
        dio: dio,
      );
      expect(enrichedRegular.photoUrl, 'https://gravatar.example/48.png');
    });
  });
}
