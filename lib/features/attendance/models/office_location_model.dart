// lib/features/attendance/models/office_location_model.dart

class OfficeLocation {
  final String id;
  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final int geofenceRadiusMeters;
  final bool isActive;
  final List<int> offDays; // ISO weekday numbers: 1=Mon .. 7=Sun
  final DateTime createdAt;

  static const Map<int, String> dayLabels = {
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };

  const OfficeLocation({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.geofenceRadiusMeters = 150,
    this.isActive = true,
    this.offDays = const [],
    required this.createdAt,
  });

  bool isDayOff(DateTime day) => offDays.contains(day.weekday);

  String get offDaysLabel {
    if (offDays.isEmpty) return 'No weekly off';
    final sorted = [...offDays]..sort();
    return sorted.map((d) => dayLabels[d] ?? '$d').join(', ');
  }

  factory OfficeLocation.fromJson(Map<String, dynamic> json) {
    final rawOff = json['off_days'];
    final parsedOff = rawOff is List
        ? rawOff
            .map((e) => (e as num).toInt())
            .where((d) => d >= 1 && d <= 7)
            .toList()
        : const <int>[];
    return OfficeLocation(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Head Office',
      address: json['address'] as String? ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      geofenceRadiusMeters:
          (json['geofence_radius_meters'] as num?)?.toInt() ?? 150,
      isActive: json['is_active'] as bool? ?? true,
      offDays: parsedOff,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
      'geofence_radius_meters': geofenceRadiusMeters,
      'is_active': isActive,
      'off_days': offDays,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
