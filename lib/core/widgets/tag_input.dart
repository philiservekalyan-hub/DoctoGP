
import 'package:flutter/material.dart';

class TagInput extends StatefulWidget {
  final List<String> tags;
  final ValueChanged<List<String>> onChanged;
  final String hint;
  final Color? accent;

  const TagInput({
    super.key,
    required this.tags,
    required this.onChanged,
    this.hint = 'Type and press Enter',
    this.accent,
  });

  @override
  State<TagInput> createState() => _TagInputState();
}

class _TagInputState extends State<TagInput> {
  final TextEditingController _controller = TextEditingController();

  void _add(String value) {
    final tag = value.trim();

    if (tag.isEmpty) return;

    final alreadyExists = widget.tags.any(
      (existing) => existing.toLowerCase() == tag.toLowerCase(),
    );

    if (alreadyExists) {
      _controller.clear();
      return;
    }

    widget.onChanged([
      ...widget.tags,
      tag,
    ]);

    _controller.clear();
  }

  void _remove(String tag) {
    widget.onChanged(
      widget.tags.where((existing) => existing != tag).toList(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final effectiveAccent = widget.accent ?? colors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withOpacity(0.45),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colors.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                  cursorColor: colors.primary,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _add,
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant.withOpacity(0.7),
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Add tag',
                onPressed: () => _add(_controller.text),
                icon: Icon(
                  Icons.add_circle_rounded,
                  color: effectiveAccent,
                ),
              ),
            ],
          ),
        ),
        if (widget.tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.tags.map((tag) {
              return Chip(
                label: Text(
                  tag,
                  style: textTheme.labelMedium?.copyWith(
                    color: effectiveAccent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                backgroundColor: effectiveAccent.withOpacity(0.12),
                side: BorderSide(
                  color: effectiveAccent.withOpacity(0.35),
                ),
                deleteIcon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: effectiveAccent,
                ),
                onDeleted: () => _remove(tag),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
