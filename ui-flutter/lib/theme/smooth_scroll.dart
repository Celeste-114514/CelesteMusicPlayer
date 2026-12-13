import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'motion_system.dart';

/// 全局平滑惯性滚轮 ScrollBehavior。
/// 挂载到 MaterialApp.scrollBehavior 后，应用内所有 ListView / GridView /
/// SingleChildScrollView / ReorderableListView 的鼠标滚轮自动升级为
/// 60/120fps 物理阻尼平滑滚动，彻底告别一格一顿的跳变感。
class CelesteSmoothScrollBehavior extends MaterialScrollBehavior {
  const CelesteSmoothScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };

  @override
  Widget buildScrollbar(
      BuildContext context, Widget child, ScrollableDetails details) {
    return super.buildScrollbar(context, child, details);
  }

  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    return _SmoothWheelScope(
      axisDirection: details.direction,
      controller: details.controller,
      child: child,
    );
  }
}

class _SmoothWheelScope extends StatefulWidget {
  final AxisDirection axisDirection;
  final ScrollController? controller;
  final Widget child;

  const _SmoothWheelScope({
    required this.axisDirection,
    required this.controller,
    required this.child,
  });

  @override
  State<_SmoothWheelScope> createState() => _SmoothWheelScopeState();
}

class _SmoothWheelScopeState extends State<_SmoothWheelScope>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  ScrollPosition? _activePosition;
  double _targetPixels = 0;
  Duration _lastTick = Duration.zero;

  Axis get _axis => axisDirectionToAxis(widget.axisDirection);

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  ScrollPosition? _resolvePosition(BuildContext innerContext) {
    final ctrl = widget.controller;
    if (ctrl != null && ctrl.hasClients && ctrl.positions.length == 1) {
      return ctrl.position;
    }
    return Scrollable.maybeOf(innerContext)?.position;
  }

  void _onPointerSignal(BuildContext innerContext, PointerSignalEvent event) {
    if (CelesteMotion.reduced) return;
    if (event is! PointerScrollEvent) return;

    final pos = _resolvePosition(innerContext);
    if (pos == null || !pos.hasPixels || !pos.hasContentDimensions) return;

    // 根据轴向取出对应滚动增量
    var rawDelta =
        _axis == Axis.vertical ? event.scrollDelta.dy : event.scrollDelta.dx;
    if (widget.axisDirection == AxisDirection.up ||
        widget.axisDirection == AxisDirection.left) rawDelta = -rawDelta;
    if (rawDelta.abs() < 0.01) return;

    // 如果已经顶到边界且滚轮继续往边界外推，则不拦截，让外层可滚动容器接管
    final atMin = pos.pixels <= pos.minScrollExtent + 0.5 && rawDelta < 0;
    final atMax = pos.pixels >= pos.maxScrollExtent - 0.5 && rawDelta > 0;
    if (atMin || atMax) return;

    GestureBinding.instance.pointerSignalResolver.register(event,
        (PointerSignalEvent resolved) {
      if (!mounted) return;
      final currentPos = _resolvePosition(innerContext);
      if (currentPos == null ||
          !currentPos.hasPixels ||
          !currentPos.hasContentDimensions) return;

      final isActive =
          _ticker != null && _ticker!.isActive && _activePosition == currentPos;
      final base = isActive ? _targetPixels : currentPos.pixels;
      // 适当放大一点滚轮行程，让桌面浏览更轻快跟手
      final step = rawDelta * 1.18;
      _targetPixels = (base + step)
          .clamp(currentPos.minScrollExtent, currentPos.maxScrollExtent);
      _activePosition = currentPos;

      if (_ticker == null) {
        _ticker = createTicker(_onTick);
      }
      if (!_ticker!.isActive) {
        _lastTick = Duration.zero;
        _ticker!.start();
      }
    });
  }

  void _onTick(Duration elapsed) {
    final pos = _activePosition;
    if (!mounted ||
        pos == null ||
        !pos.hasPixels ||
        !pos.hasContentDimensions) {
      _stopTicker();
      return;
    }

    // A scrollbar drag starts outside this scope's hit path. Yield as soon as
    // the position begins a user-driven scroll activity as well.
    if (pos.isScrollingNotifier.value) {
      _stopTicker();
      return;
    }

    // 计算帧间隔 dt（秒），适配 60Hz / 120Hz / 144Hz / 240Hz 显示器
    final double dt = _lastTick == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final clampedTarget =
        _targetPixels.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final diff = clampedTarget - pos.pixels;

    if (diff.abs() < 0.45) {
      pos.jumpTo(clampedTarget);
      _stopTicker();
      return;
    }

    // 指数阻尼平滑追赶：速度随 CelesteMotion.speedScale 动态调整
    final lambda = 13.5 / CelesteMotion.speedScale.clamp(0.4, 2.0);
    final factor = 1.0 - math.exp(-lambda * dt);
    final next = (pos.pixels + diff * factor)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    pos.jumpTo(next);
  }

  void _stopTicker() {
    _ticker?.stop();
    _lastTick = Duration.zero;
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (innerContext) {
        return _SmoothWheelCapture(
          onPointerDown: _stopTicker,
          onPointerSignal: (event) => _onPointerSignal(innerContext, event),
          child: widget.child,
        );
      },
    );
  }
}

/// 在 hitTest 阶段先于内部 Scrollable 的 Listener 登记自身，从而在
/// PointerSignalEvent 派发时抢先向 pointerSignalResolver 注册平滑滚动，
/// 彻底拦截 Scrollable 原生的一帧跳变；对点击/拖拽/右键/悬停完全透明。
class _SmoothWheelCapture extends SingleChildRenderObjectWidget {
  final VoidCallback onPointerDown;
  final ValueChanged<PointerSignalEvent> onPointerSignal;

  const _SmoothWheelCapture({
    required this.onPointerDown,
    required this.onPointerSignal,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSmoothWheelCapture(
      onPointerDown: onPointerDown,
      onPointerSignal: onPointerSignal,
    );
  }

  @override
  void updateRenderObject(
      BuildContext context, _RenderSmoothWheelCapture renderObject) {
    renderObject
      ..onPointerDown = onPointerDown
      ..onPointerSignal = onPointerSignal;
  }
}

class _RenderSmoothWheelCapture extends RenderProxyBox {
  VoidCallback onPointerDown;
  ValueChanged<PointerSignalEvent> onPointerSignal;

  _RenderSmoothWheelCapture({
    required this.onPointerDown,
    required this.onPointerSignal,
  });

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    // 先将自己加入 hitTestResult，再递归子组件，确保 handleEvent 早于内部 Scrollable。
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      onPointerDown();
    } else if (event is PointerSignalEvent) {
      onPointerSignal(event);
    }
  }
}
