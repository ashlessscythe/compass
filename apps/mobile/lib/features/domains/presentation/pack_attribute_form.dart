import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/domains/application/pack_csv_adapter.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Pack-driven attribute editor for domain assets without a catalog provider.
class PackAttributeForm extends ConsumerStatefulWidget {
  const PackAttributeForm({
    required this.asset,
    required this.pack,
    super.key,
  });

  final Asset asset;
  final DomainPack pack;

  @override
  ConsumerState<PackAttributeForm> createState() => _PackAttributeFormState();
}

class _PackAttributeFormState extends ConsumerState<PackAttributeForm> {
  final _formKey = GlobalKey<FormState>();
  late Map<String, TextEditingController> _textControllers;
  late Map<String, String?> _enumValues;
  var _editing = false;
  var _showEmpty = false;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _initFromAsset(widget.asset);
  }

  @override
  void didUpdateWidget(covariant PackAttributeForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing &&
        (oldWidget.asset.updatedAt != widget.asset.updatedAt ||
            oldWidget.asset.assetTypeId != widget.asset.assetTypeId)) {
      _disposeControllers();
      _initFromAsset(widget.asset);
    }
  }

  void _initFromAsset(Asset asset) {
    final adapter = PackCsvAdapter(widget.pack);
    _textControllers = {};
    _enumValues = {};
    for (final def in applicableAttributeDefinitions(
      widget.pack,
      asset.assetTypeId,
    )) {
      final raw = asset.metadata.values[def.key]?.toString();
      if (def.valueType == 'enum') {
        // CSV imports store spreadsheet text ("Excellent", "foil"); map it to
        // the dropdown's canonical key so the field opens on the right option.
        final matched = widget.pack.controlledValueFor(def.vocabularyKey, raw);
        _enumValues[def.key] =
            matched?.canonicalKey ??
            (raw != null && raw.isNotEmpty ? raw : null);
      } else {
        final display = def.valueType == 'enum'
            ? adapter.labelForAttributeValue(def.key, raw) ?? raw
            : raw;
        _textControllers[def.key] = TextEditingController(
          text: display ?? '',
        );
      }
    }
  }

  void _disposeControllers() {
    for (final controller in _textControllers.values) {
      controller.dispose();
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _startEditing() {
    setState(() => _editing = true);
  }

  void _cancelEditing() {
    _disposeControllers();
    _initFromAsset(widget.asset);
    setState(() => _editing = false);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);

    final adapter = PackCsvAdapter(widget.pack);
    final merged = Map<String, dynamic>.from(widget.asset.metadata.values);
    String? newAssetTypeId;

    for (final def in applicableAttributeDefinitions(
      widget.pack,
      widget.asset.assetTypeId,
    )) {
      if (def.valueType == 'enum') {
        final value = _enumValues[def.key];
        if (value == null || value.isEmpty) {
          merged.remove(def.key);
        } else {
          merged[def.key] = value;
          if (def.key == 'category') {
            final resolved = adapter.assetTypeIdForCategoryCanonical(value);
            if (resolved != null) {
              newAssetTypeId = resolved;
            }
          }
        }
      } else {
        final raw = _textControllers[def.key]?.text.trim() ?? '';
        if (raw.isEmpty) {
          merged.remove(def.key);
        } else {
          merged[def.key] = raw;
        }
      }
    }

    final result = await ref
        .read(assetServiceProvider)
        .updatePackAttributes(
          id: widget.asset.id,
          metadata: Metadata(values: merged),
          assetTypeId: newAssetTypeId,
        );

    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      if (result.isSuccess) {
        _editing = false;
      }
    });

    if (result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final adapter = PackCsvAdapter(widget.pack);
    final defs = applicableAttributeDefinitions(
      widget.pack,
      widget.asset.assetTypeId,
    );
    if (defs.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text(
                'DETAILS',
                style: theme.textTheme.labelSmall,
              ),
            ),
            const Spacer(),
            if (!_editing)
              TextButton(
                onPressed: _saving ? null : _startEditing,
                child: const Text('Edit'),
              )
            else ...[
              TextButton(
                onPressed: _saving ? null : _cancelEditing,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: AppSpacing.xs),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(72, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Form(
          key: _formKey,
          child: _editing
              ? Column(
                  children: [
                    for (final def in defs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: _editField(context, def),
                      ),
                  ],
                )
              : _readCard(theme, adapter, defs),
        ),
      ],
    );
  }

  bool _isSet(DomainPackAttributeDefinition def) {
    final raw = widget.asset.metadata.values[def.key]?.toString();
    return raw != null && raw.isNotEmpty;
  }

  /// Filled fields in one grouped card; empty ones fold away behind a toggle
  /// so a sparse record doesn't read as a wall of "Not set".
  Widget _readCard(
    ThemeData theme,
    PackCsvAdapter adapter,
    List<DomainPackAttributeDefinition> defs,
  ) {
    final filled = defs.where(_isSet).toList(growable: false);
    final empty = defs.where((d) => !_isSet(d)).toList(growable: false);
    final visible = [...filled, if (_showEmpty || filled.isEmpty) ...empty];
    final scheme = theme.colorScheme;
    final link = theme.brightness == Brightness.dark
        ? scheme.secondary
        : scheme.primary;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const Divider(indent: AppSpacing.md),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: _readRow(theme, adapter, visible[i]),
            ),
          ],
          if (empty.isNotEmpty && filled.isNotEmpty) ...[
            const Divider(),
            InkWell(
              onTap: () => setState(() => _showEmpty = !_showEmpty),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(AppRadius.lg),
              ),
              child: SizedBox(
                height: 48,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _showEmpty
                          ? 'Hide empty fields'
                          : 'Show ${empty.length} empty '
                                '${empty.length == 1 ? 'field' : 'fields'}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: link,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Icon(
                      _showEmpty ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: link,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _readRow(
    ThemeData theme,
    PackCsvAdapter adapter,
    DomainPackAttributeDefinition def,
  ) {
    final raw = widget.asset.metadata.values[def.key]?.toString();
    final display = raw == null || raw.isEmpty
        ? 'Not set'
        : adapter.labelForAttributeValue(def.key, raw) ?? raw;
    final muted = raw == null || raw.isEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 128,
          child: Text(
            def.displayName ?? def.key,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            display,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: muted
                  ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7)
                  : theme.colorScheme.onSurface,
              fontWeight: muted ? null : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _editField(BuildContext context, DomainPackAttributeDefinition def) {
    final label = def.displayName ?? def.key;
    final unitSuffix = def.unit != null && def.unit!.isNotEmpty
        ? ' (${def.unit})'
        : '';

    switch (def.valueType) {
      case 'enum':
        final options = widget.pack.controlledValues
            .where((v) => v.vocabularyKey == def.vocabularyKey)
            .toList(growable: false);
        // A stored value outside the vocabulary (e.g. an imported "Gold")
        // stays selectable instead of failing the dropdown's value assertion.
        final current = _enumValues[def.key];
        final unmatched =
            current != null &&
                !options.any((option) => option.canonicalKey == current)
            ? current
            : null;
        return DropdownButtonFormField<String?>(
          value: _enumValues[def.key],
          decoration: InputDecoration(
            labelText: label,
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Not set'),
            ),
            if (unmatched != null)
              DropdownMenuItem<String?>(
                value: unmatched,
                child: Text(unmatched),
              ),
            for (final option in options)
              DropdownMenuItem<String?>(
                value: option.canonicalKey,
                child: Text(option.label),
              ),
          ],
          onChanged: (value) {
            setState(() => _enumValues[def.key] = value);
          },
        );
      case 'decimal':
      case 'currency':
        return TextFormField(
          controller: _textControllers[def.key],
          decoration: InputDecoration(
            labelText: '$label$unitSuffix',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
          ],
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return null;
            }
            final normalized = value.trim().replaceAll(',', '');
            if (double.tryParse(normalized) == null) {
              return 'Enter a valid number';
            }
            return null;
          },
        );
      default:
        final suggestions = def.suggestionsKey == null
            ? const <String>[]
            : [
                for (final option in widget.pack.controlledValues)
                  if (option.vocabularyKey == def.suggestionsKey) option.label,
              ];
        if (suggestions.isNotEmpty) {
          return SuggestingTextField(
            controller: _textControllers[def.key]!,
            label: '$label$unitSuffix',
            suggestions: suggestions,
          );
        }
        return TextFormField(
          controller: _textControllers[def.key],
          decoration: InputDecoration(
            labelText: '$label$unitSuffix',
          ),
        );
    }
  }
}

