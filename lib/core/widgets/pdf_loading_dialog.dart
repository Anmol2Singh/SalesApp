import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Displays a clean, branded modal loading dialog while a PDF is being generated.
/// Automatically dismisses when [task] completes (whether success or error).
Future<T> runWithPdfLoading<T>(
  BuildContext context,
  Future<T> Function() task, {
  String title = 'Generating PDF',
  String subtitle = 'Please wait a moment...',
}) async {
  bool dialogOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => PopScope(
      canPop: false,
      child: PdfLoadingDialog(title: title, subtitle: subtitle),
    ),
  ).then((_) => dialogOpen = false);

  try {
    return await task();
  } finally {
    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}

class PdfLoadingDialog extends StatelessWidget {
  final String title;
  final String subtitle;

  const PdfLoadingDialog({
    super.key,
    this.title = 'Generating PDF',
    this.subtitle = 'Please wait a moment...',
  });

  /// Shows the loading dialog and returns a dismiss callback that safely closes
  /// the dialog once (matching existing callers across CRM & Quotation PDFs).
  static VoidCallback show(
    BuildContext context, {
    String title = 'Generating PDF...',
    String message = 'Please wait a moment...',
  }) {
    bool open = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => PopScope(
        canPop: false,
        child: PdfLoadingDialog(title: title, subtitle: message),
      ),
    ).then((_) => open = false);

    return () {
      if (open && context.mounted) {
        open = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 260,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const CircularProgressIndicator(
                  strokeWidth: 2.8,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
