import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/ironiq_theme.dart';

/// Draws a crisp dashed/dotted rounded-rectangle border outline in
/// [color] to indicate the exact drop location during workout drag-reorder.
class DottedDropOutlinePainter extends CustomPainter {
  const DottedDropOutlinePainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.radius = 14.0,
    this.dashLength = 6.0,
    this.gapLength = 4.0,
  });

  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashLength;
  final double gapLength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0, size.width - strokeWidth),
        math.max(0, size.height - strokeWidth),
      ),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    final dashedPath = Path();
    for (final PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        dashedPath.addPath(
          metric.extractPath(distance, next),
          Offset.zero,
        );
        distance += dashLength + gapLength;
      }
    }
    canvas.drawPath(dashedPath, paint);
  }

  @override
  bool shouldRepaint(covariant DottedDropOutlinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius ||
        oldDelegate.dashLength != dashLength ||
        oldDelegate.gapLength != gapLength;
  }
}

/// Live drop-slot target showing BOTH an accent insertion indicator line
/// (with circular end-caps) AND a dotted rounded-rect border outline.
class DottedDropSlotIndicator extends StatelessWidget {
  const DottedDropSlotIndicator({
    super.key,
    this.height = 56.0,
    this.bottomMargin = 8.0,
    this.label = 'Drop here',
  });

