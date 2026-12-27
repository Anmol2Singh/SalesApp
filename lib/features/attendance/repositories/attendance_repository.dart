import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/attendance_record_model.dart';
import '../models/attendance_report_model.dart';
import '../models/employee_profile_model.dart';
import '../models/office_location_model.dart';
import '../models/shift_model.dart';

typedef Json = Map<String, dynamic>;

DateTime officeTime(DateTime instant) =>
    instant.toUtc().add(const Duration(hours: 5, minutes: 30));
String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);
List<Json> mapRows(dynamic rows) =>
    (rows as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

class AttendanceHome {
  final AttendanceEmployeeProfile employee;
  final OfficeLocation? office;
  final EmployeeShift? shift;
  final AttendanceRecord? record;
  final DateTime day;
  final DateTime serverTime;
  final Stopwatch _elapsed = Stopwatch()..start();
  DateTime get estimatedNow => serverTime.add(_elapsed.elapsed);
  final DateTime? breakStart;
  final int breakSeconds;
  final List<Json> requests;
  final bool allowAnywhere;
  final Json? managedByLeader;
  final List<Json> ledTeams;
  AttendanceHome.fromJson(Json data)
      : employee = AttendanceEmployeeProfile.fromJson(data['employee']),
        day = DateTime.parse(data['day']),
        serverTime = DateTime.parse(data['now']).toUtc(),
        office = data['office'] == null
            ? null
            : OfficeLocation.fromJson(data['office']),
        shift = data['shift'] == null
            ? null
            : EmployeeShift.fromJson(data['shift']),
        record = data['record'] == null
            ? null
            : AttendanceRecord.fromJson(data['record']),
        breakStart =
            DateTime.tryParse(data['record']?['break_started_at'] ?? ''),
        breakSeconds = data['record']?['break_seconds'] ?? 0,
        requests = mapRows(data['corrections'] ?? []),
        allowAnywhere = data['allow_anywhere'] == true,
        managedByLeader = data['managed_by_leader'] is Map
            ? Map<String, dynamic>.from(data['managed_by_leader'] as Map)
            : null,
        ledTeams = data['led_teams'] is List
            ? mapRows(data['led_teams'])
            : const [];
  bool get isManagedByLeader => managedByLeader != null;
  bool get isTeamLeader => ledTeams.isNotEmpty;
  String? get teamLeaderName => managedByLeader?['leader_name']?.toString();
  String? get managedTeamName => managedByLeader?['team_name']?.toString();
  bool get ready =>
      employee.isActive && (office != null || allowAnywhere) && shift != null;
  bool get admin => employee.attendanceRole == AttendanceRole.admin;
  bool get team => admin || employee.attendanceRole == AttendanceRole.manager;
  bool get working => record?.isCheckedIn == true;
  bool get onBreak => working && breakStart != null;
  bool get isOffDay => office?.isDayOff(day) == true;
  bool get weeklyOff => isOffDay && record == null;
  DateTime? get opensAt {
    if (shift?.flexibleStart != true || record != null || isOffDay) {
      return null;
    }
    return DateTime.utc(day.year, day.month, day.day)
        .add(Duration(minutes: shift!.startMinutes))
        .subtract(const Duration(hours: 5, minutes: 30));
  }

  DateTime? get targetCheckout {
    if (!working || onBreak || shift?.flexibleStart != true) return null;
    return record!.checkInTime!
        .add(Duration(minutes: shift!.requiredMinutes, seconds: breakSeconds));
  }

  int workedMinutes(DateTime now) {
    if (!working) return record?.totalWorkingMinutes ?? 0;
    return (((breakStart ?? now).difference(record!.checkInTime!).inSeconds -
                breakSeconds) ~/
            60)
        .clamp(0, 1440);
  }
}

String attendanceMessage(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' || error.code == '42883') {
      return 'Attendance needs database setup. Please contact your administrator.';
    }
    if (error.code == 'P0001') return error.message;
    if (error.code == '42501') {
      return 'Attendance access unavailable for this account.';
    }
  }
  if (error is TimeoutException) {
    return 'Connection timed out. Refresh to confirm the latest status.';
  }
  if (error is StateError) return error.message;
  return 'Could not confirm attendance. Check your connection and refresh before retrying.';
}

