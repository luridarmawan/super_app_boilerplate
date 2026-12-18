import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/gps/gps_service.dart';

void main() {
  group('GpsService.reverseGeocode', () {
    test('returns null immediately when GPS_REVERSE_GEO_URL is empty', () async {
      dotenv.testLoad(fileInput: 'APP_NAME=Test App\nGPS_REVERSE_GEO_URL=\n');

      final result = await GpsService.instance.reverseGeocode(-6.2, 106.8);

      expect(result, isNull);
    });

    test('fails fast when geocoding server hangs beyond timeout', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = Completer<void>();
      final sub = server.listen((request) {
        if (!received.isCompleted) received.complete();
        // Intentionally hold the response open to simulate a hanging server.
      });

      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });

      dotenv.testLoad(
        fileInput:
            'APP_NAME=Test App\n'
            'GPS_REVERSE_GEO_URL=http://${server.address.address}:${server.port}/geo?lat={lat}&lon={lon}\n',
      );

      final stopwatch = Stopwatch()..start();
      final result = await GpsService.instance.reverseGeocode(
        -6.2,
        106.8,
        timeout: const Duration(milliseconds: 120),
      );
      stopwatch.stop();

      expect(result, isNull);
      expect(stopwatch.elapsedMilliseconds, lessThan(1500));
    });

    test('parses display_name and protocol-relative weather icon on 200', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      Uri? requestedUri;
      final sub = server.listen((request) async {
        requestedUri = request.uri;
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'display_name': 'Jakarta, Indonesia',
              'weather': {
                'current': {
                  'condition': {
                    'icon': '//cdn.weatherapi.com/weather/64x64/day/116.png',
                  },
                },
              },
            }),
          );
        await request.response.close();
      });

      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });

      dotenv.testLoad(
        fileInput:
            'APP_NAME=Test App\n'
            'GPS_REVERSE_GEO_URL=http://${server.address.address}:${server.port}/geo?lat={lat}&lon={lon}\n',
      );

      final result = await GpsService.instance.reverseGeocode(
        -6.2,
        106.8,
        timeout: const Duration(seconds: 2),
      );

      expect(requestedUri?.queryParameters['lat'], '-6.2');
      expect(requestedUri?.queryParameters['lon'], '106.8');
      expect(result, {
        'address': 'Jakarta, Indonesia',
        'weatherIcon': 'https://cdn.weatherapi.com/weather/64x64/day/116.png',
      });
    });
  });
}
