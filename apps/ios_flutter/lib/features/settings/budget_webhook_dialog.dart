import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/budget.dart';
import '../budget/budget_widgets.dart';

/// Editor for one webhook channel (id/name/kind/url/cooldown/telegram chat id
/// and optional signing secret). Validates locally before returning the value.
class BudgetWebhookDialog extends StatefulWidget {
  const BudgetWebhookDialog({super.key, required this.initialId, this.initial});

  final String initialId;
  final BudgetWebhookConfig? initial;

  @override
  State<BudgetWebhookDialog> createState() => _BudgetWebhookDialogState();
}

class _BudgetWebhookDialogState extends State<BudgetWebhookDialog> {
  late final TextEditingController _id;
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _chatId;
  late final TextEditingController _secret;
  late final TextEditingController _cooldown;
  late String _kind;
  late bool _enabled;
  String? _error;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _id = TextEditingController(text: initial?.id ?? widget.initialId);
    _name = TextEditingController(text: initial?.name ?? '');
    _url = TextEditingController(text: initial?.url ?? '');
    _chatId = TextEditingController(text: initial?.chatId ?? '');
    _secret = TextEditingController(text: initial?.secret ?? '');
    _cooldown = TextEditingController(text: '${initial?.cooldownMinutes ?? 60}');
    _kind = initial?.kind ?? 'generic';
    _enabled = initial?.enabled ?? true;
  }

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _url.dispose();
    _chatId.dispose();
    _secret.dispose();
    _cooldown.dispose();
    super.dispose();
  }

  String? _urlHint(String kind) {
    switch (kind) {
      case 'feishu':
        return 'https://open.feishu.cn/open-apis/bot/v2/hook/...';
      case 'dingtalk':
        return 'https://oapi.dingtalk.com/robot/send?access_token=...';
      case 'telegram':
        return 'https://api.telegram.org/bot<token>/sendMessage';
      case 'bark':
        return 'https://api.day.app/<key>';
      default:
        return 'https://example.com/hooks/token-pulse';
    }
  }

  void _submit() {
    final id = _id.text.trim();
    final name = _name.text.trim();
    final url = _url.text.trim();
    final chatId = _chatId.text.trim();
    final secret = _secret.text.trim();
    final cooldownText = _cooldown.text.trim();
    String? error;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
      error = 'ID 需为 1-64 位字母、数字、- 或 _';
    } else if (name.isEmpty || name.length > 80) {
      error = '请输入 1-80 个字符的名称';
    } else if (url.isEmpty || url.length > 2048) {
      error = '请输入 Webhook URL';
    } else {
      final uri = Uri.tryParse(url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
        error = 'URL 需为 http(s) 地址';
      } else if (_kind == 'telegram' && (chatId.isEmpty || chatId.length > 64)) {
        error = 'Telegram 渠道需要填写 chat_id（最多 64 字符）';
      } else if (secret.length > 256) {
        error = '签名密钥最多 256 字符';
      } else {
        final cooldown = int.tryParse(cooldownText);
        if (cooldown == null || cooldown < 1 || cooldown > 1440) {
          error = '冷却时间需为 1-1440 的整数分钟';
        }
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final usesSecret = _kind == 'feishu' || _kind == 'dingtalk';
    Navigator.of(context).pop<BudgetWebhookConfig>(
      BudgetWebhookConfig(
        id: id,
        name: name,
        kind: _kind,
        url: url,
        enabled: _enabled,
        cooldownMinutes: int.parse(cooldownText),
        chatId: _kind == 'telegram' ? chatId : null,
        secret: usesSecret && secret.isNotEmpty ? secret : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final usesChatId = _kind == 'telegram';
    final usesSecret = _kind == 'feishu' || _kind == 'dingtalk';
    return AlertDialog(
      title: Text(_isEdit ? '编辑 Webhook' : '新增 Webhook'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('webhook-input-id'),
              controller: _id,
              enabled: !_isEdit,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'ID（去重标识）', hintText: 'e.g. ops-feishu'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('webhook-input-name'),
              controller: _name,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '名称', hintText: 'e.g. 运维告警群'),
            ),
            const SizedBox(height: 10),
            Text(
              '渠道类型',
              style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final kind in budgetWebhookKinds)
                  ChoiceChip(
                    key: ValueKey<String>('webhook-input-kind-$kind'),
                    label: Text(budgetWebhookKindLabel(kind)),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('webhook-input-url'),
              controller: _url,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: 'Webhook URL', hintText: _urlHint(_kind)),
            ),
            if (usesChatId) ...<Widget>[
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('webhook-input-chat-id'),
                controller: _chatId,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'chat_id（Telegram 必填）', hintText: 'e.g. -1001234567890'),
              ),
            ],
            if (usesSecret) ...<Widget>[
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('webhook-input-secret'),
                controller: _secret,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '签名密钥（可选）', hintText: '飞书/钉钉自定义机器人签名密钥'),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('webhook-input-cooldown'),
              controller: _cooldown,
              keyboardType: TextInputType.number,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '冷却时间（分钟）', hintText: '1-1440，默认 60'),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              key: const ValueKey<String>('webhook-input-enabled'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('启用该渠道'),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  key: const ValueKey<String>('webhook-input-error'),
                  style: context.texts.labelSmall?.copyWith(color: palette.danger, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('dialog-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('dialog-confirm'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