AttendanceSummaryStats summarize(List<AttendanceRecord> records, DateTime day) {
  var present = 0, late = 0, absent = 0, total = 0, overtime = 0;
  final byDay = {for (final row in records) dayKey(row.attendanceDate): row};
  for (final row in records) {
    if (row.status == AttendanceRecordStatus.present ||
        row.status == AttendanceRecordStatus.late) {
      present++;
    }
    if (row.status == AttendanceRecordStatus.late || row.isLate) late++;
    if (row.status == AttendanceRecordStatus.absent) absent++;
    total += row.totalWorkingMinutes;
    overtime += row.overtimeMinutes;
  }
  return AttendanceSummaryStats(
      presentCount: present,
      lateCount: late,
      absentCount: absent,
      totalHoursMinutes: total,
      totalOvertimeMinutes: overtime,
      records: records,
      weeklyHours: List.generate(7, (i) {
        final date =
            DateTime(day.year, day.month, day.day - day.weekday + 1 + i);
        final row = byDay[dayKey(date)];
        return DayWorkingHours(
            dayName: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
            hours: (row?.totalWorkingMinutes ?? 0) / 60,
            isAbsent: row?.status == AttendanceRecordStatus.absent,
            isHoliday: row?.status == AttendanceRecordStatus.holiday);
      }));
}

class AttendanceRepository {
  final SupabaseClient _client;
  final String userId;
  AttendanceRepository(this._client, this.userId);

  Future<dynamic> _call(String method, [Json params = const {}]) async {
    if (_client.auth.currentUser?.id != userId) {
      throw StateError('Please sign in again.');
    }
    final result = await _client
        .rpc('staff_attendance_$method', params: params)
        .timeout(const Duration(seconds: 20));
    if (_client.auth.currentUser?.id != userId) {
      throw StateError('Account changed. Refresh attendance.');
    }
    return result;
  }

  Future<AttendanceHome> home() async {
    final result = AttendanceHome.fromJson(await _call('home'));
    if (result.employee.id != userId || !result.employee.isActive) {
      throw StateError('Attendance unavailable for this account.');
    }
    return result;
  }

  Future<List<AttendanceRecord>> list(DateTime start, DateTime end,
      {bool team = false}) async {
    final rows = mapRows(await _call('list',
        {'p_from': dayKey(start), 'p_to': dayKey(end), 'p_team': team}));
    return rows.map(AttendanceRecord.fromJson).toList();
  }

  Future<void> punch(
    String event,
    String? id,
    double lat,
    double lng,
    double accuracy, {
    String? targetEmployeeId,
  }) async {
    await _call('punch', {
      'p_event': event,
      'p_record': id,
      'p_lat': lat,
      'p_lng': lng,
      'p_accuracy': accuracy,
      if (targetEmployeeId != null) 'p_target_employee_id': targetEmployeeId,
    });
  }

  Future<Json> setup() async => await _call('setup') as Json;
  Future<void> configure(String action, Json data) async {
    final edit =
        (action == 'office' || action == 'shift') && data['id'] != null;
    try {
      await _call(
          edit ? 'edit' : 'configure', {'p_action': action, 'p_data': data});
    } on PostgrestException catch (e) {
      if (edit && (e.code == 'PGRST202' || e.code == '42883')) {
        throw StateError(
            'Office and shift editing needs the attendance database update. No changes were saved.');
      }
      rethrow;
    }
  }

  Future<List<Json>> requests() async => mapRows(await _call('requests'));
  Future<void> review(String id, bool approve) async {
    await _call('review', {'p_id': id, 'p_approve': approve});
  }

  Future<void> request(
      DateTime day, String start, String end, String reason) async {
    await _call('request', {
      'p_date': dayKey(day),
      'p_in': start,
      'p_out': end,
      'p_reason': reason
    });
  }

  // ── Teams Management (Admin) ─────────────────────────────────
  Future<List<Json>> teamsList() async =>
      mapRows(await _call('teams_list'));

  Future<void> saveTeam(Json data) async {
    await _call('team_save', {'p_data': data});
  }

  Future<void> deleteTeam(String teamId) async {
    await _call('team_delete', {'p_id': teamId});
  }

  // ── Flexible Date-Range Admin Report (Individual or All Users) ─
  Future<List<Json>> adminReport(
    DateTime from,
    DateTime to, {
    String? employeeId,
  }) async {
    final rows = await _call('admin_report', {
      'p_from': dayKey(from),
      'p_to': dayKey(to),
      if (employeeId != null && employeeId.isNotEmpty)
        'p_employee_id': employeeId,
    });
    return mapRows(rows);
  }
}
