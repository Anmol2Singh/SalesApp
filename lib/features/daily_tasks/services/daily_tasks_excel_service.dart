// lib/features/daily_tasks/services/daily_tasks_excel_service.dart

import 'package:flutter/material.dart';
import '../../../core/services/excel_report.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/export_preview_dialog.dart';
import '../models/daily_task_model.dart';
import '../providers/daily_tasks_provider.dart';

class DailyTasksExcelService {
  static Future<void> exportTasksExcel(
    BuildContext context, {
    required List<DailyTask> tasks,
    required DailyTaskFilter filter,
  }) async {
    final headers = [
      '#',
      'Completed Date & Time',
      'Customer Name',
      'Logged By User',
      'User Role',
      'Task Completed',
      'Status',
      'Edited Date',
      'Deleted Date',
      'Deleted By',
    ];

    final report = ReportSheet('Daily Tasks', headers, [
      for (final (index, task) in tasks.indexed)
        [
          index + 1,
          task.completedAt,
          task.customerName,
          task.userName,
          task.userRole.replaceAll('_', ' ').toUpperCase(),
          task.taskDescription,
          task.isDeleted
              ? 'Deleted'
              : task.isEdited
                  ? 'Edited'
                  : 'Active',
          task.editedAt,
          task.deletedAt,
          task.deletedByName ?? '',
        ],
    ]);
    final fileBytes = report.encode();

    final fileName =
        'Daily_Tasks_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Daily Tasks (${tasks.length})',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }
}
