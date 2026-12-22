// lib/features/attendance/models/shift_model.dart

class EmployeeShift {
  final String id;
  final String name;
  final String startTime; // '09:00:00'
  final String endTime; // '18:00:00'
  final int breakDurationMinutes;
  final int gracePeriodMinutes;
  final double requiredHours;
  final bool allowOvertime;
  final bool isActive;
  final bool flexibleStart;
  final bool sundayOff;

  const EmployeeShift({
    required this.id,
    required this.name,
    required this.startTime,
    required this.endTime,
    this.breakDurationMinutes = 60,
    this.gracePeriodMinutes = 15,
    this.requiredHours = 8.0,
    this.allowOvertime = true,
    this.isActive = true,
    this.flexibleStart = false,
    this.sundayOff = false,
  });

  factory EmployeeShift.fromJson(Map<String, dynamic> json) {
    return EmployeeShift(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'General Shift',
      startTime: json['start_time'] as String? ?? '09:00:00',
      endTime: json['end_time'] as String? ?? '18:00:00',
      breakDurationMinutes:
          (json['break_duration_minutes'] as num?)?.toInt() ?? 60,
      gracePeriodMinutes: (json['grace_period_minutes'] as num?)?.toInt() ?? 15,
      requiredHours: (json['required_hours'] as num?)?.toDouble() ?? 8.0,
      allowOvertime: json['allow_overtime'] as bool? ?? true,
      isActive: json['is_active'] as bool? ?? true,
      flexibleStart: json['flexible_start'] == true,
      sundayOff: json['sunday_off'] == true,
    );
  }

  int get requiredMinutes => (requiredHours * 60).round();
  int get startMinutes =>
      int.parse(startTime.split(':')[0]) * 60 +
      int.parse(startTime.split(':')[1]);

  String get timeWindow {
    final cutoff = startMinutes + gracePeriodMinutes;
    final latest =
        '${(cutoff ~/ 60).toString().padLeft(2, "0")}:${(cutoff % 60).toString().padLeft(2, "0")}';
    return '${startTime.substring(0, 5)}–${flexibleStart ? latest : endTime.substring(0, 5)}';
  }

  String get durationLabel => requiredMinutes % 60 == 0
      ? '${requiredMinutes ~/ 60}h'
      : '${requiredMinutes ~/ 60}h ${requiredMinutes % 60}m';

  String get schedule => [
        if (flexibleStart) 'Check in $timeWindow' else timeWindow,
        durationLabel,
        if (!flexibleStart) '$gracePeriodMinutes min grace',
        if (sundayOff) 'Sunday off'
      ].join(' · ');

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'start_time': startTime,
      'end_time': endTime,
      'break_duration_minutes': breakDurationMinutes,
      'grace_period_minutes': gracePeriodMinutes,
      'required_hours': requiredHours,
      'allow_overtime': allowOvertime,
      'is_active': isActive,
      'flexible_start': flexibleStart,
      'sunday_off': sundayOff,
    };
  }
}
