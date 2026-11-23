import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HistoryItem {
  HistoryItem({
    required this.id,
    required this.inputPath,
    required this.outputPath,
    required this.label,
    required this.width,
    required this.height,
    required this.inputWidth,
    required this.inputHeight,
    required this.createdAt,
  });

  final String id;
  final String inputPath;
  final String outputPath;
  final String label;
  final int width;
  final int height;
  final int inputWidth;
  final int inputHeight;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'in': inputPath,
        'out': outputPath,
        'label': label,
        'w': width,
        'h': height,
        'iw': inputWidth,
        'ih': inputHeight,
        't': createdAt.millisecondsSinceEpoch,
      };

  static HistoryItem fromJson(Map<String, dynamic> j) => HistoryItem(
        id: j['id'] as String,
        inputPath: j['in'] as String,
        outputPath: j['out'] as String,
        label: j['label'] as String,
        width: j['w'] as int,
        height: j['h'] as int,
        inputWidth: j['iw'] as int,
        inputHeight: j['ih'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
      );
}

/// Local, private history of enhanced photos (stored in app storage only).
class HistoryStore extends ChangeNotifier {
  HistoryStore._();
  static final HistoryStore instance = HistoryStore._();

  static const _key = 'history_v1';
  late SharedPreferences _prefs;
  late Directory workDir;
  final List<HistoryItem> items = [];

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final docs = await getApplicationDocumentsDirectory();
    workDir = Directory('${docs.path}/enhanced');
    await workDir.create(recursive: true);
    final raw = _prefs.getString(_key);
    if (raw != null) {
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      for (final j in list) {
        final item = HistoryItem.fromJson(j);
        if (File(item.outputPath).existsSync()) items.add(item);
      }
    }
  }

  /// Copies the picked photo into app storage (picker cache files can disappear).
  Future<String> importInput(String pickedPath, String id) async {
    final ext = pickedPath.contains('.') ? pickedPath.split('.').last.toLowerCase() : 'jpg';
    final dest = '${workDir.path}/${id}_in.$ext';
    await File(pickedPath).copy(dest);
    return dest;
  }

  String outputPathFor(String id, String ext) => '${workDir.path}/${id}_out.$ext';

  Future<void> add(HistoryItem item) async {
    items.insert(0, item);
    await _save();
  }

  Future<void> remove(HistoryItem item) async {
    items.removeWhere((e) => e.id == item.id);
    for (final p in [item.outputPath, item.inputPath]) {
      final still = items.any((e) => e.inputPath == p || e.outputPath == p);
      final f = File(p);
      if (!still && await f.exists()) await f.delete();
    }
    await _save();
  }

  Future<void> clear() async {
    for (final item in List.of(items)) {
      await remove(item);
    }
  }

  Future<void> _save() async {
    await _prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));
    notifyListeners();
  }
}
