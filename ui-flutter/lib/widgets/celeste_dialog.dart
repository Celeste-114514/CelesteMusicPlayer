import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ui_profile.dart';
import '../theme/symfonium_theme.dart';
import 'profile_material.dart';

class CelesteDialog extends StatelessWidget {
  const CelesteDialog(
      {super.key,
      required this.title,
      this.subtitle,
      this.icon,
      required this.content,
      this.actions = const [],
      this.maxWidth = 460});
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget content;
  final List<Widget> actions;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = UiProfileController.instance.profile;
    final solid = profile.surfaceMaterial == 'solid';
    final p = SymfoniumPalette.fromProfile(profile, theme.brightness,
        dynamicCoverSeed: theme.colorScheme.primary);
    final radius = BorderRadius.circular(profile.cornerRadius);
    return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(16),
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ProfileMaterial(
            color: p.surfaceHigh,
            borderRadius: radius,
            elevated: !solid,
            child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                    borderRadius: radius,
                    border: solid ? Border.all(color: p.border) : null),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                      child: Row(children: [
                        if (icon != null) ...[
                          CircleAvatar(
                              radius: 19,
                              backgroundColor: p.tonal,
                              foregroundColor: p.tonalText,
                              child: Icon(icon, size: 21)),
                          const SizedBox(width: 12)
                        ],
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      color: p.onBg,
                                      fontWeight: FontWeight.w600)),
                              if (subtitle != null)
                                Text(subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.muted))
                            ])),
                        IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.pop(context),
                            icon: Icon(Icons.close_rounded, color: p.muted))
                      ])),
                  Divider(height: 1, color: p.border),
                  Flexible(
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: SizedBox(
                              width: double.infinity, child: content))),
                  if (actions.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                alignment: WrapAlignment.end,
                                children: actions)))
                ]))));
  }
}

TextButton _cancel(BuildContext c) =>
    TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消'));

Future<bool> showCelesteConfirmDialog(BuildContext context,
        {required String title,
        required String message,
        String confirmLabel = '确定',
        bool destructive = false}) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) {
          final colors = Theme.of(c).colorScheme;
          return CelesteDialog(
              title: title,
              icon: destructive
                  ? Icons.delete_outline_rounded
                  : Icons.help_outline_rounded,
              content: Text(message),
              actions: [
                _cancel(c),
                FilledButton(
                    style: destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: colors.error,
                            foregroundColor: colors.onError)
                        : null,
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(confirmLabel))
              ]);
        }) ??
    false;

Future<String?> showCelesteInputDialog(BuildContext context,
    {required String title,
    String initialValue = '',
    String? label,
    String confirmLabel = '保存',
    int? maxLength,
    bool obscureText = false,
    bool allowEmpty = false,
    bool trim = true,
    String? Function(String)? validator}) {
  final form = GlobalKey<FormState>();
  var draft = initialValue;
  return showDialog<String>(
      context: context,
      builder: (c) {
        String value(String text) => trim ? text.trim() : text;
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(c, value(draft));
        }

        return CelesteDialog(
            title: title,
            icon: Icons.edit_outlined,
            content: Form(
                key: form,
                child: TextFormField(
                    initialValue: initialValue,
                    autofocus: true,
                    obscureText: obscureText,
                    maxLength: maxLength,
                    decoration: InputDecoration(
                        labelText: label,
                        filled: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                                UiProfileController
                                    .instance.profile.cornerRadius),
                            borderSide: BorderSide.none)),
                    validator: (text) {
                      final input = value(text ?? '');
                      return !allowEmpty && input.isEmpty
                          ? '内容不能为空'
                          : validator?.call(input);
                    },
                    onChanged: (v) => draft = v,
                    onFieldSubmitted: (_) => submit())),
            actions: [
              _cancel(c),
              FilledButton(onPressed: submit, child: Text(confirmLabel))
            ]);
      });
}

Future<void> showCelesteInfoDialog(BuildContext context,
    {required String title, required String text}) {
  final display = text.replaceAll('ECHO', '原生音频');
  return showDialog<void>(
      context: context,
      builder: (c) => CelesteDialog(
              title: title,
              icon: Icons.info_outline_rounded,
              content: SelectableText(display),
              actions: [
                TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: display));
                      if (context.mounted)
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(content: Text('已复制')));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('复制')),
                FilledButton(
                    onPressed: () => Navigator.pop(c), child: const Text('关闭'))
              ]));
}
