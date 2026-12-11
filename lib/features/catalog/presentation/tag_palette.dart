import 'package:flutter/material.dart';

/// Shared fallback palette for card tags and the parent tag color editor.
class TagPalette {
  static const colors = <(Color, Color)>[
    (Color(0xFFE3F2FD), Color(0xFF0D47A1)),
    (Color(0xFFE8F5E9), Color(0xFF1B5E20)),
    (Color(0xFFFFF3E0), Color(0xFF8A3C00)),
    (Color(0xFFF3E5F5), Color(0xFF6A1B9A)),
    (Color(0xFFE0F2F1), Color(0xFF004D40)),
    (Color(0xFFFCE4EC), Color(0xFF880E4F)),
  ];

  static (Color, Color) at(int index) => colors[index % colors.length];
}
