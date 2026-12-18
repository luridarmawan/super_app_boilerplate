import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../constants/app_info.dart';

/// GPS Service for handling location functionality
/// 
/// This service provides methods for:
/// - Checking GPS availability and permissions
/// - Getting current location
/// - Streaming location updates
/// - Calculating distance between two points
class GpsService {
  GpsService._();
  
  static final GpsService _instance = GpsService._();
  static GpsService get instance => _instance;

  /// Check if GPS feature is enabled in environment
  bool get isGpsEnabled => AppInfo.enableGps;

  /// Check if location services are enabled on the device
  Future<bool> isLocationServiceEnabled() async {
    if (!isGpsEnabled) return false;
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Check current permission status
  Future<LocationPermission> checkPermission() async {
    return await Geolocator.checkPermission();
  }

  /// Request location permission
  /// Returns true if permission is granted
  Future<bool> requestPermission() async {
    if (!isGpsEnabled) return false;

    LocationPermission permission = await Geolocator.checkPermission();
    
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        debugPrint('GpsService: Location permission denied');
        return false;
      }
    }
    
    if (permission == LocationPermission.deniedForever) {
      debugPrint('GpsService: Location permission permanently denied');
      return false;
    }
    
    return true;
  }

  /// Get current position
  /// Returns null if GPS is disabled or permission not granted
  Future<Position?> getCurrentPosition({
    LocationAccuracy accuracy = LocationAccuracy.high,
    Duration? timeLimit,
  }) async {
    if (!isGpsEnabled) {
      debugPrint('GpsService: GPS is disabled in environment');
      return null;
    }

    // Check if location services are enabled
    final serviceEnabled = await isLocationServiceEnabled();
    if (!serviceEnabled) {
      debugPrint('GpsService: Location services are disabled');
      return null;
    }

    // Check and request permission
    final hasPermission = await requestPermission();
    if (!hasPermission) {
      debugPrint('GpsService: No location permission');
      return null;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: accuracy,
          timeLimit: timeLimit,
        ),
      );
      debugPrint('GpsService: Got position - Lat: ${position.latitude}, Lng: ${position.longitude}');
      return position;
    } catch (e) {
      debugPrint('GpsService: Error getting position - $e');
      return null;
    }
  }

  /// Get last known position (faster but may be outdated)
  Future<Position?> getLastKnownPosition() async {
    if (!isGpsEnabled) return null;
    
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (e) {
      debugPrint('GpsService: Error getting last known position - $e');
      return null;
    }
  }

  /// Stream position updates
  /// Returns empty stream if GPS is disabled
  Stream<Position> getPositionStream({
    LocationAccuracy accuracy = LocationAccuracy.high,
    int distanceFilter = 10,
  }) {
    if (!isGpsEnabled) {
      debugPrint('GpsService: GPS is disabled, returning empty stream');
      return const Stream.empty();
    }

    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
      ),
    );
  }

  /// Calculate distance between two points in meters
  double calculateDistance({
    required double startLatitude,
    required double startLongitude,
    required double endLatitude,
    required double endLongitude,
  }) {
    return Geolocator.distanceBetween(
      startLatitude,
      startLongitude,
      endLatitude,
      endLongitude,
    );
  }

  /// Calculate bearing between two points
  double calculateBearing({
    required double startLatitude,
    required double startLongitude,
    required double endLatitude,
    required double endLongitude,
  }) {
    return Geolocator.bearingBetween(
      startLatitude,
      startLongitude,
      endLatitude,
      endLongitude,
    );
  }

  /// Open location settings on the device
  Future<bool> openLocationSettings() async {
    return await Geolocator.openLocationSettings();
  }

  /// Open app settings (for permission settings)
  Future<bool> openAppSettings() async {
    return await Geolocator.openAppSettings();
  }

  /// Format distance for display
  /// Returns distance in meters or kilometers based on value
  String formatDistance(double distanceInMeters) {
    if (distanceInMeters < 1000) {
      return '${distanceInMeters.toStringAsFixed(0)} m';
    } else {
      final km = distanceInMeters / 1000;
      return '${km.toStringAsFixed(1)} km';
    }
  }

  /// Default timeout for reverse geocoding HTTP requests so the location
  /// widget falls back to coordinates quickly when the geocoding host hangs.
  static const Duration defaultReverseGeoTimeout = Duration(seconds: 5);

  /// Check if reverse geocoding is available
  bool get isReverseGeoEnabled => AppInfo.gpsReverseGeoUrl.trim().isNotEmpty;

  /// Get address and weather info from coordinates using reverse geocoding API
  /// URL template from GPS_REVERSE_GEO_URL env variable
  /// Replaces {lat} and {lon} with actual coordinates
  /// Returns a map with "address" and "weatherIcon" fields
  /// Returns null if URL is empty or request fails
  Future<Map<String, String?>?> reverseGeocode(
    double latitude,
    double longitude, {
    Duration timeout = defaultReverseGeoTimeout,
  }) async {
    final urlTemplate = AppInfo.gpsReverseGeoUrl.trim();
    
    if (urlTemplate.isEmpty) {
      debugPrint('GpsService: GPS_REVERSE_GEO_URL is not configured');
      return null;
    }

    // Replace placeholders with actual coordinates
    final url = urlTemplate
        .replaceAll('{lat}', latitude.toString())
        .replaceAll('{lon}', longitude.toString());

    debugPrint('GpsService: Fetching data from $url');

    try {
      final response = await _httpGet(url, timeout: timeout);
      if (response != null) {
        // Parse JSON response
        final jsonData = json.decode(response);
        if (jsonData is Map<String, dynamic>) {
          String? displayName = jsonData['display_name'] as String?;
          String? weatherIcon;

          // Extract weather icon if present: weather/current/condition/icon
          try {
            final weather = jsonData['weather'];
            if (weather is Map<String, dynamic>) {
              final current = weather['current'];
              if (current is Map<String, dynamic>) {
                final condition = current['condition'];
                if (condition is Map<String, dynamic>) {
                  weatherIcon = condition['icon'] as String?;
                  
                  // Ensure URL is valid (add https: if it starts with //)
                  if (weatherIcon != null && weatherIcon.startsWith('//')) {
                    weatherIcon = 'https:$weatherIcon';
                  }
                }
              }
            }
          } catch (e) {
            debugPrint('GpsService: Error extracting weather icon - $e');
          }

          debugPrint('GpsService: Got address: $displayName, WeatherIcon: $weatherIcon');
          return {
            'address': displayName,
            'weatherIcon': weatherIcon,
          };
        } else {
          debugPrint('GpsService: Invalid JSON response');
          return null;
        }
      }
      return null;
    } catch (e) {
      debugPrint('GpsService: Error fetching address - $e');
      return null;
    }
  }

  /// Simple HTTP GET request with User-Agent header and fail-fast timeout.
  /// User-Agent is required by some APIs like Nominatim (OpenStreetMap).
  Future<String?> _httpGet(
    String url, {
    Duration timeout = defaultReverseGeoTimeout,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri.parse(url);
      final request = await client.getUrl(uri).timeout(timeout);

      // Add User-Agent header (required by Nominatim API)
      request.headers.set('User-Agent', '${AppInfo.name}/1.0 (Flutter App)');

      final response = await request.close().timeout(timeout);

      if (response.statusCode == 200) {
        final contents =
            await response.transform(const Utf8Decoder()).join().timeout(timeout);
        return contents;
      } else {
        debugPrint('GpsService: HTTP error ${response.statusCode}');
        return null;
      }
    } catch (e) {
      debugPrint('GpsService: HTTP request failed - $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
