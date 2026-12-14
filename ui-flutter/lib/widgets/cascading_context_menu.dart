import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ui_profile.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import 'profile_material.dart';

sealed class ContextMenuEntry<T> {
  const ContextMenuEntry();
}

class ContextMenuAction<T> extends ContextMenuEntry<T> {
  final String label;
  final IconData? icon;
  final T? value;
  final bool destructive;
  final bool enabled;
  const ContextMenuAction(
      {required this.label,
      this.value,
      this.icon,
      this.destructive = false,
      this.enabled = true});
}

class ContextMenuDivider<T> extends ContextMenuEntry<T> {
  const ContextMenuDivider();
}

class ContextMenuSubmenu<T> extends ContextMenuEntry<T> {
  final String label;
  final IconData? icon;
  final List<ContextMenuEntry<T>> items;

  /// Optional lazy loader. Its result is ignored after switching or dismissal.
  final Future<List<ContextMenuEntry<T>>> Function()? loadItems;
  const ContextMenuSubmenu(
      {required this.label, this.icon, this.items = const [], this.loadItems});
}

Future<T?> showCascadingContextMenu<T>(
  BuildContext context, {
  required Offset position,
  required SymfoniumPalette palette,
  required List<ContextMenuEntry<T>> items,
  double minWidth = 240,
  double maxWidth = 310,
}) {
  assert(minWidth > 0 && maxWidth >= minWidth);
  final navigator = Navigator.of(context, rootNavigator: true);
  final box = navigator.overlay!.context.findRenderObject()! as RenderBox;
  return navigator.push<T>(_MenuRoute<T>(
      position: box.globalToLocal(position),
      palette: palette,
      items: items,
      minWidth: minWidth,
      maxWidth: maxWidth,
      reduceMotion:
          CelesteMotion.reduced || MediaQuery.disableAnimationsOf(context)));
}

class _MenuRoute<T> extends PopupRoute<T> {
  final Offset position;
  final SymfoniumPalette palette;
  final List<ContextMenuEntry<T>> items;
  final double minWidth, maxWidth;
  final bool reduceMotion;
  _MenuRoute(
      {required this.position,
      required this.palette,
      required this.items,
      required this.minWidth,
      required this.maxWidth,
      required this.reduceMotion});
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => '关闭菜单';
  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : CelesteMotion.scale(160);
  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : CelesteMotion.scale(110);
  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      _Cascade<T>(route: this, animation: animation);
}

class _Panel<T> {
  final List<ContextMenuEntry<T>> items;
  final Rect anchor;
  final ContextMenuSubmenu<T>? owner;
  _Panel(this.items, this.anchor, [this.owner]);
}

class _Cascade<T> extends StatefulWidget {
  final _MenuRoute<T> route;
  final Animation<double> animation;
  const _Cascade({required this.route, required this.animation});
  @override
  State<_Cascade<T>> createState() => _CascadeState<T>();
}

class _CascadeState<T> extends State<_Cascade<T>> {
  final _stackKey = GlobalKey();
  final _focus = FocusNode();
  final _panels = <_Panel<T>>[];
  Timer? _switchTimer;
  int _generation = 0;
  int _panelSlots = 1;
  @override
  void initState() {
    super.initState();
    _panels.add(_Panel(
        widget.route.items,
        Rect.fromLTWH(
            widget.route.position.dx, widget.route.position.dy, 0, 0)));
  }

