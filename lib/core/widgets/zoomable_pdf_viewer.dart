// lib/core/widgets/zoomable_pdf_viewer.dart

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Wraps any [PdfPreview] with Edge-style zoom & scroll:
/// - PC / Web: Normal mouse wheel scrolls pages vertically with zero auto-scroll fighting.
///   Hold Ctrl (or Cmd) + Mouse Scroll Wheel to zoom smoothly centered on the cursor.
///   Includes a clean dark top toolbar strip (- / 100% / + / Fit).
/// - Mobile / Touch: Native pinch-to-zoom and drag panning when zoomed in.
class ZoomablePdfViewer extends StatefulWidget {
  final Widget child;
  final double minScale;
  final double maxScale;

  const ZoomablePdfViewer({
    super.key,
    required this.child,
    this.minScale = 1.0,
    this.maxScale = 4.0,
  });

  @override
  State<ZoomablePdfViewer> createState() => _ZoomablePdfViewerState();
}

class _ZoomablePdfViewerState extends State<ZoomablePdfViewer> {
  final TransformationController _mobileController = TransformationController();
  double _scale = 1.0;
  Offset _panOffset = Offset.zero;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _mobileController.addListener(_onMobileTransformChanged);
  }

  @override
  void dispose() {
    _mobileController.removeListener(_onMobileTransformChanged);
    _mobileController.dispose();
    super.dispose();
  }

  void _onMobileTransformChanged() {
    final s = _mobileController.value.getMaxScaleOnAxis();
    if ((s - _scale).abs() > 0.005 && mounted) {
      setState(() => _scale = s);
    }
  }

  Offset _clampPan(Offset raw, double scale, Size size) {
    if (scale <= 1.001 || size.isEmpty) return Offset.zero;
    final maxDx = (size.width * (scale - 1)) / 2;
    final maxDy = (size.height * (scale - 1)) / 2;
    return Offset(
      raw.dx.clamp(-maxDx, maxDx),
      raw.dy.clamp(-maxDy, maxDy),
    );
  }

  void _applyDesktopZoom(double nextScale, {Offset? focalPoint}) {
    final clamped = nextScale.clamp(widget.minScale, widget.maxScale);
    if ((clamped - _scale).abs() < 0.001) return;

    if (clamped <= widget.minScale + 0.001) {
      setState(() {
        _scale = widget.minScale;
        _panOffset = Offset.zero;
      });
      return;
    }

    Offset nextPan = _panOffset;
    if (focalPoint != null && !_viewportSize.isEmpty) {
      final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
      final deltaFromCenter = focalPoint - center;
      final ratio = clamped / _scale;
      nextPan = deltaFromCenter - (deltaFromCenter - _panOffset) * ratio;
    }

    setState(() {
      _scale = clamped;
      _panOffset = _clampPan(nextPan, clamped, _viewportSize);
    });
  }

  void _resetZoom() {
    _mobileController.value = Matrix4.identity();
    setState(() {
      _scale = 1.0;
      _panOffset = Offset.zero;
    });
  }

  void _handleDesktopPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    final isZoomModifier = keys.isControlPressed || keys.isMetaPressed;
    if (!isZoomModifier) {
      // Normal mouse wheel scroll: do NOT intercept, let PdfPreview scroll naturally
      return;
    }

    // Intercept ONLY Ctrl + Scroll so PdfPreview does not also scroll
    GestureBinding.instance.pointerSignalResolver.register(event, (evt) {
      if (evt is PointerScrollEvent) {
        final factor = evt.scrollDelta.dy < 0 ? 1.15 : (1 / 1.15);
        _applyDesktopZoom(_scale * factor, focalPoint: evt.localPosition);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        kIsWeb || MediaQuery.of(context).size.width >= 768;

    if (!isDesktop) {
      // Mobile / Touch: Native pinch-to-zoom inside InteractiveViewer
      return InteractiveViewer(
        transformationController: _mobileController,
        minScale: widget.minScale,
        maxScale: widget.maxScale,
        panEnabled: _scale > 1.01,
        scaleEnabled: true,
        child: widget.child,
      );
    }

    // PC / Web: Edge-style dark toolbar + pure Transform zoom (zero scroll-wheel fighting!)
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: const Color(0xFF2B2B2B),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Zoom Out (Ctrl + Scroll)',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: Colors.white,
                onPressed: _scale <= widget.minScale + 0.01
                    ? null
                    : () => _applyDesktopZoom(_scale / 1.15),
                icon: const Icon(Icons.remove),
              ),
              InkWell(
                onTap: _resetZoom,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 52),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3C3C3C),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Text(
                    '${(_scale * 100).round()}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Zoom In (Ctrl + Scroll)',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: Colors.white,
                onPressed: _scale >= widget.maxScale - 0.01
                    ? null
                    : () => _applyDesktopZoom(_scale * 1.15),
                icon: const Icon(Icons.add),
              ),
              const SizedBox(width: 8),
              Container(width: 1, height: 18, color: Colors.white24),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Fit to Screen / Reset Zoom',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: _scale > 1.01 ? Colors.white : Colors.white54,
                onPressed: _scale > 1.01 ? _resetZoom : null,
                icon: const Icon(Icons.fit_screen_rounded),
              ),
              const SizedBox(width: 8),
              const Text(
                'Ctrl + Scroll to zoom',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              _viewportSize =
                  Size(constraints.maxWidth, constraints.maxHeight);
              return Listener(
                onPointerSignal: _handleDesktopPointerSignal,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanUpdate: _scale > 1.01
                      ? (details) {
                          setState(() {
                            _panOffset = _clampPan(
                              _panOffset + details.delta,
                              _scale,
                              _viewportSize,
                            );
                          });
                        }
                      : null,
                  child: ClipRect(
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..translateByDouble(_panOffset.dx, _panOffset.dy, 0, 1)
                        ..scaleByDouble(_scale, _scale, 1, 1),
                      child: widget.child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
