import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Some notifiers publish a failed load as AsyncError instead of throwing.
Future<void> reloadState<T>(
  WidgetRef ref,
  ProviderListenable<AsyncValue<T>> provider,
  Future<void> load,
) async {
  await load;
  if (!ref.context.mounted) return;
  final value = ref.read(provider);
  if (value.hasError) throw value.error!;
}

/// Use for pull-to-refresh, where errors must not escape a gesture callback.
Future<void> refreshWithFeedback(
    BuildContext context, Future<void> Function() load) async {
  try {
    await load();
  } catch (_) {
    if (context.mounted) _showRefreshError(context);
  }
}

void _showRefreshError(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
        const SnackBar(content: Text('Could not refresh. Please try again.')));
}

/// Keeps the original button's size and colour while showing the actual request state.
class DataRefreshButton extends StatefulWidget {
  final Future<void> Function()? onPressed;
  final Icon icon;
  final String tooltip;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final Color? color;

  const DataRefreshButton({
    super.key,
    required this.onPressed,
    this.icon = const Icon(Icons.refresh),
    this.tooltip = 'Refresh',
    this.padding,
    this.constraints,
    this.color,
  });

  @override
  State<DataRefreshButton> createState() => _DataRefreshButtonState();
}

class _DataRefreshButtonState extends State<DataRefreshButton> {
  bool _busy = false;
  bool? _success;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    final action = widget.onPressed;
    if (action == null || _busy) return;
    _reset?.cancel();
    setState(() {
      _busy = true;
      _success = null;
    });
    var success = false;
    try {
      await action();
      success = true;
    } catch (_) {
      if (mounted) _showRefreshError(context);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _success = success;
        });
        _reset = Timer(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() => _success = null);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.icon.size ?? IconTheme.of(context).size ?? 24;
    final color =
        widget.icon.color ?? widget.color ?? IconTheme.of(context).color;
    return Semantics(
      liveRegion: true,
      value: _busy
          ? 'Refreshing'
          : _success == null
              ? null
              : _success!
                  ? 'Refreshed'
                  : 'Refresh failed',
      child: IconButton(
        onPressed: _busy || widget.onPressed == null ? null : _run,
        tooltip: widget.tooltip,
        padding: widget.padding,
        constraints: widget.constraints,
        color: widget.color,
        icon: _busy
            ? SizedBox.square(
                dimension: size,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: color, semanticsLabel: 'Refreshing'))
            : _success == null
                ? widget.icon
                : Icon(_success! ? Icons.check_rounded : Icons.error_outline,
                    size: size, color: color),
      ),
    );
  }
}