  @override
  void dispose() {
    _switchTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _trim(int depth) {
    _generation++;
    if (_panels.length > depth + 1)
      _panels.removeRange(depth + 1, _panels.length);
  }

  void _hover(int depth, ContextMenuEntry<T> entry, BuildContext rowContext,
      {bool tapped = false}) {
    _switchTimer?.cancel();
    if (entry is ContextMenuSubmenu<T> &&
        _panels.length > depth + 1 &&
        identical(_panels[depth + 1].owner, entry)) return;
    if (entry is! ContextMenuSubmenu<T> && _panels.length <= depth + 1) return;
    void change() {
      if (!mounted || !rowContext.mounted || !widget.route.isCurrent) return;
      final row = rowContext.findRenderObject()! as RenderBox;
      final stack = _stackKey.currentContext!.findRenderObject()! as RenderBox;
      final anchor = row.localToGlobal(Offset.zero, ancestor: stack) & row.size;
      setState(() {
        _trim(depth);
        if (entry is ContextMenuSubmenu<T>) {
          _panels.add(_Panel(
              entry.loadItems == null
                  ? entry.items
                  : [ContextMenuAction<T>(label: '正在加载...', enabled: false)],
              anchor,
              entry));
          _panelSlots = math.max(_panelSlots, _panels.length);
        }
      });
      if (entry is ContextMenuSubmenu<T> && entry.loadItems != null) {
        final generation = _generation;
        Future.sync(entry.loadItems!).then((items) {
          if (mounted && widget.route.isCurrent && generation == _generation)
            setState(() {
              _panels[depth + 1] = _Panel(items, anchor, entry);
            });
        }, onError: (Object error, StackTrace trace) {
          if (mounted && widget.route.isCurrent && generation == _generation)
            setState(() {
              _panels[depth + 1] = _Panel(
                  [ContextMenuAction<T>(label: '加载失败，请重试', enabled: false)],
                  anchor,
                  entry);
            });
        });
      }
    }

    // Keep the existing child open while the pointer crosses other rows diagonally.
    if (!tapped && _panels.length > depth + 1) {
      _switchTimer = Timer(const Duration(milliseconds: 140), change);
    } else {
      change();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.route;
    final p = r.palette;
    final material = UiProfileController.instance.profile.surfaceMaterial;
    Widget panelShell(Widget child) {
      if (material != 'solid') {
        return ProfileMaterial(
            color: p.surfaceHigh,
            borderRadius: BorderRadius.circular(14),
            elevated: true,
            child: child);
      }
      return Material(
        color: p.surfaceHigh,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: .25),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }

    Widget panel(int depth) {
      final panel = _panels[depth];
      return CustomSingleChildLayout(
        key: ObjectKey(panel.owner),
        delegate: _PanelLayout(panel.anchor, depth == 0, r.minWidth, r.maxWidth,
            MediaQuery.paddingOf(context)),
        child: _MenuMotion(
            animation: widget.animation,
            child: MouseRegion(
              onEnter: (_) => _switchTimer?.cancel(),
              child: panelShell(NotificationListener<ScrollNotification>(
                  onNotification: (_) {
                    if (_panels.length > depth + 1) {
                      _switchTimer?.cancel();
                      setState(() => _trim(depth));
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final entry in panel.items)
                          if (entry is ContextMenuDivider<T>)
                            Divider(height: 9, color: p.border)
                          else
                            Builder(builder: (rowContext) {
                              final sub =
                                  entry is ContextMenuSubmenu<T> ? entry : null;
                              final action =
                                  entry is ContextMenuAction<T> ? entry : null;
                              final color = action?.destructive == true
                                  ? Colors.red
                                  : p.onBg;
                              final active = _panels.length > depth + 1 &&
                                  identical(_panels[depth + 1].owner, entry);
                              return MouseRegion(
                                  onEnter: (_) =>
                                      _hover(depth, entry, rowContext),
                                  child: InkWell(
                                    onTap: action?.enabled == false
                                        ? null
                                        : () {
                                            if (sub != null) {
                                              _hover(depth, entry, rowContext,
                                                  tapped: true);
                                            } else {
                                              Navigator.pop(
                                                  context, action?.value);
                                            }
                                          },
                                    hoverColor: (action?.destructive == true
                                            ? Colors.red
                                            : p.accent)
                                        .withValues(alpha: .12),
                                    child: Container(
                                        color: active
                                            ? p.accent.withValues(alpha: .12)
                                            : null,
                                        constraints:
                                            const BoxConstraints(minHeight: 38),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 8),
                                        child: Row(children: [
                                          Icon(sub?.icon ?? action?.icon,
                                              size: 19,
                                              color: action?.destructive == true
                                                  ? Colors.red
                                                  : p.accent),
                                          const SizedBox(width: 12),
                                          Expanded(
                                              child: Text(
                                                  sub?.label ?? action!.label,
                                                  style: TextStyle(
                                                      fontSize: 14,
                                                      color: action?.enabled ==
                                                              false
                                                          ? p.muted
                                                          : color))),
                                          if (sub != null)
                                            Icon(Icons.chevron_right,
                                                size: 18, color: p.muted),
                                        ])),
                                  ));
                            }),
                      ])),
              )),
            )),
      );
    }

    return Focus(
        autofocus: true,
        focusNode: _focus,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            if (r.isCurrent) Navigator.pop(context);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(key: _stackKey, children: [
          Positioned.fill(child: panel(0)),
          for (var depth = 1; depth < _panelSlots; depth++)
            Positioned.fill(
              child: AnimatedSwitcher(
                duration:
                    r.reduceMotion ? Duration.zero : CelesteMotion.scale(130),
                reverseDuration:
                    r.reduceMotion ? Duration.zero : CelesteMotion.scale(90),
                switchInCurve: Curves.easeOutCubic,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final child in previous)
                      IgnorePointer(key: child.key, child: child),
                    if (current != null) current,
                  ],
                ),
                child: depth < _panels.length ? panel(depth) : null,
              ),
            ),
        ]));
  }
}

class _MenuMotion extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;

  const _MenuMotion({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final progress = Curves.easeOutCubic.transform(animation.value);
          return IgnorePointer(
            ignoring: !animation.isCompleted,
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: .96 + .04 * progress,
                alignment: Alignment.topLeft,
                transformHitTests: false,
                child: child,
              ),
            ),
          );
        },
      );
}

class _PanelLayout extends SingleChildLayoutDelegate {
  final Rect anchor;
  final bool root;
  final double minWidth, maxWidth;
  final EdgeInsets padding;
  _PanelLayout(
      this.anchor, this.root, this.minWidth, this.maxWidth, this.padding);
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(maxWidth,
        math.max(0.0, constraints.maxWidth - padding.horizontal - 16));
    return BoxConstraints(
        minWidth: math.min(minWidth, width),
        maxWidth: width,
        maxHeight: math.max(0, constraints.maxHeight - padding.vertical - 16));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = padding.left + 8;
    final right =
        math.max(left, size.width - padding.right - childSize.width - 8);
    var x = root ? anchor.left : anchor.right;
    if (!root && x > right) x = anchor.left - childSize.width;
    return Offset(
        x.clamp(left, right),
        anchor.top.clamp(
            padding.top + 8,
            math.max(padding.top + 8,
                size.height - padding.bottom - childSize.height - 8)));
  }

  @override
  bool shouldRelayout(covariant _PanelLayout oldDelegate) => true;
}
