import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import 'widgets/wear_curved_chrome.dart';

enum WearLibraryMode { readingList, bookmarks }

/// Crown-scrollable circular Watch Library screen for Bookmarks & Offline Reading List.
class WearLibraryScreen extends ConsumerStatefulWidget {
  const WearLibraryScreen({
    super.key,
    required this.mode,
    required this.onOpenUrl,
    required this.onOpenReadingListItem,
    required this.onBack,
    this.rotaryActive = true,
  });

  final WearLibraryMode mode;
  final void Function(String url) onOpenUrl;
  final void Function(ReadingListItem item) onOpenReadingListItem;
  final VoidCallback onBack;
  final bool rotaryActive;

  @override
  ConsumerState<WearLibraryScreen> createState() => _WearLibraryScreenState();
}

class _WearLibraryScreenState extends ConsumerState<WearLibraryScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(wearBrowserControllerProvider);
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);
    final isReading = widget.mode == WearLibraryMode.readingList;

    final bookmarks =
        state.bookmarks.where((b) => !b.isFolder && b.url.isNotEmpty).toList();
    final readingList = state.readingList;
    final count = isReading ? readingList.length : bookmarks.length;

    return WearSwipeBackWrapper(
      onBack: widget.onBack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (count == 0)
            Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hInset + 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isReading
                          ? Icons.chrome_reader_mode_outlined
                          : Icons.bookmark_outline_rounded,
                      size: 30,
                      color: palette.inkMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isReading ? 'Reading List empty' : 'No bookmarks yet',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isReading
                          ? 'Save pages while reading or sync from Phone Marv.'
                          : 'Sync bookmarks from Phone Marv in Settings.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: palette.inkMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            WearRotaryScrollable(
              controller: _scrollCtrl,
              active: widget.rotaryActive,
              child: ListView.separated(
                controller: _scrollCtrl,
                padding: EdgeInsets.fromLTRB(
                  hInset,
                  WearLayout.topScrollPadding(context),
                  hInset,
                  WearLayout.bottomScrollPadding(context),
                ),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(height: 7),
                itemBuilder: (context, i) {
                  if (isReading) {
                    final item = readingList[i];
                    final isOffline =
                        state.offlineCachedUrls.contains(item.url);
                    return WearMenuPill(
                      icon: isOffline
                          ? Icons.offline_pin_rounded
                          : Icons.article_outlined,
                      iconColor:
                          isOffline ? palette.shieldGreen : palette.accent,
                      title: item.title,
                      subtitle: isOffline
                          ? 'Offline · ${UrlUtils.displayDomain(item.url)}'
                          : UrlUtils.displayDomain(item.url),
                      onTap: () => widget.onOpenReadingListItem(item),
                    );
                  } else {
                    final bm = bookmarks[i];
                    return WearMenuPill(
                      icon: Icons.bookmark_rounded,
                      title: bm.title,
                      subtitle: UrlUtils.displayDomain(bm.url),
                      onTap: () => widget.onOpenUrl(bm.url),
                    );
                  }
                },
              ),
            ),
          WearTopClockHeader(
            subtitle: isReading ? 'Reading List' : 'Bookmarks',
          ),
        ],
      ),
    );
  }
}
