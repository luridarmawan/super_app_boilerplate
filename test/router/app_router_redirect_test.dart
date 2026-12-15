import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/routes/app_router.dart';

void main() {
  group('resolveAppRedirect', () {
    test('allows public routes when unauthenticated', () {
      for (final path in AppRoutes.publicRoutes) {
        expect(
          resolveAppRedirect(location: path, isLoggedIn: false),
          isNull,
          reason: '$path should be accessible without login',
        );
      }
    });

    test('redirects private core and module routes to login when unauthenticated', () {
      const protectedLocations = [
        AppRoutes.dashboard,
        AppRoutes.settings,
        AppRoutes.profile,
        AppRoutes.help,
        AppRoutes.quickActions,
        '/article/some-slug',
        '/news',
        '/odoo-connect',
        '/odoo-contacts',
        '/odoo-contacts/new',
        '/odoo-view/app/42',
        '/demo?tab=1',
      ];

      for (final location in protectedLocations) {
        expect(
          resolveAppRedirect(location: location, isLoggedIn: false),
          equals(AppRoutes.login),
          reason: '$location should redirect to /login when unauthenticated',
        );
      }
    });

    test('allows module routes explicitly marked public when unauthenticated', () {
      expect(
        resolveAppRedirect(
          location: '/public-catalog',
          isLoggedIn: false,
          publicModuleRoutes: const ['/public-catalog'],
        ),
        isNull,
      );
      expect(
        resolveAppRedirect(
          location: '/public-catalog/item/7',
          isLoggedIn: false,
          publicModuleRoutes: const ['/public-catalog'],
        ),
        isNull,
      );
      expect(
        resolveAppRedirect(
          location: '/public-catalog-admin',
          isLoggedIn: false,
          publicModuleRoutes: const ['/public-catalog'],
        ),
        equals(AppRoutes.login),
      );
    });

    test('redirects login and register to dashboard when authenticated', () {
      expect(
        resolveAppRedirect(location: AppRoutes.login, isLoggedIn: true),
        equals(AppRoutes.dashboard),
      );
      expect(
        resolveAppRedirect(location: AppRoutes.register, isLoggedIn: true),
        equals(AppRoutes.dashboard),
      );
    });

    test('allows startup and protected routes when authenticated', () {
      const allowedWhenLoggedIn = [
        AppRoutes.splash,
        AppRoutes.campaignHome,
        AppRoutes.maintenance,
        AppRoutes.dashboard,
        AppRoutes.settings,
        AppRoutes.profile,
        '/article/hello',
        '/odoo-connect',
      ];

      for (final location in allowedWhenLoggedIn) {
        expect(
          resolveAppRedirect(location: location, isLoggedIn: true),
          isNull,
          reason: '$location should be allowed when authenticated',
        );
      }
    });
  });
}
