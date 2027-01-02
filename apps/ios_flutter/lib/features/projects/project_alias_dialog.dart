import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/projects.dart';
import '../../providers/project_alias_provider.dart';

/// Opens the local-only alias editor for an anonymized project.
///
/// The alias is written to SharedPreferences only and is never sent to any
/// server; the dialog states this explicitly.
Future<void> showProjectAliasDialog(BuildContext context, {required ProjectUsageItem project}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _ProjectAliasDialog(project: project),
  );
}

class _ProjectAliasDialog extends ConsumerStatefulWidget {
  const _ProjectAliasDialog({required this.project});

  final ProjectUsageItem project;

  @override
  ConsumerState<_ProjectAliasDialog> createState() => _ProjectAliasDialogState();
}

class _ProjectAliasDialogState extends ConsumerState<_ProjectAliasDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(projectAliasesProvider)[widget.project.projectHash] ?? '';
    _controller = TextEditingController(text: existing);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref.read(projectAliasesProvider.notifier).setAlias(widget.project.projectHash, _controller.text);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _clear() async {
    await ref.read(projectAliasesProvider.notifier).removeAlias(widget.project.projectHash);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final alias = ref.watch(projectAliasesProvider)[widget.project.projectHash];
    final hasAlias = alias != null && alias.trim().isNotEmpty;
    return AlertDialog(
      key: const ValueKey<String>('project-alias-dialog'),
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.glassBorder, width: 1),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      title: Text('设置本机备注', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: palette.ink)),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.fingerprint_rounded, size: 14, color: palette.accent),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    widget.project.anonymousLabel,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.ink, height: 1.3),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('project-alias-input'),
              controller: _controller,
              autofocus: true,
              maxLength: 40,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.ink),
              decoration: InputDecoration(
                isDense: true,
                hintText: '例如：个人博客重构',
                hintStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.onMuted),
                filled: true,
                fillColor: palette.insetFill,
                counterStyle: TextStyle(fontSize: 10, color: palette.onMuted),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.hairline, width: 0.8)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.hairline, width: 0.8)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.accent, width: 1)),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: context.isDark ? 0.12 : 0.07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.accent.withValues(alpha: 0.24), width: 0.8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.lock_outline_rounded, size: 13, color: palette.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '仅存本机：备注保存在本机 SharedPreferences，不会随任何请求或缓存上报服务器；清除缓存也不会删除备注。',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        if (hasAlias)
          TextButton(
            key: const ValueKey<String>('project-alias-clear'),
            onPressed: _clear,
            child: Text('清除备注', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.danger)),
          ),
        TextButton(
          key: const ValueKey<String>('project-alias-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.onMuted)),
        ),
        FilledButton(
          key: const ValueKey<String>('project-alias-save'),
          onPressed: _save,
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('保存', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
