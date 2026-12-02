import 'package:flutter/material.dart';

import '../../models/timeline_effect.dart';
import '../../theme/app_theme.dart';

class EffectStackEditorSheet extends StatefulWidget {
  const EffectStackEditorSheet({required this.initialEffects, super.key});

  final List<CineRokEffectInstance> initialEffects;

  @override
  State<EffectStackEditorSheet> createState() => _EffectStackEditorSheetState();
}

class _EffectStackEditorSheetState extends State<EffectStackEditorSheet> {
  late List<CineRokEffectInstance> _effects;
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _effects = [...widget.initialEffects];
    if (_effects.isNotEmpty) _selectedIndex = 0;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedIndex != null && _selectedIndex! < _effects.length
        ? _effects[_selectedIndex!]
        : null;
    final definition = selected?.definition;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: 8,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 9),
                  const Expanded(
                    child: Text(
                      'Effects',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 54,
                child: _effects.isEmpty
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'No effects added',
                          style: TextStyle(color: AppColors.secondaryText),
                        ),
                      )
                    : ReorderableListView(
                        scrollDirection: Axis.horizontal,
                        buildDefaultDragHandles: false,
                        onReorderItem: (oldIndex, newIndex) {
                          setState(() {
                            final item = _effects.removeAt(oldIndex);
                            _effects.insert(newIndex, item);
                            _effects = [
                              for (var i = 0; i < _effects.length; i++)
                                _effects[i].copyWith(position: i),
                            ];
                            if (_selectedIndex == oldIndex) {
                              _selectedIndex = newIndex;
                            } else if (_selectedIndex != null &&
                                oldIndex < _selectedIndex! &&
                                newIndex >= _selectedIndex!) {
                              _selectedIndex = _selectedIndex! - 1;
                            } else if (_selectedIndex != null &&
                                oldIndex > _selectedIndex! &&
                                newIndex <= _selectedIndex!) {
                              _selectedIndex = _selectedIndex! + 1;
                            }
                          });
                        },
                        children: [
                          for (var i = 0; i < _effects.length; i++)
                            ReorderableDragStartListener(
                              key: ValueKey(_effects[i].instanceId),
                              index: i,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(
                                    _effects[i].definition?.name ?? 'Effect',
                                  ),
                                  selected: _selectedIndex == i,
                                  onSelected: (_) =>
                                      setState(() => _selectedIndex = i),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final effect in CineRokEffectRegistry.all)
                    OutlinedButton.icon(
                      onPressed: () => _addEffect(effect),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text('${effect.id} ${effect.name}'),
                    ),
                ],
              ),
              const Divider(height: 24),
              if (selected != null && definition != null)
                Expanded(child: _settings(selected, definition))
              else
                const Expanded(
                  child: Center(
                    child: Text(
                      'Add an effect to configure its parameters.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.secondaryText),
                    ),
                  ),
                ),
              Row(
                children: [
                  TextButton(
                    onPressed: _selectedIndex == null ? null : _removeSelected,
                    child: const Text('Remove effect'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _effects),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings(CineRokEffectInstance effect, EffectDefinition definition) {
    final rgbMode = effect.effectId == 'FX001'
        ? RGBModePreset.fromIndex(effect.parameters['mode'])
        : null;
    return ListView(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enabled'),
          value: effect.enabled,
          onChanged: (value) => _update(effect.copyWith(enabled: value)),
        ),
        for (final parameter in definition.parameters)
          if (!(parameter.key == 'speed' &&
                  rgbMode?.motionClass == EffectMotionClass.staticEffect) &&
              !(parameter.key == 'seed' && rgbMode?.name != 'Glitch') &&
              !(parameter.key == 'direction' &&
                  const {
                    'Radial',
                    'Vertical',
                    'Shake',
                    'Cinema',
                  }.contains(rgbMode?.name)))
            _parameterControl(effect, parameter),
        _slider(
          title: effect.effectId == 'FX002' ? 'Strength' : 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        Text(
          'Algorithm v${effect.algorithmVersion}',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 11),
        ),
      ],
    );
  }

  Widget _parameterControl(
    CineRokEffectInstance effect,
    EffectParameterDefinition parameter,
  ) {
    final value = effect.parameters[parameter.key] ?? parameter.defaultValue;
    if (parameter.kind == EffectParameterKind.choice) {
      final index = value.round().clamp(0, parameter.choices.length - 1);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(parameter.label),
        subtitle: parameter.key == 'mode' && effect.effectId == 'FX001'
            ? Text(
                RGBModePreset.fromIndex(value).motionClass ==
                        EffectMotionClass.dynamicEffect
                    ? (RGBModePreset.fromIndex(value).name == 'Glitch'
                          ? 'Dynamic · deterministic from clip time and seed'
                          : 'Dynamic · follows clip time')
                    : 'Static preset',
              )
            : null,
        trailing: DropdownButton<double>(
          value: index.toDouble(),
          items: [
            for (var i = 0; i < parameter.choices.length; i++)
              DropdownMenuItem(
                value: i.toDouble(),
                child: Text(parameter.choices[i]),
              ),
          ],
          onChanged: (next) {
            if (next == null) return;
            _update(
              effect.copyWith(
                parameters: {...effect.parameters, parameter.key: next},
              ),
            );
          },
        ),
      );
    }
    return _slider(
      title: parameter.label,
      value: value,
      minimum: parameter.minimum,
      maximum: parameter.maximum,
      suffix: parameter.unit,
      divisions: parameter.kind == EffectParameterKind.integer
          ? (parameter.maximum - parameter.minimum).round()
          : 100,
      onChanged: (next) => _update(
        effect.copyWith(
          parameters: {
            ...effect.parameters,
            parameter.key: parameter.kind == EffectParameterKind.integer
                ? next.roundToDouble()
                : next,
          },
        ),
      ),
    );
  }

  Widget _slider({
    required String title,
    required double value,
    required double minimum,
    required double maximum,
    required int divisions,
    required ValueChanged<double> onChanged,
    String suffix = '',
    String? displayValue,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(title)),
          Text(
            displayValue ??
                '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}$suffix',
            style: const TextStyle(color: AppColors.secondaryText),
          ),
        ],
      ),
      Slider(
        value: value.clamp(minimum, maximum),
        min: minimum,
        max: maximum,
        divisions: divisions > 0 ? divisions : null,
        onChanged: onChanged,
      ),
    ],
  );

  void _addEffect(EffectDefinition definition) {
    setState(() {
      _effects.add(CineRokEffectInstance.create(definition, _effects.length));
      _selectedIndex = _effects.length - 1;
    });
  }

  void _update(CineRokEffectInstance updated) {
    final index = _selectedIndex;
    if (index == null) return;
    setState(() => _effects[index] = updated);
  }

  void _removeSelected() {
    final index = _selectedIndex;
    if (index == null) return;
    setState(() {
      _effects.removeAt(index);
      _effects = [
        for (var i = 0; i < _effects.length; i++)
          _effects[i].copyWith(position: i),
      ];
      _selectedIndex = _effects.isEmpty
          ? null
          : index.clamp(0, _effects.length - 1);
    });
  }
}
