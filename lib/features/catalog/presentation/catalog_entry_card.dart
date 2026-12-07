import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/catalog_models.dart';

class CatalogCardTag {
  const CatalogCardTag(this.label, {required this.colorIndex});
  final String label;
  final int colorIndex;
}

class CatalogEntryCard extends StatelessWidget {
  const CatalogEntryCard({
    super.key,
    required this.entry,
    required this.subtitle,
    required this.tags,
    required this.icon,
    required this.label,
    required this.onEdit,
    required this.onDelete,
    this.onPreview,
    this.onBind,
  });
  final CatalogEntry entry;
  final String subtitle;
  final List<CatalogCardTag> tags;
  final IconData icon;
  final String label;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onPreview;
  final VoidCallback? onBind;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final preview = entry.preview;
            return Row(
              children: [
                Semantics(
                  label: '$label预览图',
                  button: onPreview != null,
                  child: InkWell(
                    onTap: onPreview,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 56,
                        height: 64,
                        child: preview == null
                            ? ColoredBox(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                                child: Icon(icon),
                              )
                            : Image.memory(
                                preview.bytes,
                                fit: BoxFit.cover,
                                cacheWidth: 192,
                                errorBuilder: (context, error, stack) =>
                                    const Icon(Icons.broken_image_outlined),
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: math.min(144, constraints.maxWidth * .32),
                    height: 64,
                    child: CatalogCardTags(tags: tags),
                  ),
                ],
                SizedBox(
                  width: 32,
                  child: PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    tooltip: '$label操作',
                    onSelected: (value) {
                      switch (value) {
                        case 'edit':
                          onEdit();
                        case 'bind':
                          onBind?.call();
                        case 'delete':
                          onDelete();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'edit', child: Text('编辑')),
                      if (onBind != null)
                        const PopupMenuItem(
                          value: 'bind',
                          child: Text('绑定 NFC'),
                        ),
                      const PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Packs only whole tags at a readable size; no scaling or partial clipping.
class CatalogCardTags extends StatelessWidget {
  const CatalogCardTags({super.key, required this.tags});
  final List<CatalogCardTag> tags;
  static const minFontSize = 12.0;
  static const _gap = 4.0;
  static const _padding = EdgeInsets.symmetric(horizontal: 6, vertical: 3);
  static const _colors = <(Color, Color)>[
    (Color(0xFFE3F2FD), Color(0xFF0D47A1)),
    (Color(0xFFE8F5E9), Color(0xFF1B5E20)),
    (Color(0xFFFFF3E0), Color(0xFF8A3C00)),
    (Color(0xFFF3E5F5), Color(0xFF6A1B9A)),
    (Color(0xFFE0F2F1), Color(0xFF004D40)),
    (Color(0xFFFCE4EC), Color(0xFF880E4F)),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style.copyWith(
        fontSize: minFontSize,
        height: 1.2,
        fontWeight: FontWeight.w500,
      );
      final scaler = MediaQuery.textScalerOf(context);
      final visible = <Widget>[];
      double x = 0, y = 0, rowHeight = 0;
      for (final tag in tags) {
        final painter = TextPainter(
          text: TextSpan(text: tag.label, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout();
        final width = painter.width.ceilToDouble() + _padding.horizontal;
        final height = painter.height.ceilToDouble() + _padding.vertical;
        painter.dispose();
        if (width > constraints.maxWidth || height > constraints.maxHeight) {
          continue;
        }
        if (x > 0 && x + width > constraints.maxWidth) {
          x = 0;
          y += rowHeight + _gap;
          rowHeight = 0;
        }
        if (y + height > constraints.maxHeight) break;
        final colors = _colors[tag.colorIndex % _colors.length];
        visible.add(
          Positioned(
            left: x,
            top: y,
            width: width,
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.$1,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Padding(
                padding: _padding,
                child: Text(
                  tag.label,
                  maxLines: 1,
                  softWrap: false,
                  style: style.copyWith(color: colors.$2),
                ),
              ),
            ),
          ),
        );
        x += width + _gap;
        rowHeight = math.max(rowHeight, height);
      }
      return Stack(clipBehavior: Clip.hardEdge, children: visible);
    },
  );
}
