import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

class Archive {
  Archive(this.root);
  final Directory root;
  File get file => File('${root.path}/family-v1.json');
  Map<String, dynamic>? read() =>
      file.existsSync() ? jsonDecode(file.readAsStringSync()) : null;
  Future<void> _queue = Future.value();
  Future<void> save(Map<String, dynamic> snapshot) {
    final text = jsonEncode(snapshot);
    final pending = _queue.then((_) async {
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(text, flush: true);
      await temp.rename(file.path);
    });
    _queue = pending.catchError((Object _) {});
    return pending;
  }

  File image(String key) {
    if (!RegExp(r'^img-\d+\.jpg$').hasMatch(key)) throw const FormatException();
    return File('${root.path}/$key');
  }

  Future<String> store(Uint8List bytes) async {
    final key = 'img-${DateTime.now().microsecondsSinceEpoch}.jpg';
    await image(key).writeAsBytes(bytes, flush: true);
    return key;
  }

  void clean(Set<String> live) {
    for (final f in root.listSync().whereType<File>()) {
      final key = f.uri.pathSegments.last;
      if (RegExp(r'^img-\d+\.jpg$').hasMatch(key) && !live.contains(key)) {
        f.deleteSync();
      }
    }
  }
}
