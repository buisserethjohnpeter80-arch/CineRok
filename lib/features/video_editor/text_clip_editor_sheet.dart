import 'package:flutter/material.dart';

import '../../models/text_clip_style.dart';
import '../../theme/app_theme.dart';

class TextClipDraft {
  const TextClipDraft({required this.text, required this.style});

  final String text;
  final TextClipStyle style;
}

class TextClipEditorSheet extends StatefulWidget {
  const TextClipEditorSheet({
    this.initialText = '',
    this.initialStyle = const TextClipStyle(),
    this.isEditing = false,
    super.key,
  });

  final String initialText;
  final TextClipStyle initialStyle;
  final bool isEditing;

  @override
  State<TextClipEditorSheet> createState() => _TextClipEditorSheetState();
}

class _TextClipEditorSheetState extends State<TextClipEditorSheet> {
  static const _colors = <int>[
    0xFFFFFFFF,
    0xFFFF8A24,
    0xFFFFD54F,
    0xFFFF5252,
    0xFF69F0AE,
    0xFF40C4FF,
    0xFFB388FF,
    0xFF111318,
  ];

  late final TextEditingController _controller;
  late TextClipStyle _style;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _style = widget.initialStyle;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.isEditing ? 'Edit text' : 'Add text',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: !widget.isEditing,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Type your text',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text('Font size', style: TextStyle(fontSize: 13)),
                  ),
                  Text(
                    '${_style.fontSize.round()} px',
                    style: const TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _style.fontSize,
                min: 12,
                max: 72,
                divisions: 60,
                onChanged: (value) =>
                    setState(() => _style = _style.copyWith(fontSize: value)),
              ),
              const SizedBox(height: 4),
              const Text('Font', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final font in TextFontFamily.values)
                    ChoiceChip(
                      label: Text(switch (font) {
                        TextFontFamily.sansSerif => 'Sans',
                        TextFontFamily.serif => 'Serif',
                        TextFontFamily.monospace => 'Mono',
                      }),
                      selected: _style.fontFamily == font,
                      onSelected: (_) => setState(
                        () => _style = _style.copyWith(fontFamily: font),
                      ),
                    ),
                ],
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text('Text style', style: TextStyle(fontSize: 13)),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Bold',
                    isSelected: _style.isBold,
                    onPressed: () => setState(
                      () => _style = _style.copyWith(isBold: !_style.isBold),
                    ),
                    icon: const Icon(Icons.format_bold),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Italic',
                    isSelected: _style.isItalic,
                    onPressed: () => setState(
                      () =>
                          _style = _style.copyWith(isItalic: !_style.isItalic),
                    ),
                    icon: const Icon(Icons.format_italic),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text('Text color', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final color in _colors)
                    Semantics(
                      button: true,
                      label: 'Text color ${color.toRadixString(16)}',
                      selected: _style.colorValue == color,
                      child: GestureDetector(
                        onTap: () => setState(
                          () => _style = _style.copyWith(colorValue: color),
                        ),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Color(color),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _style.colorValue == color
                                  ? AppColors.primary
                                  : AppColors.divider,
                              width: _style.colorValue == color ? 3 : 1,
                            ),
                          ),
                          child: color == 0xFF111318
                              ? const Icon(
                                  Icons.circle,
                                  color: Colors.white,
                                  size: 12,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Text background'),
                value: _style.backgroundColorValue != 0,
                onChanged: (enabled) => setState(
                  () => _style = _style.copyWith(
                    backgroundColorValue: enabled ? 0xB0000000 : 0,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Text('Position', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final position in TextVerticalPosition.values)
                    ChoiceChip(
                      label: Text(switch (position) {
                        TextVerticalPosition.top => 'Top',
                        TextVerticalPosition.center => 'Center',
                        TextVerticalPosition.bottom => 'Bottom',
                      }),
                      selected: _style.verticalPosition == position,
                      onSelected: (_) => setState(
                        () => _style = _style.copyWith(
                          verticalPosition: position,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Alignment', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              SegmentedButton<TextAlignment>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: TextAlignment.left,
                    icon: Icon(Icons.format_align_left),
                    label: Text('Left'),
                  ),
                  ButtonSegment(
                    value: TextAlignment.center,
                    icon: Icon(Icons.format_align_center),
                    label: Text('Center'),
                  ),
                  ButtonSegment(
                    value: TextAlignment.right,
                    icon: Icon(Icons.format_align_right),
                    label: Text('Right'),
                  ),
                ],
                selected: {_style.alignment},
                onSelectionChanged: (values) => setState(
                  () => _style = _style.copyWith(alignment: values.first),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _controller.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          TextClipDraft(
                            text: _controller.text.trim(),
                            style: _style,
                          ),
                        ),
                  child: Text(widget.isEditing ? 'Save changes' : 'Add text'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
