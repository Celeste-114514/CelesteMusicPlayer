import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';

Future<Map<String, dynamic>> audioRequest(
    CelestePipeClient client, String command,
    [Map<String, dynamic> args = const {}]) async {
  final reply = await client.sendCommand(command, args);
  if (reply['ok'] != true)
    throw StateError(reply['error']?.toString() ?? '连接失败');
  return Map<String, dynamic>.from(reply['data'] as Map? ?? {});
}

List<Map<String, dynamic>> audioRows(dynamic value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();
double audioNumber(dynamic value, [double fallback = 0]) =>
    value is num && value.isFinite ? value.toDouble() : fallback;

class AudioCard extends StatelessWidget {
  final SymfoniumPalette palette;
  final String title;
  final List<Widget> children;
  const AudioCard(
      {super.key,
      required this.palette,
      required this.title,
      required this.children});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: palette.rail,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: palette.accent,
                          fontSize: 18,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  ...children,
                ]),
          ),
        ),
      );
}

class AudioSlider extends StatefulWidget {
  final String label;
  final double value, min, max, step;
  final bool enabled;
  final ValueChanged<double> onCommit;
  const AudioSlider(
      {super.key,
      required this.label,
      required this.value,
      required this.min,
      required this.max,
      this.step = 1,
      this.enabled = true,
      required this.onCommit});
  @override
  State<AudioSlider> createState() => _AudioSliderState();
}

class _AudioSliderState extends State<AudioSlider> {
  double? draft;
  @override
  void didUpdateWidget(covariant AudioSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) draft = null;
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '${widget.label}: ${(draft ?? widget.value).toStringAsFixed(widget.step < 1 ? 2 : 0)}'),
        Slider(
            value: (draft ?? widget.value).clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: ((widget.max - widget.min) / widget.step)
                .round()
                .clamp(1, 24000),
            onChanged: widget.enabled ? (v) => setState(() => draft = v) : null,
            onChangeEnd: widget.enabled
                ? (v) {
                    setState(() => draft = null);
                    widget.onCommit(v);
                  }
                : null),
      ]);
}

Widget audioSelect<T>(String label, T? value, Map<T, String> options,
        ValueChanged<T>? onChanged) =>
    DropdownButtonFormField<T>(
        key: ValueKey('$label:$value'),
        initialValue: options.containsKey(value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: options.entries
            .map((e) => DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis)))
            .toList(),
        onChanged: onChanged == null
            ? null
            : (v) {
                if (v != null) onChanged(v);
              });
