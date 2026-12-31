import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/catalog.dart';
import 'catalog_rows.dart' show formatRateValue;

/// Result of [CatalogAliasDialog]: the (possibly renamed) alias key plus its
/// canonical model and family.
typedef AliasDialogResult = ({String key, NormalizationAlias alias});

/// Result of [CatalogRatesDialog]. [name] is only set when the dialog asked
/// for a canonical_model or provider_vendor name.
typedef RatesDialogResult = ({String? name, ModelRates rates});
class CatalogAliasDialog extends StatefulWidget {
  const CatalogAliasDialog({super.key, this.initialKey, this.initial});

  final String? initialKey;
  final NormalizationAlias? initial;

  @override
  State<CatalogAliasDialog> createState() => _CatalogAliasDialogState();
}

class _CatalogAliasDialogState extends State<CatalogAliasDialog> {
  final TextEditingController _aliasKey = TextEditingController();
  final TextEditingController _canonical = TextEditingController();
  final TextEditingController _family = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _aliasKey.text = widget.initialKey ?? '';
    _canonical.text = widget.initial?.canonicalModel ?? '';
    _family.text = widget.initial?.modelFamily ?? '';
  }

  @override
  void dispose() {
    _aliasKey.dispose();
    _canonical.dispose();
    _family.dispose();
    super.dispose();
  }

  void _submit() {
    final key = _aliasKey.text.trim();
    final canonical = _canonical.text.trim();
    final family = _family.text.trim();
    if (key.isEmpty) {
      setState(() => _error = '请输入别名（原始模型名）');
      return;
    }
    if (canonical.isEmpty) {
      setState(() => _error = '请输入 canonical_model');
      return;
    }
    Navigator.of(context).pop<AliasDialogResult>((key: key, alias: NormalizationAlias(canonicalModel: canonical, modelFamily: family)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      title: Text(widget.initialKey == null ? '新增 exact 别名' : '编辑 exact 别名'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('alias-input-key'),
              controller: _aliasKey,
              autofocus: widget.initialKey == null,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '别名（原始模型名）', hintText: 'e.g. claude-sonnet-4-5-20250929'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('alias-input-canonical'),
              controller: _canonical,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'canonical_model', hintText: 'e.g. claude-sonnet-4.5'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('alias-input-family'),
              controller: _family,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'model_family（可选）', hintText: 'e.g. claude'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: context.texts.labelSmall?.copyWith(color: palette.danger, fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

class CatalogRatesDialog extends StatefulWidget {
  const CatalogRatesDialog({
    super.key,
    required this.title,
    this.initialRates,
    this.withName = false,
    this.nameLabel,
    this.nameHint,
    this.nameKey,
  });

  final String title;
  final ModelRates? initialRates;
  final bool withName;
  final String? nameLabel;
  final String? nameHint;
  final String? nameKey;

  @override
  State<CatalogRatesDialog> createState() => _CatalogRatesDialogState();
}

class _CatalogRatesDialogState extends State<CatalogRatesDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _input = TextEditingController();
  final TextEditingController _output = TextEditingController();
  final TextEditingController _cacheRead = TextEditingController();
  final TextEditingController _cacheWrite = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    final rates = widget.initialRates;
    _input.text = formatRateValue(rates?.inputPerMtok ?? 0);
    _output.text = formatRateValue(rates?.outputPerMtok ?? 0);
    _cacheRead.text = formatRateValue(rates?.cacheReadPerMtok ?? 0);
    _cacheWrite.text = formatRateValue(rates?.cacheWritePerMtok ?? 0);
  }

  @override
  void dispose() {
    _name.dispose();
    _input.dispose();
    _output.dispose();
    _cacheRead.dispose();
    _cacheWrite.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController controller) {
    final value = double.tryParse(controller.text.trim());
    if (value == null || value.isNaN || value.isInfinite || value < 0) return null;
    return value;
  }

  void _submit() {
    final name = _name.text.trim();
    if (widget.withName && name.isEmpty) {
      setState(() => _error = '请输入名称');
      return;
    }
    final input = _parse(_input);
    final output = _parse(_output);
    final cacheRead = _parse(_cacheRead);
    final cacheWrite = _parse(_cacheWrite);
    if (input == null || output == null || cacheRead == null || cacheWrite == null) {
      setState(() => _error = '费率必须为 ≥ 0 的数字（USD / 1M tokens）');
      return;
    }
    Navigator.of(context).pop<RatesDialogResult>(
      (
        name: widget.withName ? name : null,
        rates: ModelRates(inputPerMtok: input, outputPerMtok: output, cacheReadPerMtok: cacheRead, cacheWritePerMtok: cacheWrite),
      ),
    );
  }

  Widget _rateField({required Key key, required TextEditingController controller, required String label, required Color color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: key,
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          prefixIcon: Padding(padding: const EdgeInsets.only(left: 12, right: 6), child: Container(width: 6, height: 6, margin: const EdgeInsets.symmetric(vertical: 15), decoration: BoxDecoration(color: color, shape: BoxShape.circle))),
          prefixIconConstraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          suffixText: 'USD / 1M',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      title: Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.withName) ...<Widget>[
              TextField(
                key: ValueKey<String>(widget.nameKey ?? 'name-input'),
                controller: _name,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: widget.nameLabel ?? '名称', hintText: widget.nameHint),
              ),
              const SizedBox(height: 10),
            ],
            _rateField(key: const ValueKey<String>('rate-input-0'), controller: _input, label: '输入 input_per_mtok', color: palette.chartSeries[0]),
            _rateField(key: const ValueKey<String>('rate-input-1'), controller: _output, label: '输出 output_per_mtok', color: palette.chartSeries[1]),
            _rateField(key: const ValueKey<String>('rate-input-2'), controller: _cacheRead, label: 'Cache 读 cache_read_per_mtok', color: palette.chartSeries[2]),
            _rateField(key: const ValueKey<String>('rate-input-3'), controller: _cacheWrite, label: 'Cache 写 cache_write_per_mtok', color: palette.chartSeries[3]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(_error!, style: context.texts.labelSmall?.copyWith(color: palette.danger, fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}
