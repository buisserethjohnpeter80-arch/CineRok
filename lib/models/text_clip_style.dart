enum TextAlignment { left, center, right }

enum TextVerticalPosition { top, center, bottom }

enum TextFontFamily { sansSerif, serif, monospace }

class TextClipStyle {
  const TextClipStyle({
    this.fontSize = 32,
    this.colorValue = 0xFFFFFFFF,
    this.backgroundColorValue = 0xB0000000,
    this.alignment = TextAlignment.center,
    this.verticalPosition = TextVerticalPosition.bottom,
    this.fontFamily = TextFontFamily.sansSerif,
    this.isBold = true,
    this.isItalic = false,
  });

  final double fontSize;
  final int colorValue;
  final int backgroundColorValue;
  final TextAlignment alignment;
  final TextVerticalPosition verticalPosition;
  final TextFontFamily fontFamily;
  final bool isBold;
  final bool isItalic;

  Map<String, Object?> toMap() => {
    'fontSize': fontSize,
    'colorValue': colorValue,
    'backgroundColorValue': backgroundColorValue,
    'alignment': alignment.name,
    'verticalPosition': verticalPosition.name,
    'fontFamily': fontFamily.name,
    'isBold': isBold,
    'isItalic': isItalic,
  };

  factory TextClipStyle.fromMap(Map<String, Object?> map) => TextClipStyle(
    fontSize:
        (map['fontSize'] as num?)?.toDouble().clamp(12, 88).toDouble() ?? 32,
    colorValue: (map['colorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
    backgroundColorValue:
        (map['backgroundColorValue'] as num?)?.toInt() ?? 0xB0000000,
    alignment: TextAlignment.values.firstWhere(
      (value) => value.name == map['alignment'],
      orElse: () => TextAlignment.center,
    ),
    verticalPosition: TextVerticalPosition.values.firstWhere(
      (value) => value.name == map['verticalPosition'],
      orElse: () => TextVerticalPosition.bottom,
    ),
    fontFamily: TextFontFamily.values.firstWhere(
      (value) => value.name == map['fontFamily'],
      orElse: () => TextFontFamily.sansSerif,
    ),
    isBold: map['isBold'] as bool? ?? true,
    isItalic: map['isItalic'] as bool? ?? false,
  );

  TextClipStyle copyWith({
    double? fontSize,
    int? colorValue,
    int? backgroundColorValue,
    TextAlignment? alignment,
    TextVerticalPosition? verticalPosition,
    TextFontFamily? fontFamily,
    bool? isBold,
    bool? isItalic,
  }) => TextClipStyle(
    fontSize: fontSize ?? this.fontSize,
    colorValue: colorValue ?? this.colorValue,
    backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
    alignment: alignment ?? this.alignment,
    verticalPosition: verticalPosition ?? this.verticalPosition,
    fontFamily: fontFamily ?? this.fontFamily,
    isBold: isBold ?? this.isBold,
    isItalic: isItalic ?? this.isItalic,
  );
}
