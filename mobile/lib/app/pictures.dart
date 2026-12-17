import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../features/ordering/application/session.dart';
import '../data/archive.dart';

class Pictures extends InheritedWidget {
  const Pictures({super.key, required this.archive, required super.child});
  final Archive? archive;
  @override
  bool updateShouldNotify(Pictures oldWidget) => oldWidget.archive != archive;
  static Widget show(
    BuildContext context,
    String? key,
    Widget fallback, {
    double size = 160,
  }) {
    final archive = context
        .dependOnInheritedWidgetOfExactType<Pictures>()
        ?.archive;
    if (key == null || archive == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.file(
        archive.image(key),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

Future<Uint8List?> pickPicture(BuildContext context, PreviewSession s) async {
  if (!s.canSave) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('图片仅支持可保存的本地预览，不上传到联调服务。')));
    return null;
  }
  final method = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('仅保存在本机'), subtitle: Text('图片不会发送到模拟服务。')),
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: const Text('拍照'),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_outlined),
            title: const Text('从相册选择'),
            onTap: () => Navigator.pop(ctx, 'gallery'),
          ),
        ],
      ),
    ),
  );
  if (method == null || !context.mounted) return null;
  try {
    final bytes = await const MethodChannel('hejiali/local')
        .invokeMethod<Uint8List>(method);
    return bytes;
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法读取图片，请检查相机或相册权限')));
    }
    return null;
  }
}
