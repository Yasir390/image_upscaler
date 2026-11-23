import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Downloads the AI models once (when the user taps Download) and keeps them in
/// app storage. Each phone downloads only the variant it needs (fp16 or fp32).
class ModelManager extends ChangeNotifier {
  ModelManager._();
  static final ModelManager instance = ModelManager._();

  late Directory _dir;
  final Map<ModelId, double> _progress = {};
  final Set<ModelId> _installed = {};
  http.Client? _client;
  bool _cancelRequested = false;

  Future<void> init() async {
    final base = await getApplicationSupportDirectory();
    _dir = Directory('${base.path}/models');
    await _dir.create(recursive: true);
    for (final spec in kModels.values) {
      final f = File(_pathOf(spec));
      // A file of the wrong size is a broken download: remove it so it is fetched again.
      if (await f.exists()) {
        if (await f.length() == spec.sizeBytes) {
          _installed.add(spec.id);
        } else {
          await f.delete();
        }
      }
    }
  }

  String _pathOf(ModelSpec spec) => '${_dir.path}/${spec.fileName}';

  /// File path the native engine loads.
  String path(ModelId id) => _pathOf(kModels[id]!);
  bool isInstalled(ModelId id) => _installed.contains(id);
  bool get isDownloading => _progress.isNotEmpty;
  double? progress(ModelId id) => _progress[id];

  List<ModelId> missing(Iterable<ModelId> ids) =>
      ids.toSet().where((id) => !isInstalled(id)).toList();

  int bytesOf(Iterable<ModelId> ids) =>
      ids.toSet().fold(0, (sum, id) => sum + kModels[id]!.sizeBytes);

  int get installedBytes => bytesOf(_installed);

  /// Downloads [ids] one after another. Throws [ModelUnavailable], [DownloadCancelled]
  /// or a network error.
  Future<void> download(List<ModelId> ids) async {
    _cancelRequested = false;
    for (final id in ids) {
      if (isInstalled(id)) continue;
      await _downloadOne(kModels[id]!);
    }
  }

  void cancelDownloads() {
    _cancelRequested = true;
    _client?.close();
  }

  Future<void> _downloadOne(ModelSpec spec) async {
    final target = File(_pathOf(spec));
    final part = File('${target.path}.part');
    _progress[spec.id] = 0;
    notifyListeners();
    final client = http.Client();
    _client = client;
    IOSink? sink;
    try {
      // Resume a partial download when possible.
      var existing = await part.exists() ? await part.length() : 0;
      if (existing >= spec.sizeBytes) {
        await part.delete();
        existing = 0;
      }
      final req = http.Request('GET', Uri.parse(spec.url));
      if (existing > 0) req.headers['Range'] = 'bytes=$existing-';
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        existing = 0; // server ignored the range: start over
      } else if (res.statusCode != 206) {
        throw ModelUnavailable(spec.name, res.statusCode);
      }
      final total = spec.sizeBytes;
      sink = part.openWrite(mode: existing > 0 ? FileMode.append : FileMode.write);
      var received = existing;
      var lastNotify = DateTime.now();
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        if (_cancelRequested) throw const DownloadCancelled();
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds > 150) {
          lastNotify = now;
          _progress[spec.id] = (received / total).clamp(0.0, 1.0);
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received != spec.sizeBytes) {
        await part.delete();
        throw HttpException(
            '${spec.name}: downloaded ${formatBytes(received)}, expected ${spec.sizeLabel}. Please try again.');
      }
      await part.rename(target.path);
      _installed.add(spec.id);
    } catch (e) {
      if (_cancelRequested) throw const DownloadCancelled();
      rethrow;
    } finally {
      await sink?.close();
      client.close();
      _client = null;
      _progress.remove(spec.id);
      notifyListeners();
    }
  }

  Future<void> delete(ModelId id) async {
    for (final p in [path(id), '${path(id)}.part']) {
      final f = File(p);
      if (await f.exists()) await f.delete();
    }
    _installed.remove(id);
    notifyListeners();
  }

  /// Called when the engine could not load a model file (e.g. corrupted): forget it so
  /// the next attempt downloads a fresh copy.
  Future<void> invalidate(ModelId id) => delete(id);
}

/// The server answered but does not serve the model (wrong URL, not uploaded, private repo).
class ModelUnavailable implements Exception {
  const ModelUnavailable(this.model, this.statusCode);
  final String model;
  final int statusCode;
  @override
  String toString() => statusCode == 401 || statusCode == 403 || statusCode == 404
      ? '$model is not available on the download server (HTTP $statusCode). Please try again later.'
      : 'Server error while downloading $model (HTTP $statusCode). Please try again later.';
}

class DownloadCancelled implements Exception {
  const DownloadCancelled();
  @override
  String toString() => 'Download cancelled';
}
