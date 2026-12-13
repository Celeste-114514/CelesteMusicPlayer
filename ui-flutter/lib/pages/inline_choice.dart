import 'package:flutter/material.dart';

Widget inlineChoice<T>(String label, T? value, Map<T, String> options,
        ValueChanged<T>? onChanged) =>
    ExpansionTile(
        key: ValueKey((label, value)),
        title: Text(label),
        subtitle: Text(options[value] ?? '未选择'),
        enabled: onChanged != null && options.isNotEmpty,
        children: [
          for (final e in options.entries)
            ListTile(
                selected: e.key == value,
                title: Text(e.value),
                trailing: e.key == value ? const Icon(Icons.check) : null,
                onTap: onChanged == null ? null : () => onChanged(e.key))
        ]);
