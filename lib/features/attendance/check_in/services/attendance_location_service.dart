// lib/features/attendance/check_in/services/attendance_location_service.dart

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationResult {
  final bool isSuccess;
  final double? latitude;
  final double? longitude;
  final double? accuracy;
  final bool isMocked;
  final String? errorMessage;

  const LocationResult({
    required this.isSuccess,
    this.latitude,
    this.longitude,
    this.accuracy,
    this.isMocked = false,
    this.errorMessage,
  });
}

class AttendanceLocationService {
  static String? validate(LocationResult result, int radius,
      {bool allowAnywhere = false}) {
    final lat = result.latitude,
        lng = result.longitude,
        accuracy = result.accuracy;
    if (!result.isSuccess) {
      return result.errorMessage ?? 'Location is required.';
    }
    if (result.isMocked) {
      return 'Simulated locations cannot be used for attendance.';
    }
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return 'Invalid GPS reading. Try again.';
    }
    if (accuracy == null || !accuracy.isFinite || accuracy <= 0) {
      return 'Enable precise location and try again.';
    }
    if (allowAnywhere) {
      if (accuracy > 500) {
        return 'GPS signal too weak. Step outside or enable high-accuracy location.';
      }
      return null;
    }
    if (accuracy > 150 || accuracy > radius) {
      return 'Enable precise location and try again.';
    }
    return null;
  }

  static Future<LocationResult> getCurrentLocation() async {
    // Request a real position only in response to a punch.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      return const LocationResult(
          isSuccess: false,
          errorMessage:
              'Location unavailable here. Use your phone or a browser with location enabled.');
    }
    try {
      final serviceEnabled =
          kIsWeb || await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const LocationResult(
          isSuccess: false,
          errorMessage:
              'Location services are disabled on your device. Please enable GPS.',
        );
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const LocationResult(
            isSuccess: false,
            errorMessage:
                'Location permission denied. Please allow location access to mark attendance.',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationResult(
          isSuccess: false,
          errorMessage:
              'Location permission permanently denied. Please enable location in system settings.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      return LocationResult(
        isSuccess: true,
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        isMocked: position.isMocked,
      );
    } catch (e) {
      return LocationResult(
        isSuccess: false,
        errorMessage:
            'Could not get a location. Enable precise location and try again.',
      );
    }
  }
}
