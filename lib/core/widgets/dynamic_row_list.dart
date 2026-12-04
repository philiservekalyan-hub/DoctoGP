
import 'package:flutter/material.dart';

class FieldSpec {
  final String key;
  final String label;
  final String hint;
  final bool required;

  const FieldSpec({
    required this.key,
    required this.label,
    required this.hint,
    this.required = false,
  });
}

class DynamicRowList extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  final List<FieldSpec> fields;
  final String addLabel;
  final Color? accent;

  const DynamicRowList({
    super.key,
    required this.items,
    required this.onChanged,
    required this.fields,
    this.addLabel = 'Add Row',
    this.accent,
  });

  @override
  State<DynamicRowList> createState() => _DynamicRowListState();
}

class _DynamicRowListState extends State<DynamicRowList> {
  final Map<int, Map<String, TextEditingController>> _controllers = {};

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant DynamicRowList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final validIndexes = List.generate(widget.items.length, (i) => i).toSet();
    final validFields = widget.fields.map((field) => field.key).toSet();

    // Remove controllers belonging to deleted rows.
    final removedRows = _controllers.keys
        .where((index) => !validIndexes.contains(index))
        .toList();

    for (final index in removedRows) {
      _disposeRowControllers(index);
    }

    // Create missing controllers and synchronize field definitions.
    for (var i = 0; i < widget.items.length; i++) {
      final row = widget.items[i];

      final rowControllers = _controllers.putIfAbsent(i, () => {});

      final removedFields = rowControllers.keys
          .where((key) => !validFields.contains(key))
          .toList();

      for (final key in removedFields) {
        rowControllers.remove(key)?.dispose();
      }

      for (final field in widget.fields) {
        rowControllers.putIfAbsent(
          field.key,
          () => TextEditingController(
            text: (row[field.key] ?? '').toString(),
          ),
        );
      }
    }
  }

  void _disposeRowControllers(int index) {
    final controllers = _controllers.remove(index);

    if (controllers != null) {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  @override
  void dispose() {
    for (final index in _controllers.keys.toList()) {
      _disposeRowControllers(index);
    }
    super.dispose();
  }

  void _addRow() {
    widget.onChanged([
      ...widget.items,
      {},
    ]);
  }

  void _removeRow(int index) {
    final updated = [...widget.items]..removeAt(index);

    // Rebuild controllers because indexes after the removed row shift.
    for (final rowIndex in _controllers.keys.toList()) {
      _disposeRowControllers(rowIndex);
    }

    widget.onChanged(updated);
  }

  void _updateRow(int index, String key, String value) {
    final updated = [...widget.items];

    while (updated.length <= index) {
      updated.add({});
    }

    updated[index] = {
      ...updated[index],
      key: value,
    };

    widget.onChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final accent = widget.accent ?? colors.primary;

    OutlineInputBorder inputBorder(Color color, {double width = 1}) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: color,
          width: width,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...List.generate(widget.items.length, (i) {
          final controllers = _controllers[i] ?? {};

          return Container(
            key: ValueKey('dynamic_row_$i'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withOpacity(0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Entry ${i + 1}',
                        style: textTheme.labelLarge?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove entry',
                      onPressed: () => _removeRow(i),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.error,
                        size: 20,
                      ),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...widget.fields.map((field) {
                  final controller = controllers[field.key];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: controller,
                      onChanged: (value) {
                        _updateRow(i, field.key, value);
                      },
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                      cursorColor: colors.primary,
                      decoration: InputDecoration(
                        hintText: field.hint,
                        labelText: field.required
                            ? '${field.label} *'
                            : field.label,
                        labelStyle: textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        hintStyle: textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant.withOpacity(0.65),
                        ),
                        filled: true,
                        fillColor: colors.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        border: inputBorder(colors.outlineVariant),
                        enabledBorder: inputBorder(colors.outlineVariant),
                        focusedBorder: inputBorder(
                          colors.primary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        }),
        TextButton.icon(
          onPressed: _addRow,
          style: TextButton.styleFrom(
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(
            Icons.add_rounded,
            size: 18,
          ),
          label: Text(
            widget.addLabel,
            style: textTheme.labelLarge?.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