  final double height;
  final double bottomMargin;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    return SizedBox(
      height: height + 12 + bottomMargin,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomMargin),
        child: Column(
          children: [
            // Crisp accent indicator line with 6x6 circular end-caps
            SizedBox(
              key: const Key('drag-drop-indicator-line'),
              height: 6,
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.accentSignal,
                    ),
                  ),
                  Expanded(
                    child: Container(
                      height: 2.5,
                      color: palette.accentSignal,
                    ),
                  ),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.accentSignal,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Full-height dotted border outline box matching compact card 1:1
            SizedBox(
              key: const Key('drag-drop-dotted-outline'),
              height: height,
              width: double.infinity,
              child: CustomPaint(
                foregroundPainter: DottedDropOutlinePainter(
                  color: palette.accentSignal,
                  strokeWidth: 1.5,
                  radius: 14,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.accentSignalTint.withValues(
                      alpha: palette.isDark ? 0.36 : 0.55,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.south_rounded,
                        size: 14,
                        color: palette.accentSignal,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
                          color: palette.accentSignal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Elevated, contrast-shifted floating proxy shell rendered in the [Overlay]
/// while a card is actively being dragged.
class DraggedCardProxyShell extends StatelessWidget {
  const DraggedCardProxyShell({
    super.key,
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    return AnimatedBuilder(
      animation: animation,
      builder: (ctx, builtChild) {
        final t = Curves.easeOutCubic.transform(animation.value.clamp(0.0, 1.0));
        final scale = 1.0 + (0.015 * t);
        return Transform.scale(
          scale: scale,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (palette.isDark ? 0.45 : 0.22) * t,
                  ),
                  blurRadius: (palette.isDark ? 18 : 22) * t,
                  offset: Offset(0, (palette.isDark ? 8 : 10) * t),
                ),
                BoxShadow(
                  color: palette.accentSignal.withValues(
                    alpha: (palette.isDark ? 0.18 : 0.16) * t,
                  ),
                  blurRadius: (palette.isDark ? 8 : 12) * t,
                  offset: Offset(0, (palette.isDark ? 2 : 4) * t),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(14),
              child: builtChild,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Inherited handle scope so [CollapsibleReorderDragHandle] anywhere inside an
/// item can start a delayed long-press drag on the enclosing
/// [SliverCollapsibleReorderList].
class _CollapsibleReorderScope extends InheritedWidget {
  const _CollapsibleReorderScope({
    required this.state,
    required super.child,
  });

  final SliverCollapsibleReorderListState state;

  static SliverCollapsibleReorderListState? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_CollapsibleReorderScope>()
        ?.state;
  }

  @override
  bool updateShouldNotify(_CollapsibleReorderScope oldWidget) {
    return oldWidget.state != state;
  }
}

/// Dedicated `44dp` tap-and-hold drag handle that enters collapsible reorder
/// mode on long-press without interfering with normal scrolling or taps.
class CollapsibleReorderDragHandle extends StatelessWidget {
  const CollapsibleReorderDragHandle({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  final int index;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: enabled
          ? (PointerDownEvent event) {
              _CollapsibleReorderScope.maybeOf(context)?.startDelayedDrag(
                index: index,
                event: event,
              );
            }
          : null,
      child: child,
    );
  }
}

/// A sliver list for [CustomScrollView] that supports:
/// - Tap-and-hold on [CollapsibleReorderDragHandle] to enter drag mode.
/// - Instant collapse of ALL cards (including the dragged proxy card) into
///   compact thin rows so 7+ items are visible simultaneously.
/// - Shifted-contrast, drop-shadowed floating proxy card under the finger.
/// - Live drop-slot indicator line + dotted border outline at the exact
///   target slot.
/// - Smooth [EdgeDraggingAutoScroller] when dragging near the top or bottom
///   edges of the [CustomScrollView].
/// - Clean expand-back and state reset on release or cancel.
class SliverCollapsibleReorderList extends StatefulWidget {
  const SliverCollapsibleReorderList({
    super.key,
    required this.itemCount,
    required this.itemIdBuilder,
    required this.itemBuilder,
    required this.proxyBuilder,
    required this.onReorder,
    this.onDragModeChanged,
    this.compactRowHeight = 56.0,
    this.compactBottomMargin = 8.0,
    this.autoScrollerVelocityScalar = 50.0,
    this.dropLabel = 'Drop here',
  });

  final int itemCount;
  final String Function(int index) itemIdBuilder;
  final Widget Function(
    BuildContext context,
    int index,
    bool isReorderMode,
    bool isBeingDragged,
  ) itemBuilder;
  final Widget Function(BuildContext context, int index) proxyBuilder;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<bool>? onDragModeChanged;
  final double compactRowHeight;
  final double compactBottomMargin;
  final double autoScrollerVelocityScalar;
  final String dropLabel;

  @override
  State<SliverCollapsibleReorderList> createState() =>
      SliverCollapsibleReorderListState();
}

class SliverCollapsibleReorderListState
    extends State<SliverCollapsibleReorderList>
    with TickerProviderStateMixin {
  int? _draggedIndex;
  int? _dropTargetIndex;
  Offset _dragStartGlobalPosition = Offset.zero;
  Offset _pointerGlobalPosition = Offset.zero;
  double _proxyLeft = 18.0;
  double _proxyWidth = 320.0;

  DelayedMultiDragGestureRecognizer? _recognizer;
  OverlayEntry? _overlayEntry;
  AnimationController? _proxyAnimController;
  EdgeDraggingAutoScroller? _autoScroller;
  bool _hasMovedSinceStart = false;

  /// Keys for each currently rendered item by its stable ID so we can measure
  /// card bounds on drag start and hit-test midpoints during drag.
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};
  final GlobalKey _dropSlotKey = GlobalKey(debugLabel: 'reorder-drop-slot');

  bool get isDragging => _draggedIndex != null;

  GlobalKey _keyForId(String id) {
    return _itemKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'reorder-$id'));
  }

  /// Keeps the drop slot accordion-anchored under the user's thumb as cards
  /// collapse above/below it, while clamping any stale overscroll.
  void _anchorDropSlotUnderPointerPostFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !isDragging || _hasMovedSinceStart) return;
      final sc = Scrollable.maybeOf(context);
      if (sc == null || !sc.position.hasContentDimensions) return;
      final pos = sc.position;
      final dropBox =
          _dropSlotKey.currentContext?.findRenderObject() as RenderBox?;
      if (dropBox != null && dropBox.hasSize && dropBox.attached) {
        final dropCenterY =
            dropBox.localToGlobal(Offset.zero).dy + (dropBox.size.height / 2);
        final desired = (pos.pixels + (dropCenterY - _pointerGlobalPosition.dy))
            .clamp(pos.minScrollExtent, pos.maxScrollExtent)
            .toDouble();
        if ((desired - pos.pixels).abs() > 0.5) {
          pos.jumpTo(desired);
        }
        return;
      }
      final clamped =
          pos.pixels.clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
      if ((clamped - pos.pixels).abs() > 0.5) {
        pos.jumpTo(clamped);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SliverCollapsibleReorderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemCount != oldWidget.itemCount && isDragging) {
      _cleanupDragResources();
      _draggedIndex = null;
      _dropTargetIndex = null;
      _hasMovedSinceStart = false;
      if (widget.onDragModeChanged != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onDragModeChanged?.call(false);
        });
      }
    }
    // Prune stale keys for removed items
    final validIds = <String>{
      for (var i = 0; i < widget.itemCount; i++) widget.itemIdBuilder(i),
    };
    _itemKeys.removeWhere((id, _) => !validIds.contains(id));
  }

  @override
  void dispose() {
    _cleanupDragResources();
    super.dispose();
  }

  /// Called by [CollapsibleReorderDragHandle] on pointer down.
  void startDelayedDrag({
    required int index,
    required PointerDownEvent event,
  }) {
    if (index < 0 || index >= widget.itemCount || widget.itemCount < 2) {
      return;
    }
    if (isDragging) {
      _cancelDrag();
    }
    _recognizer?.dispose();
    _recognizer = null;

    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    final recognizer = DelayedMultiDragGestureRecognizer(debugOwner: this)
      ..gestureSettings = gestureSettings
      ..onStart = (Offset position) => _handleDragStart(index, position);
    _recognizer = recognizer;
    recognizer.addPointer(event);
  }

  Drag? _handleDragStart(int index, Offset globalPosition) {
    if (!mounted || index < 0 || index >= widget.itemCount) {
      return null;
    }

    // Measure card horizontal bounds before collapsing so the floating proxy
    // aligns pixel-perfectly with the list column.
    final itemId = widget.itemIdBuilder(index);
    final itemBox =
        _itemKeys[itemId]?.currentContext?.findRenderObject() as RenderBox?;
    if (itemBox != null && itemBox.hasSize) {
      final topLeft = itemBox.localToGlobal(Offset.zero);
      _proxyLeft = topLeft.dx;
      _proxyWidth = itemBox.size.width;
    } else {
      final screenWidth = MediaQuery.sizeOf(context).width;
      _proxyLeft = 18.0;
      _proxyWidth = math.max(200.0, screenWidth - 36.0);
    }

    HapticFeedback.mediumImpact();

    final scrollable = Scrollable.maybeOf(context);
    if (scrollable != null) {
      _autoScroller = EdgeDraggingAutoScroller(
        scrollable,
        onScrollViewScrolled: _handleAutoScrolled,
        velocityScalar: widget.autoScrollerVelocityScalar,
      );
    }

    _proxyAnimController?.dispose();
    _proxyAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )
      ..addListener(() {
        if (mounted && isDragging && !_hasMovedSinceStart) {
          _anchorDropSlotUnderPointerPostFrame();
        }
      })
      ..forward();

    setState(() {
      _draggedIndex = index;
      _dropTargetIndex = index;
      _dragStartGlobalPosition = globalPosition;
      _pointerGlobalPosition = globalPosition;
      _hasMovedSinceStart = false;
    });
    widget.onDragModeChanged?.call(true);

    final overlay = Overlay.of(context, rootOverlay: false);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: overlay.context,
    );
    _overlayEntry = OverlayEntry(
      builder: (overlayCtx) => capturedThemes.wrap(
        _buildOverlayProxy(overlayCtx),
      ),
    );
    overlay.insert(_overlayEntry!);

    _anchorDropSlotUnderPointerPostFrame();

    return _CollapsibleDrag(
      onUpdate: _handleDragUpdate,
      onEnd: _handleDragEnd,
      onCancel: _handleDragCancel,
    );
  }

  Widget _buildOverlayProxy(BuildContext overlayContext) {
    final draggedIdx = _draggedIndex;
    if (draggedIdx == null ||
        draggedIdx < 0 ||
        draggedIdx >= widget.itemCount ||
        _proxyAnimController == null) {
      return const SizedBox.shrink();
    }

    final overlayBox =
        Overlay.of(overlayContext).context.findRenderObject() as RenderBox?;
    final overlayOrigin =
        overlayBox != null ? overlayBox.localToGlobal(Offset.zero) : Offset.zero;
    final overlayHeight =
        overlayBox?.size.height ?? MediaQuery.sizeOf(overlayContext).height;

    final rawTop =
        _pointerGlobalPosition.dy - overlayOrigin.dy - (widget.compactRowHeight / 2);
    final clampedTop = rawTop
        .clamp(
          0.0,
          math.max(0.0, overlayHeight - widget.compactRowHeight),
        )
        .toDouble();
    final left = _proxyLeft - overlayOrigin.dx;

    return Positioned(
      left: left,
      top: clampedTop,
      width: _proxyWidth,
      child: IgnorePointer(
        child: DraggedCardProxyShell(
          animation: _proxyAnimController!.view,
          child: widget.proxyBuilder(overlayContext, draggedIdx),
        ),
      ),
    );
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!mounted || !isDragging) return;
    _pointerGlobalPosition = details.globalPosition;
    if (!_hasMovedSinceStart &&
        (_pointerGlobalPosition - _dragStartGlobalPosition).distance >= 6.0) {
      _hasMovedSinceStart = true;
    }
    _overlayEntry?.markNeedsBuild();
    _updateDropTargetFromPointer();
    if (_hasMovedSinceStart) {
      _triggerEdgeAutoScroll();
    }
  }

