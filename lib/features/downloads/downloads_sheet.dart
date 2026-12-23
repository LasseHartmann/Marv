import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';

class DownloadsSheet extends ConsumerStatefulWidget {
  const DownloadsSheet({super.key});

  @override
  ConsumerState<DownloadsSheet> createState() => _DownloadsSheetState();
}

class _DownloadsSheetState extends ConsumerState<DownloadsSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();

  @override
  void dispose() {
    _sheetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = ref.watch(downloadControllerProvider);
    final ctrl = ref.read(downloadControllerProvider.notifier);
    final palette = context.marv;

    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      snap: true,
      snapSizes: const [0.5, 0.7, 0.92],
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              MarvSheetDragHandle(
                controller: _sheetCtrl,
                minSize: 0.4,
                maxSize: 0.92,
                snapSizes: const [0.5, 0.7, 0.92],
                onDismiss: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
                  child: Row(
                    children: [
                      Text(
                        'Downloads',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: palette.hairline),
              Expanded(
                child: downloads.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.download_outlined,
                              size: 40,
                              color: palette.inkMuted.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No downloaded files yet.',
                              style: TextStyle(color: palette.inkMuted),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.all(14),
                        itemCount: downloads.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = downloads[idx];
                          return _DownloadTile(
                            item: item,
                            onCancel: () => ctrl.cancelDownload(item.id),
                            onShare: () => ctrl.shareDownloadedFile(item),
                            onDelete: () => ctrl.deleteDownload(item),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({
    required this.item,
    required this.onCancel,
    required this.onShare,
    required this.onDelete,
  });

  final DownloadItem item;
  final VoidCallback onCancel;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  IconData _mimeIcon() {
    final m = item.mimeType.toLowerCase();
    if (m.startsWith('image/')) return Icons.image_outlined;
    if (m.startsWith('video/')) return Icons.movie_outlined;
    if (m.startsWith('audio/')) return Icons.audiotrack_outlined;
    if (m.contains('pdf')) return Icons.picture_as_pdf_outlined;
    if (m.contains('zip') || m.contains('archive')) {
      return Icons.folder_zip_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final isDownloading = item.status == DownloadStatus.downloading;
    final statusLabel = switch (item.status) {
      DownloadStatus.downloading => item.totalBytes > 0
          ? '${UrlUtils.formatBytes(item.receivedBytes)} / ${UrlUtils.formatBytes(item.totalBytes)}'
          : UrlUtils.formatBytes(item.receivedBytes),
      DownloadStatus.completed => UrlUtils.formatBytes(item.receivedBytes),
      DownloadStatus.failed => item.errorMessage ?? 'Failed',
      DownloadStatus.canceled => 'Canceled',
      DownloadStatus.queued => 'Queued',
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.hairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_mimeIcon(), color: palette.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: item.status == DownloadStatus.failed
                            ? palette.dangerRed
                            : palette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (isDownloading)
                IconButton(
                  tooltip: 'Cancel',
                  icon: const Icon(Icons.close_rounded, size: 19),
                  onPressed: onCancel,
                )
              else ...[
                if (item.status == DownloadStatus.completed)
                  IconButton(
                    tooltip: 'Open / Share',
                    icon: const Icon(Icons.ios_share_rounded, size: 19),
                    onPressed: onShare,
                  ),
                IconButton(
                  tooltip: 'Delete',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: palette.inkMuted,
                  ),
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
          if (isDownloading) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: item.progress,
                minHeight: 4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
