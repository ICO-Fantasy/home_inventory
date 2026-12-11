import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../catalog/domain/catalog_models.dart';
import '../../catalog/presentation/tag_palette.dart';

class TagColorsDialog extends StatefulWidget {
  const TagColorsDialog({
    super.key,
    required this.attribute,
    required this.colorIndex,
  });
  final CatalogAttribute attribute;
  final int colorIndex;

  @override
  State<TagColorsDialog> createState() => _TagColorsDialogState();
}

class _TagColorsDialogState extends State<TagColorsDialog> {
  final _form = GlobalKey<FormState>();
  bool _editingBackground = false;
  late final _defaults = TagPalette.at(widget.colorIndex);
  late final _text = TextEditingController(
    text: _hex(widget.attribute.textColor ?? _defaults.$2.toARGB32()),
  );
  late final _background = TextEditingController(
    text: _hex(widget.attribute.backgroundColor ?? _defaults.$1.toARGB32()),
  );
  // Keep HSV drafts so black/white colors retain hue during continuous adjustment.
  late HSVColor _textHsv = HSVColor.fromColor(Color(_parse(_text.text)!));
  late HSVColor _backgroundHsv = HSVColor.fromColor(
    Color(_parse(_background.text)!),
  );

  String _hex(int value) =>
      (value & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();
  int? _parse(String value) {
    final hex = value.trim().replaceFirst(RegExp(r'^#'), '');
    return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
        ? 0xff000000 | int.parse(hex, radix: 16)
        : null;
  }

  @override
  void dispose() {
    _text.dispose();
    _background.dispose();
    super.dispose();
  }

  Widget _colorField(String label, TextEditingController controller) =>
      TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          helperText: '六位十六进制色值，例如 #336699',
        ),
        onTap: () =>
            setState(() => _editingBackground = controller == _background),
        onChanged: (_) => setState(() {
          _editingBackground = controller == _background;
          final color = _parse(controller.text);
          if (color != null) {
            if (_editingBackground) {
              _backgroundHsv = HSVColor.fromColor(Color(color));
            } else {
              _textHsv = HSVColor.fromColor(Color(color));
            }
          }
        }),
        validator: (value) =>
            _parse(value ?? '') == null ? '请输入有效的六位颜色值' : null,
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.attribute.name}：标签颜色'),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('此父标签下的所有子标签共用这组颜色。'),
              const SizedBox(height: 12),
              Chip(
                label: Text(
                  widget.attribute.options.firstOrNull?.name ?? '子标签预览',
                ),
                labelStyle: TextStyle(
                  color: Color(_parse(_text.text) ?? _defaults.$2.toARGB32()),
                ),
                backgroundColor: Color(
                  _parse(_background.text) ?? _defaults.$1.toARGB32(),
                ),
                side: BorderSide.none,
              ),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('字体'),
                    selected: !_editingBackground,
                    onSelected: (_) {
                      FocusScope.of(context).unfocus();
                      setState(() => _editingBackground = false);
                    },
                  ),
                  ChoiceChip(
                    label: const Text('背景'),
                    selected: _editingBackground,
                    onSelected: (_) {
                      FocusScope.of(context).unfocus();
                      setState(() => _editingBackground = true);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('拖动色板调整饱和度和明暗，拖动色条调整色相。'),
              LayoutBuilder(
                builder: (context, constraints) {
                  final controller = _editingBackground ? _background : _text;
                  final hsv = _editingBackground ? _backgroundHsv : _textHsv;
                  return ColorPicker(
                    key: ValueKey(_editingBackground),
                    pickerColor: hsv.toColor(),
                    pickerHsvColor: hsv,
                    onColorChanged: (_) {},
                    onHsvColorChanged: (color) => setState(() {
                      if (_editingBackground) {
                        _backgroundHsv = color;
                      } else {
                        _textHsv = color;
                      }
                      controller.text = _hex(color.toColor().toARGB32());
                    }),
                    enableAlpha: false,
                    portraitOnly: true,
                    labelTypes: const [],
                    displayThumbColor: true,
                    colorPickerWidth: constraints.maxWidth,
                    pickerAreaHeightPercent: .7,
                  );
                },
              ),
              _colorField('字体颜色', _text),
              const SizedBox(height: 16),
              _colorField('背景颜色', _background),
              TextButton(
                onPressed: () => setState(() {
                  _text.text = _hex(_defaults.$2.toARGB32());
                  _background.text = _hex(_defaults.$1.toARGB32());
                  _textHsv = HSVColor.fromColor(_defaults.$2);
                  _backgroundHsv = HSVColor.fromColor(_defaults.$1);
                }),
                child: const Text('使用默认配色'),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, (
              textColor: _parse(_text.text)!,
              backgroundColor: _parse(_background.text)!,
            ));
          }
        },
        child: const Text('保存'),
      ),
    ],
  );
}