  void _handleAutoScrolled() {
    if (!mounted || !isDragging) return;
    _updateDropTargetFromPointer();
    _triggerEdgeAutoScroll();
  }

  void _triggerEdgeAutoScroll() {
    final autoScroller = _autoScroller;
    final scrollable = Scrollable.maybeOf(context);
    if (autoScroller == null || scrollable == null) return;

    final scrollBox = scrollable.context.findRenderObject() as RenderBox?;
    if (scrollBox == null || !scrollBox.hasSize) return;

    // Pad the compact drag target vertically by an edge hot-zone (44px each
    // side) plus any bottom navbar obstruction under Scaffold.extendBody so
    // dragging near the top or ~72px above the visible bottom navbar triggers
    // smooth auto-scrolling, while guaranteeing rect height < viewport height.
    final viewportHeight = scrollBox.size.height;
    final viewportWidth = scrollBox.size.width;
    const edgePad = 44.0;
    final bottomObstruction = MediaQuery.paddingOf(scrollable.context).bottom;
    final maxRectHeight = math.max(24.0, viewportHeight - 16.0);
    final topExtent = math.min(
      (widget.compactRowHeight / 2) + edgePad,
      maxRectHeight / 2,
    );
    final bottomExtent = math.min(
      (widget.compactRowHeight / 2) + edgePad + bottomObstruction,
      math.max(0.0, maxRectHeight - topExtent),
    );
    final targetWidth =
        math.min(_proxyWidth, math.max(24.0, viewportWidth - 4.0));
    final dragTargetRect = Rect.fromLTRB(
      _proxyLeft,
      _pointerGlobalPosition.dy - topExtent,
      _proxyLeft + targetWidth,
      _pointerGlobalPosition.dy + bottomExtent,
    );
    autoScroller.startAutoScrollIfNecessary(dragTargetRect);
  }

