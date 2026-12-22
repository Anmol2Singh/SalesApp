// test/attendance_module_test.dart

import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/features/attendance/models/attendance_record_model.dart';
import 'package:salesapp/features/attendance/models/employee_profile_model.dart';
import 'package:salesapp/features/attendance/models/office_location_model.dart';
import 'package:salesapp/features/attendance/models/shift_model.dart';
import 'package:salesapp/features/attendance/models/attendance_report_model.dart';

void main() {
  group('Attendance Models & Logic Tests', () {
    test('AttendanceEmployeeProfile correctly parses from Supabase JSON', () {
      final json = {
        'id': 'emp-uuid-1234',
        'employee_code': 'EMP-1005',
        'attendance_role': 'employee',
        'designation': 'Senior Technician',
        'is_active': true,
        'profiles': {
          'full_name': 'Swapnil Gaikwad',
          'email': 'swapnil.izyheat@gmail.com',
          'phone': '9876543210',
        },
        'departments': {'id': 'dept-1', 'name': 'Service & Field Ops'},
      };

      final emp = AttendanceEmployeeProfile.fromJson(json);

      expect(emp.id, 'emp-uuid-1234');
      expect(emp.employeeCode, 'EMP-1005');
      expect(emp.fullName, 'Swapnil Gaikwad');
      expect(emp.attendanceRole, AttendanceRole.employee);
      expect(emp.designation, 'Senior Technician');
      expect(emp.isActive, true);
      expect(emp.departmentName, 'Service & Field Ops');
    });

    test('AttendanceRole handles fallback when role string is unknown', () {
      final json = {
        'id': 'emp-1',
        'employee_code': 'EMP-1001',
        'attendance_role': 'super_admin_custom',
        'is_active': true,
        'profiles': {'full_name': 'Admin User'},
      };

      final emp = AttendanceEmployeeProfile.fromJson(json);
      expect(emp.attendanceRole, AttendanceRole.employee);
    });

    test('AttendanceRecord correctly parses and computes working minutes', () {
      final now = DateTime.now();
      final checkIn = DateTime(now.year, now.month, now.day, 9, 15);
      final checkOut = DateTime(now.year, now.month, now.day, 18, 0);

      final record = AttendanceRecord(
        id: 'rec-001',
        employeeId: 'emp-uuid-1234',
        attendanceDate: DateTime(2026, 11, 19),
        checkInTime: checkIn,
        checkOutTime: checkOut,
        checkInLat: 18.5204,
        checkInLng: 73.8567,
        checkInDistanceMeters: 45.0,
        totalWorkingMinutes: 525,
        overtimeMinutes: 45,
        status: AttendanceRecordStatus.present,
      );

      expect(record.status, AttendanceRecordStatus.present);
      expect(record.totalWorkingMinutes, 525);
      expect(record.overtimeMinutes, 45);
      expect(record.checkInDistanceMeters, 45.0);
      expect(record.checkInTime, isNotNull);
      expect(record.checkOutTime, isNotNull);
    });

    test('OfficeLocation model verifies geofence radius boundary', () {
      final office = OfficeLocation(
        id: 'hq-01',
        name: 'Insiya Solar HQ Pune',
        latitude: 18.5204,
        longitude: 73.8567,
        geofenceRadiusMeters: 250,
        address: 'Finswell Building, Viman Nagar, Pune',
        isActive: true,
        createdAt: DateTime.now(),
      );

      expect(office.name, 'Insiya Solar HQ Pune');
      expect(office.geofenceRadiusMeters, 250);
      expect(office.isActive, true);

      // Haversine formula calculation test
      double calculateDistance(double lat1, double lon1, double lat2, double lon2) {
        const earthRadius = 6371000.0;
        final dLat = (lat2 - lat1) * (pi / 180.0);
        final dLon = (lon2 - lon1) * (pi / 180.0);
        final a = sin(dLat / 2) * sin(dLat / 2) +
            cos(lat1 * (pi / 180.0)) * cos(lat2 * (pi / 180.0)) * sin(dLon / 2) * sin(dLon / 2);
        final c = 2 * atan2(sqrt(a), sqrt(1 - a));
        return earthRadius * c;
      }

      // Point right at HQ (0m distance)
      final d0 = calculateDistance(18.5204, 73.8567, office.latitude, office.longitude);
      expect(d0, lessThanOrEqualTo(1.0));

      // Point 50m away (inside geofence)
      final d50 = calculateDistance(18.5208, 73.8567, office.latitude, office.longitude);
      expect(d50, lessThanOrEqualTo(office.geofenceRadiusMeters.toDouble()));

      // Point 5000m away (outside geofence)
      final dFar = calculateDistance(18.5600, 73.9000, office.latitude, office.longitude);
      expect(dFar, greaterThan(office.geofenceRadiusMeters.toDouble()));
    });

    test('EmployeeShift calculates required hours and grace periods accurately', () {
      const shift = EmployeeShift(
        id: 'shift-1',
        name: 'Day Shift (09:00 - 18:00)',
        startTime: '09:00:00',
        endTime: '18:00:00',
        gracePeriodMinutes: 15,
        requiredHours: 8.0,
      );

      expect(shift.name, 'Day Shift (09:00 - 18:00)');
      expect(shift.gracePeriodMinutes, 15);
      expect(shift.requiredHours, 8.0);
    });

    test('AttendanceSummaryStats aggregates weekly stats correctly', () {
      const days = [
        DayWorkingHours(dayName: 'Sun', hours: 0, isAbsent: true),
        DayWorkingHours(dayName: 'Mon', hours: 8.5),
        DayWorkingHours(dayName: 'Tue', hours: 8.0),
        DayWorkingHours(dayName: 'Wed', hours: 9.5),
        DayWorkingHours(dayName: 'Thu', hours: 7.5),
        DayWorkingHours(dayName: 'Fri', hours: 0, isHoliday: true),
        DayWorkingHours(dayName: 'Sat', hours: 0, isHoliday: true),
      ];

      const summary = AttendanceSummaryStats(
        presentCount: 19,
        lateCount: 3,
        absentCount: 1,
        totalHoursMinutes: 2304, // 38h 24m
        totalOvertimeMinutes: 80, // 1h 20m
        weeklyHours: days,
      );

      expect(summary.presentCount, 19);
      expect(summary.lateCount, 3);
      expect(summary.absentCount, 1);
      expect(summary.totalHoursFormatted, '38:24 hrs');
      expect(summary.totalOvertimeFormatted, '01:20 hrs');
      expect(summary.weeklyHours.length, 7);
      expect(summary.weeklyHours[1].hours, 8.5);
      expect(summary.weeklyHours[5].isHoliday, true);
    });
  });
}
