import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/catalog_models.dart';

class CatalogImageEditor extends StatelessWidget {
  const CatalogImageEditor({
    super.key,
    required this.images,
    required this.onChanged,
    required this.onAdd,
    this.busy = false,
    this.error,
  });
  final List<CatalogPhoto> images;
  final ValueChanged<List<CatalogPhoto>> onChanged;
  final VoidCallback onAdd;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      const Text('图片（第一张作为预览图）'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var index = 0; index < images.length; index++)
            SizedBox(
              width: 100,
              child: Column(
                children: [
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => CatalogImageViewer(
                        images: images,
                        initialIndex: index,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        images[index].bytes,
                        width: 100,
                        height: 80,
                        fit: BoxFit.cover,
                        cacheWidth: 256,
                        errorBuilder: (context, error, stack) => const SizedBox(
                          width: 100,
                          height: 80,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                  Text(index == 0 ? '预览图' : '第 ${index + 1} 张'),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '设为预览图',
                        icon: const Icon(Icons.first_page),
                        onPressed: busy || index == 0
                            ? null
                            : () {
                                final reordered = [...images];
                                final image = reordered.removeAt(index);
                                reordered.insert(0, image);
                                onChanged(reordered);
                              },
                      ),
                      IconButton(
                        tooltip: '移除图片',
                        icon: const Icon(Icons.close),
                        onPressed: busy
                            ? null
                            : () => onChanged([...images]..removeAt(index)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
      OutlinedButton.icon(
        onPressed: busy ? null : onAdd,
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(busy ? '正在读取图片…' : '添加图片'),
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}

class CatalogImageViewer extends StatefulWidget {
  const CatalogImageViewer({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });
  final List<CatalogPhoto> images;
  final int initialIndex;
  @override
  State<CatalogImageViewer> createState() => _CatalogImageViewerState();
}

class _CatalogImageViewerState extends State<CatalogImageViewer> {
  late final _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('图片 ${_index + 1} / ${widget.images.length}'),
    content: SizedBox(
      width: math.min(800, MediaQuery.sizeOf(context).width * .85),
      height: math.min(600, MediaQuery.sizeOf(context).height * .6),
      child: PageView.builder(
        controller: _controller,
        itemCount: widget.images.length,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) => InteractiveViewer(
          child: Image.memory(
            widget.images[index].bytes,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) =>
                const Icon(Icons.broken_image_outlined),
          ),
        ),
      ),
    ),
    actions: [
      IconButton(
        tooltip: '上一张',
        onPressed: _index == 0
            ? null
            : () => _controller.previousPage(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
              ),
        icon: const Icon(Icons.chevron_left),
      ),
      IconButton(
        tooltip: '下一张',
        onPressed: _index + 1 == widget.images.length
            ? null
            : () => _controller.nextPage(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
              ),
        icon: const Icon(Icons.chevron_right),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}