  void _updateDropTargetFromPointer() {
    final draggedIdx = _draggedIndex;
    if (draggedIdx == null || !_hasMovedSinceStart) return;

    final pointerY = _pointerGlobalPosition.dy;
    final remainingIndices = <int>[
      for (var i = 0; i < widget.itemCount; i++)
        if (i != draggedIdx) i,
    ];
    if (remainingIndices.isEmpty) return;

    int? minMountedPos;
    var aboveCount = 0;
    for (var pos = 0; pos < remainingIndices.length; pos++) {
      final origIdx = remainingIndices[pos];
      final id = widget.itemIdBuilder(origIdx);
      final box =
          _itemKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) {
        continue;
      }
      minMountedPos ??= pos;
      final topLeft = box.localToGlobal(Offset.zero);
      final midY = topLeft.dy + (box.size.height / 2);
      if (midY < pointerY) {
        aboveCount += 1;
      }
    }

    if (minMountedPos == null) return;
    final nextDropIndex =
        (minMountedPos + aboveCount).clamp(0, widget.itemCount - 1);
    if (nextDropIndex != _dropTargetIndex) {
      HapticFeedback.selectionClick();
      setState(() {
        _dropTargetIndex = nextDropIndex;
      });
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!mounted || !isDragging) return;
    final oldIndex = _draggedIndex!;
    final newIndex = _hasMovedSinceStart ? (_dropTargetIndex ?? oldIndex) : oldIndex;
    _finishDrag(
      commitReorder: oldIndex != newIndex,
      oldIndex: oldIndex,
      newIndex: newIndex,
    );
  }

  void _handleDragCancel() {
    if (!mounted) return;
    _cancelDrag();
  }

  void _cancelDrag() {
    _finishDrag(commitReorder: false);
  }

  void _finishDrag({
    required bool commitReorder,
    int? oldIndex,
    int? newIndex,
  }) {
    _cleanupDragResources();
    if (mounted) {
      setState(() {
        _draggedIndex = null;
        _dropTargetIndex = null;
        _hasMovedSinceStart = false;
      });
      widget.onDragModeChanged?.call(false);
    }
    if (commitReorder && oldIndex != null && newIndex != null) {
      widget.onReorder(oldIndex, newIndex);
    }
  }

  void _cleanupDragResources() {
    _autoScroller?.stopAutoScroll();
    _autoScroller = null;
    _overlayEntry?.remove();
    _overlayEntry?.dispose();
    _overlayEntry = null;
    _proxyAnimController?.dispose();
    _proxyAnimController = null;
    _recognizer?.dispose();
    _recognizer = null;
  }

  @override
  Widget build(BuildContext context) {
    final dragging = isDragging;
    final draggedIdx = _draggedIndex;
    final dropIdx = _dropTargetIndex;

    // Build visual slot list during drag:
    // the (itemCount - 1) non-dragged items plus the live dotted drop slot at
    // dropIdx. When not dragging, render items 0..itemCount-1 normally.
    final List<int?> visualSlots;
    if (dragging && draggedIdx != null && dropIdx != null) {
      final remaining = <int?>[
        for (var i = 0; i < widget.itemCount; i++)
          if (i != draggedIdx) i,
      ];
      final insertAt = dropIdx.clamp(0, remaining.length);
      remaining.insert(insertAt, null); // null represents the live drop slot
      visualSlots = remaining;
    } else {
      visualSlots = <int?>[for (var i = 0; i < widget.itemCount; i++) i];
    }

    // Build key -> visualPos index so SliverList preserves element/state
    // identity across slot shifts and collapse/expand without remounting.
    final keyToVisualPos = <Key, int>{};
    for (var pos = 0; pos < visualSlots.length; pos++) {
      final origIdx = visualSlots[pos];
      if (origIdx == null) {
        keyToVisualPos[_dropSlotKey] = pos;
      } else {
        keyToVisualPos[_keyForId(widget.itemIdBuilder(origIdx))] = pos;
      }
    }

    return _CollapsibleReorderScope(
      state: this,
      child: SliverList(
        delegate: SliverChildBuilderDelegate(
          (ctx, visualPos) {
            final originalIdx = visualSlots[visualPos];
            if (originalIdx == null) {
              return DottedDropSlotIndicator(
                key: _dropSlotKey,
                height: widget.compactRowHeight,
                bottomMargin: widget.compactBottomMargin,
                label: widget.dropLabel,
              );
            }
            final id = widget.itemIdBuilder(originalIdx);
            return KeyedSubtree(
              key: _keyForId(id),
              child: widget.itemBuilder(ctx, originalIdx, dragging, false),
            );
          },
          childCount: visualSlots.length,
          findChildIndexCallback: (Key key) => keyToVisualPos[key],
        ),
      ),
    );
  }
}

class _CollapsibleDrag extends Drag {
  _CollapsibleDrag({
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
  });

  final ValueChanged<DragUpdateDetails> onUpdate;
  final ValueChanged<DragEndDetails> onEnd;
  final VoidCallback onCancel;

  @override
  void update(DragUpdateDetails details) => onUpdate(details);

  @override
  void end(DragEndDetails details) => onEnd(details);

  @override
  void cancel() => onCancel();
}
