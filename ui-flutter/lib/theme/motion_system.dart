import 'package:flutter/material.dart';

/// 全局动效偏好与 Material 3 曲线规范。
/// 所有页面转场、微交互、弹窗和展开动画都从这里读取时长与曲线，
/// 从而支持全局调节速度或开启“减弱动画”。
class CelesteMotion {
  CelesteMotion._();

  /// 动画倍速：1.0 = 标准，0.7 = 疾速，0.0 = 减弱动画（瞬时/极简淡入）。
  static double speedScale = 1.0;

  static bool get reduced => speedScale <= 0.05;

  static Duration scale(int ms) {
    if (reduced) return const Duration(milliseconds: 1);
    return Duration(milliseconds: (ms * speedScale).round().clamp(40, 1200));
  }

  static Duration get micro => scale(150);
  static Duration get fast => scale(220);
  static Duration get standard => scale(280);
  static Duration get emphasized => scale(380);

  /// Material 3 Emphasized Decelerate（进入、展开、弹出）
  static const Curve emphasizedDecel = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Material 3 Emphasized Accelerate（收起、退场）
  static const Curve emphasizedAccel = Cubic(0.3, 0.0, 0.8, 0.15);

  /// 标准桌面平滑曲线
  static const Curve standardCurve = Curves.easeOutCubic;

  /// 轻弹性回弹曲线（红心、浮现按钮）
  static const Curve gentleSpring = Cubic(0.22, 1.15, 0.36, 1.0);
}

/// 通用按压回弹容器：按下轻微缩放，松手柔和弹回，覆盖卡片、按钮与快捷入口。
class TactilePress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;
  final double pressedScale;
  final double hoverScale;
  final MouseCursor cursor;

  const TactilePress({
    super.key,
    required this.child,
    this.onTap,
    this.onSecondaryTap,
    this.pressedScale = 0.965,
    this.hoverScale = 1.0,
    this.cursor = SystemMouseCursors.click,
  });

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final targetScale = _pressed
        ? widget.pressedScale
        : (_hovered ? widget.hoverScale : 1.0);

    return MouseRegion(
      cursor: widget.onTap != null ? widget.cursor : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap != null ? (_) => setState(() => _pressed = true) : null,
        onTapUp: widget.onTap != null ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        onSecondaryTap: widget.onSecondaryTap,
        child: AnimatedScale(
          scale: CelesteMotion.reduced ? 1.0 : targetScale,
          duration: CelesteMotion.micro,
          curve: CelesteMotion.standardCurve,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 页面转场方向：
/// - tab: 主导航切换（淡入 + 轻微上浮）
/// - push: 钻入二级页面（右侧 Shared Axis 滑入）
/// - pop: 返回上一级（左侧 Shared Axis 退回）
enum PageTransitionKind { tab, push, pop }

/// 方向感知的全局页面切换容器。
class CelestePageSwitcher extends StatelessWidget {
  final Widget child;
  final PageTransitionKind kind;

  const CelestePageSwitcher({
    super.key,
    required this.child,
    required this.kind,
  });

  @override
  Widget build(BuildContext context) {
    final duration = kind == PageTransitionKind.tab
        ? CelesteMotion.fast
        : CelesteMotion.standard;

    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: CelesteMotion.micro,
      switchInCurve: CelesteMotion.emphasizedDecel,
      switchOutCurve: CelesteMotion.emphasizedAccel,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          fit: StackFit.expand,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (widget, animation) {
        if (CelesteMotion.reduced) {
          return FadeTransition(opacity: animation, child: widget);
        }

        final isIncoming = widget.key == child.key;
        final Offset beginOffset;
        switch (kind) {
          case PageTransitionKind.tab:
            beginOffset = isIncoming ? const Offset(0, 0.018) : const Offset(0, -0.012);
          case PageTransitionKind.push:
            beginOffset = isIncoming ? const Offset(0.045, 0) : const Offset(-0.025, 0);
          case PageTransitionKind.pop:
            beginOffset = isIncoming ? const Offset(-0.045, 0) : const Offset(0.025, 0);
        }

        final slide = Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: widget),
        );
      },
      child: child,
    );
  }
}

/// 平滑形变的播放/暂停图标。
class AnimatedPlayPauseIcon extends StatefulWidget {
  final bool isPlaying;
  final Color color;
  final double size;

  const AnimatedPlayPauseIcon({
    super.key,
    required this.isPlaying,
    required this.color,
    this.size = 26,
  });

  @override
  State<AnimatedPlayPauseIcon> createState() => _AnimatedPlayPauseIconState();
}

class _AnimatedPlayPauseIconState extends State<AnimatedPlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: CelesteMotion.fast,
      value: widget.isPlaying ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedPlayPauseIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = CelesteMotion.fast;
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedIcon(
      icon: AnimatedIcons.play_pause,
      progress: _controller,
      color: widget.color,
      size: widget.size,
    );
  }
}

/// 收藏红心弹出反馈按钮。
class AnimatedFavoriteButton extends StatelessWidget {
  final bool isFavorite;
  final Color activeColor;
  final Color inactiveColor;
  final double size;
  final VoidCallback onPressed;

  const AnimatedFavoriteButton({
    super.key,
    required this.isFavorite,
    required this.activeColor,
    required this.inactiveColor,
    this.size = 20,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: isFavorite ? '取消收藏' : '加入喜爱',
      onPressed: onPressed,
      icon: AnimatedSwitcher(
        duration: CelesteMotion.fast,
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: CurvedAnimation(parent: anim, curve: CelesteMotion.gentleSpring),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: Icon(
          isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey<bool>(isFavorite),
          color: isFavorite ? activeColor : inactiveColor,
          size: size,
        ),
      ),
    );
  }
}
