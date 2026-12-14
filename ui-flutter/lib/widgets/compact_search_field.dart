import 'package:flutter/material.dart';

import '../models/ui_profile.dart';
import 'profile_material.dart';

class CompactSearchField extends StatelessWidget {
  const CompactSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.height = 36,
    this.autofocus = false,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double height;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final glass =
        UiProfileController.instance.profile.surfaceMaterial != 'solid';
    final field = TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      autofocus: autofocus,
      textAlignVertical: TextAlignVertical.center,
      style: Theme.of(context).textTheme.bodySmall,
      decoration: InputDecoration(
        hintText: hint,
        hintMaxLines: 1,
        isDense: true,
        contentPadding: const EdgeInsetsDirectional.only(end: 12),
        prefixIcon: const Icon(Icons.search, size: 17),
        prefixIconConstraints:
            BoxConstraints.tightFor(width: 36, height: height),
        border: glass
            ? InputBorder.none
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(height / 2),
              ),
        enabledBorder: glass ? InputBorder.none : null,
        focusedBorder: glass ? InputBorder.none : null,
      ),
    );
    return SizedBox(
      height: height,
      child: glass
          ? ProfileMaterial(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(height / 2),
              interactive: true,
              child: field,
            )
          : field,
    );
  }
}
