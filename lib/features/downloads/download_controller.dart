import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/utils/url_utils.dart';

class DownloadController extends StateNotifier<List<DownloadItem>> {
  DownloadController(this._db) : super(const []);

  final MarvDatabase _db;
  final Dio _dio = Dio();
  final Map<String, CancelToken> _cancelTokens = {};
  static const _uuid = Uuid();

  Future<void> load() async {
    final items = await _db.getDownloads();
    if (!mounted) return;
    state = items;
  }

  bool get hasActiveDownloads =>
      state.any((d) => d.status == DownloadStatus.downloading);

  Future<DownloadItem> startDownload({
    required String url,
    String? suggestedFileName,
    String? mimeType,
    bool isPrivate = false,
  }) async {
    final uri = Uri.tryParse(url);
    final fallbackName = (uri != null && uri.pathSegments.isNotEmpty)
        ? uri.pathSegments.last
        : 'download_${DateTime.now().millisecondsSinceEpoch}';
    final fileName = UrlUtils.sanitizeFileName(
      (suggestedFileName != null && suggestedFileName.trim().isNotEmpty)
          ? suggestedFileName
          : fallbackName,
    );

    final baseDir = await getApplicationDocumentsDirectory();
    final downloadsDir = Directory(p.join(baseDir.path, 'Downloads'));
    if (!await downloadsDir.exists()) {
      await downloadsDir.create(recursive: true);
    }

    var targetPath = p.join(downloadsDir.path, fileName);
    var suffix = 1;
    while (await File(targetPath).exists()) {
      final ext = p.extension(fileName);
      final stem = p.basenameWithoutExtension(fileName);
      targetPath = p.join(downloadsDir.path, '$stem ($suffix)$ext');
      suffix++;
    }

    final id = _uuid.v4();
    final item = DownloadItem(
      id: id,
      url: url,
      fileName: p.basename(targetPath),
      filePath: targetPath,
      mimeType: mimeType ?? 'application/octet-stream',
      status: DownloadStatus.downloading,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    state = [item, ...state];
    if (!isPrivate) {
      await _db.upsertDownload(item);
    }

    final cancelToken = CancelToken();
    _cancelTokens[id] = cancelToken;

    // Inherit session cookies for authenticated downloads on non-private tabs
    String? cookieHeader;
    if (!isPrivate && uri != null) {
      try {
        final cookies = await CookieManager.instance().getCookies(
          url: WebUri(url),
        );
        if (cookies.isNotEmpty) {
          cookieHeader =
              cookies.map((c) => '${c.name}=${c.value}').join('; ');
        }
      } catch (_) {}
    }

    _runDownload(
      item: item,
      cancelToken: cancelToken,
      cookieHeader: cookieHeader,
      isPrivate: isPrivate,
    );

    return item;
  }

  Future<void> _runDownload({
    required DownloadItem item,
    required CancelToken cancelToken,
    String? cookieHeader,
    required bool isPrivate,
  }) async {
    var lastPersistMs = 0;
    try {
      await _dio.download(
        item.url,
        item.filePath,
        cancelToken: cancelToken,
        options: Options(
          headers: cookieHeader != null ? {'Cookie': cookieHeader} : null,
          followRedirects: true,
        ),
        onReceiveProgress: (received, total) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastPersistMs < 180 && received != total) return;
          lastPersistMs = now;
          _updateItem(
            item.id,
            (cur) => cur.copyWith(
              receivedBytes: received,
              totalBytes: total,
              status: DownloadStatus.downloading,
            ),
          );
        },
      );

      final fileSize = await File(item.filePath).length();
      final done = _updateItem(
        item.id,
        (cur) => cur.copyWith(
          receivedBytes: fileSize,
          totalBytes: cur.totalBytes > 0 ? cur.totalBytes : fileSize,
          status: DownloadStatus.completed,
        ),
      );
      if (done != null && !isPrivate) {
        await _db.upsertDownload(done);
      }
    } on DioException catch (e) {
      final canceled = CancelToken.isCancel(e);
      final updated = _updateItem(
        item.id,
        (cur) => cur.copyWith(
          status: canceled ? DownloadStatus.canceled : DownloadStatus.failed,
          errorMessage: canceled ? null : (e.message ?? 'Download failed'),
        ),
      );
      if (updated != null && !isPrivate) {
        await _db.upsertDownload(updated);
      }
    } catch (e) {
      final updated = _updateItem(
        item.id,
        (cur) => cur.copyWith(
          status: DownloadStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      if (updated != null && !isPrivate) {
        await _db.upsertDownload(updated);
      }
    } finally {
      _cancelTokens.remove(item.id);
    }
  }

  void cancelDownload(String id) {
    _cancelTokens[id]?.cancel('Canceled by user');
  }

  Future<void> shareDownloadedFile(DownloadItem item) async {
    final file = File(item.filePath);
    if (!await file.exists()) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(item.filePath, mimeType: item.mimeType)],
        subject: item.fileName,
      ),
    );
  }

  Future<void> deleteDownload(DownloadItem item) async {
    _cancelTokens[item.id]?.cancel();
    state = state.where((d) => d.id != item.id).toList();
    await _db.deleteDownload(item.id);
    try {
      final file = File(item.filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  DownloadItem? _updateItem(
    String id,
    DownloadItem Function(DownloadItem) transform,
  ) {
    if (!mounted) return null;
    DownloadItem? updated;
    state = [
      for (final d in state)
        if (d.id == id) (updated = transform(d)) else d,
    ];
    return updated;
  }
}
