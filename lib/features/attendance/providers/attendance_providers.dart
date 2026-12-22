import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/auth/user_permissions_provider.dart';
import '../../../core/auth/permission_registry.dart';
import '../../../core/models/user_role.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/attendance_repository.dart';
import '../models/attendance_record_model.dart';
import '../check_in/services/attendance_location_service.dart';

final attendanceAllowedProvider = Provider<bool>((ref) {
  final profile = ref.watch(currentProfileProvider);
  return profile != null &&
      profile.isActive &&
      !profile.roles.contains(UserRole.customer) &&
      ref
          .watch(currentUserPermissionsProvider)
          .can(PermissionKeys.attendanceView);
});
final attendanceRepositoryProvider =
    Provider.autoDispose<AttendanceRepository>((ref) {
  final profile = ref.watch(currentProfileProvider);
  if (profile == null || !ref.watch(attendanceAllowedProvider)) {
    throw StateError('Attendance access unavailable.');
  }
  return AttendanceRepository(ref.watch(supabaseClientProvider), profile.id);
});
final attendanceHomeProvider = FutureProvider.autoDispose<AttendanceHome>(
    (ref) => ref.watch(attendanceRepositoryProvider).home());
typedef AttendanceRange = ({DateTime from, DateTime to, bool team});
// Keep date selection separate from the data being reloaded.
final attendanceReportMonthProvider =
    StateProvider.autoDispose<DateTime?>((ref) => null);
final attendanceTeamDayProvider =
    StateProvider.autoDispose<DateTime?>((ref) => null);
AttendanceRange attendanceMonthRange(DateTime today, [DateTime? selection]) {
  final month = selection ?? today;
  final end = DateTime(month.year, month.month + 1, 0);
  return (
    from: DateTime(month.year, month.month),
    to: end.isBefore(today) ? end : today,
    team: false
  );
}

final attendanceListProvider = FutureProvider.autoDispose
    .family<List<AttendanceRecord>, AttendanceRange>((ref, r) => ref
        .watch(attendanceRepositoryProvider)
        .list(r.from, r.to, team: r.team));
final attendanceSetupProvider = FutureProvider.autoDispose<Json>(
    (ref) => ref.watch(attendanceRepositoryProvider).setup());
final attendanceRequestsProvider = FutureProvider.autoDispose<List<Json>>(
    (ref) => ref.watch(attendanceRepositoryProvider).requests());
final attendanceLocationProvider =
    Provider((ref) => AttendanceLocationService.getCurrentLocation);
final attendanceBusyProvider = StateProvider.autoDispose<bool>((ref) => false);

void refreshAttendance(WidgetRef ref) {
  ref.invalidate(attendanceHomeProvider);
  ref.invalidate(attendanceListProvider);
  ref.invalidate(attendanceSetupProvider);
  ref.invalidate(attendanceRequestsProvider);
}
