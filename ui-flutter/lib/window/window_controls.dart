import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 与 Windows 原生壳（flutter_window.cpp）通信的无边框窗口控制接口。
class CelesteWindowControls {
  CelesteWindowControls._();

  static const MethodChannel _channel = MethodChannel('celeste/window');

  static Future<void> startDrag() async {
    try {
      await _channel.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  static Future<void> minimize() async {
    try {
      await _channel.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  static Future<void> show() async {
    try {
      await _channel.invokeMethod<void>('show');
    } catch (_) {}
  }

  static Future<bool> toggleMaximize() async {
    try {
      final res = await _channel.invokeMethod<bool>('toggleMaximize');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  static Future<bool> isMaximized() async {
    try {
      final res = await _channel.invokeMethod<bool>('isMaximized');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static void listenStateChanged(void Function(bool isMaximized) onChanged) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'windowStateChanged' && call.arguments is bool) {
        onChanged(call.arguments as bool);
      }
    });
  }
}

/// 自绘无标题栏顶栏：整条留白区域支持拖动与双击最大化，右上角仅放最小化/最大化/关闭三枚按钮。
class CelesteTitleBar extends StatefulWidget {
  final Color iconColor;
  final Color hoverBg;
  final double height;
  final List<Widget> leadingActions;

  const CelesteTitleBar({
    super.key,
    required this.iconColor,
    required this.hoverBg,
    this.height = 34,
    this.leadingActions = const [],
  });

  @override
  State<CelesteTitleBar> createState() => _CelesteTitleBarState();
}

class _CelesteTitleBarState extends State<CelesteTitleBar> {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    CelesteWindowControls.isMaximized().then((v) {
      if (mounted && v != _isMaximized) setState(() => _isMaximized = v);
    });
    CelesteWindowControls.listenStateChanged((maximized) {
      if (mounted && maximized != _isMaximized) {
        setState(() => _isMaximized = maximized);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => CelesteWindowControls.startDrag(),
              onDoubleTap: () async {
                final next = await CelesteWindowControls.toggleMaximize();
                if (mounted) setState(() => _isMaximized = next);
              },
              child: const SizedBox.expand(),
            ),
          ),
          if (widget.leadingActions.isNotEmpty) ...[
            ...widget.leadingActions,
            Container(
              width: 1,
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: widget.iconColor.withValues(alpha: 0.22),
            ),
          ],
          _CaptionButton(
            tooltip: '最小化',
            icon: Icons.remove_rounded,
            iconColor: widget.iconColor,
            hoverBg: widget.hoverBg,
            height: widget.height,
            onTap: CelesteWindowControls.minimize,
          ),
          _CaptionButton(
            tooltip: _isMaximized ? '向下还原' : '最大化',
            icon: _isMaximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
            iconSize: _isMaximized ? 13 : 14,
            iconColor: widget.iconColor,
            hoverBg: widget.hoverBg,
            height: widget.height,
            onTap: () async {
              final next = await CelesteWindowControls.toggleMaximize();
              if (mounted) setState(() => _isMaximized = next);
            },
          ),
          _CaptionButton(
            tooltip: '关闭',
            icon: Icons.close_rounded,
            iconSize: 16,
            iconColor: widget.iconColor,
            hoverBg: const Color(0xFFE81123),
            hoverIconColor: Colors.white,
            height: widget.height,
            onTap: CelesteWindowControls.close,
          ),
        ],
      ),
    );
  }
}

/// 顶栏右侧快捷辅助窗口图标按钮（风格与最小化/最大化一致，支持激活高亮）。
class CelesteTitleBarAction extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final Color iconColor;
  final Color hoverBg;
  final bool active;
  final Color? activeColor;
  final double height;
  final VoidCallback onTap;

  const CelesteTitleBarAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.hoverBg,
    this.active = false,
    this.activeColor,
    this.height = 34,
    required this.onTap,
  });

  @override
  State<CelesteTitleBarAction> createState() => _CelesteTitleBarActionState();
}

class _CelesteTitleBarActionState extends State<CelesteTitleBarAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.active
        ? (widget.activeColor ?? widget.iconColor)
        : widget.iconColor;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 36,
            height: widget.height,
            color: _hovered ? widget.hoverBg : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(widget.icon, size: 16, color: fg),
          ),
        ),
      ),
    );
  }
}

class _CaptionButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final double iconSize;
  final Color iconColor;
  final Color hoverBg;
  final Color? hoverIconColor;
  final double height;
  final VoidCallback onTap;

  const _CaptionButton({
    required this.tooltip,
    required this.icon,
    this.iconSize = 15,
    required this.iconColor,
    required this.hoverBg,
    this.hoverIconColor,
    required this.height,
    required this.onTap,
  });

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 46,
            height: widget.height,
            color: _hovered ? widget.hoverBg : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered ? (widget.hoverIconColor ?? widget.iconColor) : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