/// A free-text field that offers pack options as you type (brands, sizes):
/// any text is kept, the list only saves typing.
class SuggestingTextField extends StatefulWidget {
  const SuggestingTextField({
    required this.controller,
    required this.label,
    required this.suggestions,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final List<String> suggestions;

  @override
  State<SuggestingTextField> createState() => _SuggestingTextFieldState();
}

class _SuggestingTextFieldState extends State<SuggestingTextField> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  /// Options that start with what was typed first, then ones containing it.
  Iterable<String> _options(TextEditingValue value) {
    final query = value.text.trim().toLowerCase();
    if (query.isEmpty) {
      return const [];
    }
    final starts = <String>[];
    final contains = <String>[];
    for (final option in widget.suggestions) {
      final lower = option.toLowerCase();
      if (lower == query) {
        continue;
      }
      if (lower.startsWith(query)) {
        starts.add(option);
      } else if (lower.contains(query)) {
        contains.add(option);
      }
    }
    return [...starts, ...contains].take(8);
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      optionsBuilder: _options,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: InputDecoration(labelText: widget.label),
          onFieldSubmitted: (_) => onSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        final theme = Theme.of(context);
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 320),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final option in options)
                    ListTile(
                      dense: true,
                      title: Text(option),
                      onTap: () => onSelected(option),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
