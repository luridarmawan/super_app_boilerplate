import 'package:permission_handler/permission_handler.dart';

/// Helper class for managing app permissions
class PermissionHelper {
  
  /// Request storage permission (scoped storage; avoids MANAGE_EXTERNAL_STORAGE).
  /// Returns true if permission is granted.
  static Future<bool> requestStoragePermission() async {
    final status = await Permission.storage.request();

    if (status.isGranted) {
      return true;
    }

    // For Android 13+ (API 33+), fall back to scoped media photos permission.
    if (status.isDenied || status.isPermanentlyDenied) {
      final photosStatus = await Permission.photos.request();
      return photosStatus.isGranted;
    }

    return false;
  }

  /// Request camera permission
  /// Returns true if permission is granted
  static Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  /// Request photos/gallery permission
  /// Returns true if permission is granted
  static Future<bool> requestPhotosPermission() async {
    final status = await Permission.photos.request();
    
    // Fallback to storage for older Android versions
    if (!status.isGranted) {
      final storageStatus = await Permission.storage.request();
      return storageStatus.isGranted;
    }
    
    return status.isGranted;
  }

  /// Request camera and photos permissions together
  /// Returns true if both permissions are granted
  static Future<bool> requestCameraAndPhotosPermission() async {
    final cameraGranted = await requestCameraPermission();
    final photosGranted = await requestPhotosPermission();
    return cameraGranted && photosGranted;
  }

  /// Request location/GPS permission using permission_handler
  /// Returns true if permission is granted
  static Future<bool> requestLocationPermission() async {
    // Check if location service is enabled
    final serviceStatus = await Permission.location.serviceStatus;
    if (!serviceStatus.isEnabled) {
      // Location services are not enabled
      await openAppSettings();
      return false;
    }

    // Request permission
    final status = await Permission.locationWhenInUse.request();

    if (status.isGranted) {
      return true;
    }

    if (status.isPermanentlyDenied) {
      // Permissions are permanently denied
      await openAppSettings();
      return false;
    }

    return false;
  }

  /// Check if storage permission is granted
  static Future<bool> hasStoragePermission() async {
    return await Permission.storage.isGranted ||
           await Permission.photos.isGranted;
  }

  /// Check if camera permission is granted
  static Future<bool> hasCameraPermission() async {
    return await Permission.camera.isGranted;
  }

  /// Check if photos permission is granted
  static Future<bool> hasPhotosPermission() async {
    return await Permission.photos.isGranted || 
           await Permission.storage.isGranted;
  }

  /// Check if location permission is granted
  static Future<bool> hasLocationPermission() async {
    return await Permission.locationWhenInUse.isGranted ||
           await Permission.locationAlways.isGranted;
  }

  /// Request all permissions at once
  /// Useful for onboarding flow
  static Future<Map<String, bool>> requestAllPermissions() async {
    final results = <String, bool>{};
    
    results['storage'] = await requestStoragePermission();
    results['camera'] = await requestCameraPermission();
    results['photos'] = await requestPhotosPermission();
    results['location'] = await requestLocationPermission();
    
    return results;
  }

  /// Open app settings (useful when permission is permanently denied)
  static Future<void> openSettings() async {
    await openAppSettings();
  }
}
