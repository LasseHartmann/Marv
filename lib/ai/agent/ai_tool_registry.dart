import 'dart:io';
import 'dart:typed_data';

import '../../core/utils/url_utils.dart';
import '../../engine/native_input_channel.dart';
import '../../engine/viewport_metrics.dart';
import '../../features/tabs/browser_controller.dart';
import '../context/tab_content_cache.dart';
import '../models/ai_models.dart';
import 'som_annotator.dart';

class ToolExecutionOutput {
  const ToolExecutionOutput({
    required this.result,
    required this.stepSummary,
    this.citations = const [],
    this.observedElements,
    this.guardStatus,
  });

  final AiToolResult result;
  final String stepSummary;
  final List<AiCitation> citations;
  final List<InteractiveElementNode>? observedElements;
  final PageGuardStatus? guardStatus;
}

/// Complete Dia-class tool registry giving Marv real page vision,
/// human-like DOM + native touch interaction, multi-tab Quick-Read,
/// tab/split-view orchestration, and library search.
class AiToolRegistry {
  AiToolRegistry({
    required this.browserController,
    required this.tabCache,
    required this.nativeInput,
  });

  final BrowserController browserController;
  final TabContentCache tabCache;
  final NativeInputChannel nativeInput;

  static const List<AiToolDeclaration> declarations = [
    AiToolDeclaration(
      name: 'observe_page',
      description:
          'Look at the currently active website like a human user. Captures a numbered Set-of-Mark screenshot plus a list of visible interactive elements (buttons, links, inputs, selects) with IDs, scroll position, and visible text. Call this before clicking or typing on a website.',
      parameters: {
        'type': 'object',
        'properties': {
          'includeScreenshot': {
            'type': 'boolean',
            'description': 'Include the annotated visual viewport screenshot (default true).',
          },
        },
      },
    ),
    AiToolDeclaration(
      name: 'read_page_text',
      description:
          'Extract the full clean readable text of the active website (fast, no screenshot). Ideal for summarizing articles, docs, or long pages.',
      parameters: {
        'type': 'object',
        'properties': {
          'maxChars': {
            'type': 'integer',
            'description': 'Maximum characters to extract (default 14000).',
          },
        },
      },
    ),
    AiToolDeclaration(
      name: 'quickread_all_tabs',
      description:
          'Quick-read ALL open tabs in the active Space in parallel and return their titles, URLs, tab IDs, and readable page excerpts. Use this for comparing tabs, Space Briefs, or finding which tab has specific info.',
      parameters: {
        'type': 'object',
        'properties': {
          'maxCharsPerTab': {
            'type': 'integer',
            'description': 'Character budget per tab (default 3000).',
          },
        },
      },
    ),
    AiToolDeclaration(
      name: 'read_tab',
      description: 'Read clean text content from a specific open tab by its tabId.',
      parameters: {
        'type': 'object',
        'properties': {
          'tabId': {'type': 'string', 'description': 'The tabId from list_tabs.'},
          'maxChars': {'type': 'integer', 'description': 'Maximum characters (default 8000).'},
        },
        'required': ['tabId'],
      },
    ),
    AiToolDeclaration(
      name: 'list_tabs',
      description:
          'List all open tabs in the current Space with their tabId, index, title, URL, and active/split state.',
      parameters: {'type': 'object', 'properties': {}},
    ),
    AiToolDeclaration(
      name: 'switch_tab',
      description: 'Switch the active browser viewport to another open tab by tabId.',
      parameters: {
        'type': 'object',
        'properties': {
          'tabId': {'type': 'string', 'description': 'Target tabId.'},
        },
        'required': ['tabId'],
      },
    ),
    AiToolDeclaration(
      name: 'open_tab',
      description: 'Open a new browser tab at a given URL or search query.',
      parameters: {
        'type': 'object',
        'properties': {
          'urlOrQuery': {
            'type': 'string',
            'description': 'Full URL (https://...) or search query.',
          },
          'switchTo': {
            'type': 'boolean',
            'description': 'Whether to focus the new tab immediately (default true).',
          },
        },
        'required': ['urlOrQuery'],
      },
    ),
    AiToolDeclaration(
      name: 'navigate',
      description: 'Navigate the currently active tab to a URL or search query.',
      parameters: {
        'type': 'object',
        'properties': {
          'urlOrQuery': {
            'type': 'string',
            'description': 'Destination URL or search query.',
          },
        },
        'required': ['urlOrQuery'],
      },
    ),
    AiToolDeclaration(
      name: 'close_tab',
      description: 'Close a specific tab by tabId (requires user confirmation).',
      parameters: {
        'type': 'object',
        'properties': {
          'tabId': {'type': 'string', 'description': 'Tab ID to close.'},
        },
        'required': ['tabId'],
      },
    ),
    AiToolDeclaration(
      name: 'open_in_split_view',
      description: 'Open a second tab side-by-side in Split View (iPad/tablet).',
      parameters: {
        'type': 'object',
        'properties': {
          'tabId': {'type': 'string', 'description': 'Secondary tab ID.'},
        },
        'required': ['tabId'],
      },
    ),
    AiToolDeclaration(
      name: 'go_back',
      description: 'Navigate back in the active tab history.',
      parameters: {'type': 'object', 'properties': {}},
    ),
    AiToolDeclaration(
      name: 'go_forward',
      description: 'Navigate forward in the active tab history.',
      parameters: {'type': 'object', 'properties': {}},
    ),
    AiToolDeclaration(
      name: 'click_element',
      description:
          'Click or tap an interactive element by its numbered elementId from the latest observe_page call.',
      parameters: {
        'type': 'object',
        'properties': {
          'elementId': {
            'type': 'integer',
            'description': 'Numbered badge ID from observe_page.',
          },
        },
        'required': ['elementId'],
      },
    ),
    AiToolDeclaration(
      name: 'click_at',
      description:
          'Click or tap at specific CSS viewport coordinates (x, y) — useful for canvas apps, maps, or elements without an elementId.',
      parameters: {
        'type': 'object',
        'properties': {
          'x': {'type': 'number', 'description': 'CSS X coordinate in viewport.'},
          'y': {'type': 'number', 'description': 'CSS Y coordinate in viewport.'},
          'useNativeTouch': {
            'type': 'boolean',
            'description': 'Fallback to OS-level touch tap if DOM click does not respond.',
          },
        },
        'required': ['x', 'y'],
      },
    ),
    AiToolDeclaration(
      name: 'type_text',
      description:
          'Type text into an input, search box, or textarea identified by elementId (framework-safe for React/Vue/Next.js).',
      parameters: {
        'type': 'object',
        'properties': {
          'elementId': {
            'type': 'integer',
            'description': 'Numbered badge ID of the input element.',
          },
          'text': {'type': 'string', 'description': 'Text to type.'},
          'clearFirst': {
            'type': 'boolean',
            'description': 'Replace existing value before typing (default true).',
          },
          'submit': {
            'type': 'boolean',
            'description': 'Press Enter / submit form after typing (default false).',
          },
        },
        'required': ['elementId', 'text'],
      },
    ),
    AiToolDeclaration(
      name: 'select_option',
      description: 'Select an option in a <select> dropdown by value or visible label.',
      parameters: {
        'type': 'object',
        'properties': {
          'elementId': {'type': 'integer'},
          'valueOrLabel': {'type': 'string'},
        },
        'required': ['elementId', 'valueOrLabel'],
      },
    ),
    AiToolDeclaration(
      name: 'press_key',
      description: 'Press a keyboard key on the focused element (Enter, Escape, Tab, Backspace, ArrowDown, ArrowUp).',
      parameters: {
        'type': 'object',
        'properties': {
          'key': {'type': 'string'},
        },
        'required': ['key'],
      },
    ),
    AiToolDeclaration(
      name: 'scroll_page',
      description: 'Scroll the active webpage up, down, to top, to bottom, or bring an elementId into view.',
      parameters: {
        'type': 'object',
        'properties': {
          'direction': {
            'type': 'string',
            'enum': ['down', 'up', 'top', 'bottom'],
          },
          'amount': {
            'type': 'integer',
            'description': 'Optional CSS pixels to scroll.',
          },
          'elementId': {
            'type': 'integer',
            'description': 'Optional elementId to scroll into center view.',
          },
        },
        'required': ['direction'],
      },
    ),
    AiToolDeclaration(
      name: 'search_library',
      description: 'Search the user’s bookmarks, Reading List, and browsing history.',
      parameters: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
        },
        'required': ['query'],
      },
    ),
    AiToolDeclaration(
      name: 'save_to_reading_list',
      description: 'Save the currently focused webpage to the user’s Reading List.',
      parameters: {'type': 'object', 'properties': {}},
    ),
  ];

  Future<ToolExecutionOutput> execute(AiToolCall call) async {
    final state = browserController.currentState;
    final focusedTab = state.focusedTab;
    final session = browserController.focusedSession;

    switch (call.name) {
      case 'observe_page':
        if (focusedTab == null || focusedTab.isBlank || session == null) {
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText:
                  'Active tab is a blank Start Page. Use navigate, open_tab, or switch_tab first.',
            ),
            stepSummary: 'Checked Start Page',
          );
        }
        final includeShot = call.arguments['includeScreenshot'] != false;
        final elements = await session.getInteractiveElements(maxElements: 75);
        final metrics = await session.getViewportMetrics();
        final guards = await session.detectPageGuards();
        final pageCtx = await session.getPageContext(maxChars: 3500);

        Uint8List? imgBytes;
        String mimeType = 'image/jpeg';
        if (includeShot) {
          final capture = await session.captureViewport(quality: 75);
          if (capture != null) {
            final annotated = await SetOfMarkAnnotator.annotate(
              rawScreenshot: capture.bytes,
              elements: elements,
              metrics: capture.metrics ?? metrics,
            );
            imgBytes = annotated.bytes;
            mimeType = annotated.mimeType;
          }
        }

        final buf = StringBuffer()
          ..writeln('Active Tab: "${focusedTab.title}" (${focusedTab.url})')
          ..writeln(
            'Viewport: ${metrics?.cssWidth.round() ?? 0}x${metrics?.cssHeight.round() ?? 0}px · Scroll: ${metrics?.scrollPercent.round() ?? 0}%',
          );
        if (guards.hasCaptcha) {
          buf.writeln('WARNING: CAPTCHA / anti-bot check detected on screen. Do NOT attempt to solve or click it; ask the user to complete it.');
        }
        buf.writeln('\nInteractive Elements (${elements.length}):');
        for (final el in elements) {
          final extra = [
            if (el.value.isNotEmpty) 'val="${el.value}"',
            if (el.isSensitive) 'SENSITIVE',
            if (el.options.isNotEmpty) 'options=${el.options.take(6).join("|")}',
          ].join(', ');
          buf.writeln(
            '[#${el.id}] <${el.tag} role="${el.role}"> "${el.label}"${extra.isNotEmpty ? ' ($extra)' : ''}',
          );
        }
        if (pageCtx != null && pageCtx.textExcerpt.isNotEmpty) {
          buf.writeln('\nVisible Page Text Excerpt:\n${pageCtx.textExcerpt}');
        }

        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: buf.toString(),
            imageBytes: imgBytes,
            imageMimeType: mimeType,
          ),
          stepSummary: 'Looked at ${UrlUtils.displayDomain(focusedTab.url)} (${elements.length} elements)',
          citations: [
            AiCitation(
              label: focusedTab.title,
              url: focusedTab.url,
              tabId: focusedTab.id,
            ),
          ],
          observedElements: elements,
          guardStatus: guards,
        );

      case 'read_page_text':
        if (focusedTab == null || focusedTab.isBlank) {
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText: 'No active web page open.',
            ),
            stepSummary: 'No open webpage to read',
          );
        }
        final maxChars = (call.arguments['maxChars'] as num?)?.toInt() ?? 14000;
        final entry = await tabCache.readTab(
          tab: focusedTab,
          liveSession: session,
          maxChars: maxChars,
        );
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText:
                'Title: ${entry.title}\nURL: ${entry.url}\n\n${entry.text}',
          ),
          stepSummary: 'Read ${UrlUtils.displayDomain(focusedTab.url)}',
          citations: [
            AiCitation(
              label: entry.title,
              url: entry.url,
              tabId: focusedTab.id,
            ),
          ],
        );

      case 'quickread_all_tabs':
        final maxPer =
            (call.arguments['maxCharsPerTab'] as num?)?.toInt() ?? 3000;
        final tabs = state.activeSpaceTabs;
        final entries = await tabCache.quickReadAllTabs(
          tabs: tabs,
          liveSessions: browserController.liveSessions,
          maxCharsPerTab: maxPer,
        );
        if (entries.isEmpty) {
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText: 'No web pages are open in the current Space.',
            ),
            stepSummary: 'No web tabs open to quick-read',
          );
        }
        final buf = StringBuffer()
          ..writeln(
            'Quick-read ${entries.length} tabs in Space "${state.activeSpace.name}":\n',
          );
        final citations = <AiCitation>[];
        for (var i = 0; i < entries.length; i++) {
          final e = entries[i];
          final activeMark = e.tabId == focusedTab?.id ? ' [ACTIVE]' : '';
          buf
            ..writeln('=== Tab ${i + 1}$activeMark ===')
            ..writeln('tabId: ${e.tabId}')
            ..writeln('Title: ${e.title}')
            ..writeln('URL: ${e.url} (source: ${e.source})')
            ..writeln(e.text)
            ..writeln();
          citations.add(AiCitation(label: e.title, url: e.url, tabId: e.tabId));
        }
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: buf.toString(),
          ),
          stepSummary: 'Quick-read ${entries.length} open tabs',
          citations: citations,
        );

      case 'read_tab':
        final tabId = call.arguments['tabId']?.toString() ?? '';
        final target = state.tabById(tabId);
        if (target == null) {
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText: 'Tab "$tabId" not found.',
              isError: true,
            ),
            stepSummary: 'Tab not found',
          );
        }
        final maxChars = (call.arguments['maxChars'] as num?)?.toInt() ?? 8000;
        final entry = await tabCache.readTab(
          tab: target,
          liveSession: browserController.sessionFor(tabId),
          maxChars: maxChars,
        );
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText:
                'Title: ${entry.title}\nURL: ${entry.url}\n\n${entry.text}',
          ),
          stepSummary: 'Read tab "${target.title}"',
          citations: [
            AiCitation(label: entry.title, url: entry.url, tabId: target.id),
          ],
        );

      case 'list_tabs':
        final tabs = state.activeSpaceTabs;
        final buf = StringBuffer()
          ..writeln('Space "${state.activeSpace.name}" (${tabs.length} tabs):');
        for (var i = 0; i < tabs.length; i++) {
          final t = tabs[i];
          final flags = [
            if (t.id == state.activeTabId) 'ACTIVE',
            if (state.isSplitViewActive && t.id == state.splitSecondaryTabId)
              'SPLIT',
            if (t.isPinned) 'PINNED',
          ].join(',');
          buf.writeln(
            '${i + 1}. tabId="${t.id}" | "${t.title}" | ${t.isBlank ? "(New Tab)" : t.url}${flags.isNotEmpty ? " [$flags]" : ""}',
          );
        }
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: buf.toString(),
          ),
          stepSummary: 'Listed ${tabs.length} open tabs',
        );

      case 'switch_tab':
        final tabId = call.arguments['tabId']?.toString() ?? '';
        final target = state.tabById(tabId);
        if (target == null) {
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText: 'Tab "$tabId" not found.',
              isError: true,
            ),
            stepSummary: 'Tab not found',
          );
        }
        await browserController.selectTab(tabId);
        await Future<void>.delayed(const Duration(milliseconds: 350));
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Switched to tab "${target.title}" (${target.url}).',
          ),
          stepSummary: 'Switched to "${target.title}"',
        );

      case 'open_tab':
        final raw = call.arguments['urlOrQuery']?.toString() ?? '';
        final switchTo = call.arguments['switchTo'] != false;
        final tab = await browserController.openNewTab(switchToTab: switchTo);
        await browserController.navigateInput(raw, targetTabId: tab.id);
        if (switchTo) {
          await Future<void>.delayed(const Duration(milliseconds: 1400));
        }
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Opened new tab (tabId="${tab.id}") navigating to "$raw".',
          ),
          stepSummary: 'Opened tab for $raw',
        );

      case 'navigate':
        final raw = call.arguments['urlOrQuery']?.toString() ?? '';
        await browserController.navigateInput(raw);
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        await browserController.focusedSession?.waitForSettle();
        final nextUrl = browserController.currentState.focusedTab?.url ?? raw;
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Navigated to $nextUrl.',
          ),
          stepSummary: 'Navigated to ${UrlUtils.displayDomain(nextUrl)}',
        );

      case 'close_tab':
        final tabId = call.arguments['tabId']?.toString() ?? '';
        final closed = await browserController.closeTab(tabId);
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: closed != null
                ? 'Closed tab "${closed.title}".'
                : 'Tab "$tabId" not found.',
            isError: closed == null,
          ),
          stepSummary: closed != null ? 'Closed "${closed.title}"' : 'Tab not found',
        );

      case 'open_in_split_view':
        final tabId = call.arguments['tabId']?.toString() ?? '';
        await browserController.toggleSplitView(secondaryTabId: tabId);
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Opened tab "$tabId" in Split View.',
          ),
          stepSummary: 'Opened Split View',
        );

      case 'go_back':
        await browserController.goBack();
        await session?.waitForSettle();
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Navigated back.',
          ),
          stepSummary: 'Went back',
        );

      case 'go_forward':
        await browserController.goForward();
        await session?.waitForSettle();
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Navigated forward.',
          ),
          stepSummary: 'Went forward',
        );

      case 'click_element':
        if (session == null) {
          return _noSessionError(call);
        }
        final elId = (call.arguments['elementId'] as num?)?.toInt() ?? 0;
        final res = await session.performAction(ClickElementAction(elId));
        await session.waitForSettle();
        final ok = res['ok'] == true;
        final clickedText = res['text']?.toString() ?? '#$elId';
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: ok
                ? 'Clicked element #$elId ("$clickedText"). Current URL: ${browserController.currentState.focusedTab?.url ?? ''}'
                : 'Click failed: ${res['error']}',
            isError: !ok,
          ),
          stepSummary: ok ? 'Clicked "$clickedText"' : 'Click #$elId failed',
        );

      case 'click_at':
        if (session == null) return _noSessionError(call);
        final x = (call.arguments['x'] as num?)?.toDouble() ?? 0;
        final y = (call.arguments['y'] as num?)?.toDouble() ?? 0;
        final useNative = call.arguments['useNativeTouch'] == true;
        if (useNative && Platform.isAndroid) {
          final metrics = await session.getViewportMetrics();
          final dpr = metrics?.devicePixelRatio ?? 1.0;
          await nativeInput.dispatchTap(x * dpr, y * dpr);
          await session.waitForSettle();
          return ToolExecutionOutput(
            result: AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText: 'Dispatched native touch tap at ($x, $y).',
            ),
            stepSummary: 'Tapped (${x.round()}, ${y.round()})',
          );
        }
        final res = await session.performAction(ClickAtAction(x, y));
        await session.waitForSettle();
        final ok = res['ok'] == true;
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: ok ? 'Clicked at ($x, $y).' : 'Click failed: ${res['error']}',
            isError: !ok,
          ),
          stepSummary: 'Clicked (${x.round()}, ${y.round()})',
        );

      case 'type_text':
        if (session == null) return _noSessionError(call);
        final elId = (call.arguments['elementId'] as num?)?.toInt();
        final text = call.arguments['text']?.toString() ?? '';
        final clearFirst = call.arguments['clearFirst'] != false;
        final submit = call.arguments['submit'] == true;
        final res = await session.performAction(
          TypeTextAction(
            elementId: elId,
            text: text,
            clearFirst: clearFirst,
            submit: submit,
          ),
        );
        if (submit) await session.waitForSettle();
        final ok = res['ok'] == true;
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: ok
                ? 'Typed "$text" into #${elId ?? 'active'}${submit ? ' and submitted' : ''}.'
                : 'Type failed: ${res['error']}',
            isError: !ok,
          ),
          stepSummary: 'Typed "${text.length > 26 ? '${text.substring(0, 26)}…' : text}"',
        );

      case 'select_option':
        if (session == null) return _noSessionError(call);
        final elId = (call.arguments['elementId'] as num?)?.toInt() ?? 0;
        final val = call.arguments['valueOrLabel']?.toString() ?? '';
        final res = await session.performAction(
          SelectOptionAction(elementId: elId, valueOrLabel: val),
        );
        final ok = res['ok'] == true;
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: ok
                ? 'Selected "${res['selected'] ?? val}" in #$elId.'
                : 'Select failed: ${res['error']}',
            isError: !ok,
          ),
          stepSummary: 'Selected "$val"',
        );

      case 'press_key':
        if (session == null) return _noSessionError(call);
        final key = call.arguments['key']?.toString() ?? 'Enter';
        await session.performAction(PressKeyAction(key));
        await session.waitForSettle(timeoutMs: 900);
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Pressed $key.',
          ),
          stepSummary: 'Pressed $key',
        );

      case 'scroll_page':
        if (session == null) return _noSessionError(call);
        final dir = call.arguments['direction']?.toString() ?? 'down';
        final amount = (call.arguments['amount'] as num?)?.toInt();
        final elId = (call.arguments['elementId'] as num?)?.toInt();
        await session.performAction(
          ScrollDirectionAction(direction: dir, amount: amount, elementId: elId),
        );
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final metrics = await session.getViewportMetrics();
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText:
                'Scrolled $dir (now at ${metrics?.scrollPercent.round() ?? 0}% of page).',
          ),
          stepSummary: 'Scrolled $dir (${metrics?.scrollPercent.round() ?? 0}%)',
        );

      case 'search_library':
        final query = call.arguments['query']?.toString().trim() ?? '';
        final lower = query.toLowerCase();
        final bms = state.bookmarks
            .where((b) =>
                !b.isFolder &&
                (b.title.toLowerCase().contains(lower) ||
                    b.url.toLowerCase().contains(lower)))
            .take(8)
            .toList();
        final rl = state.readingList
            .where((r) =>
                r.title.toLowerCase().contains(lower) ||
                r.url.toLowerCase().contains(lower))
            .take(8)
            .toList();
        final hist = await browserController.searchHistory(query);
        final buf = StringBuffer()..writeln('Library matches for "$query":');
        if (bms.isNotEmpty) {
          buf.writeln('\nBookmarks:');
          for (final b in bms) {
            buf.writeln('- ${b.title} (${b.url})');
          }
        }
        if (rl.isNotEmpty) {
          buf.writeln('\nReading List:');
          for (final r in rl) {
            buf.writeln('- ${r.title} (${r.url}) [${r.isRead ? 'read' : 'unread'}]');
          }
        }
        if (hist.isNotEmpty) {
          buf.writeln('\nHistory:');
          for (final h in hist.take(8)) {
            buf.writeln('- ${h.title} (${h.url})');
          }
        }
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: buf.toString(),
          ),
          stepSummary: 'Searched bookmarks, Reading List & history',
        );

      case 'save_to_reading_list':
        final saved = await browserController.saveFocusedTabToReadingList();
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: saved != null
                ? 'Saved "${saved.title}" to Reading List.'
                : 'No active page to save.',
            isError: saved == null,
          ),
          stepSummary: saved != null ? 'Saved to Reading List' : 'Nothing to save',
        );

      default:
        return ToolExecutionOutput(
          result: AiToolResult(
            toolCallId: call.id,
            name: call.name,
            outputText: 'Unknown tool "${call.name}".',
            isError: true,
          ),
          stepSummary: 'Unknown tool ${call.name}',
        );
    }
  }

  ToolExecutionOutput _noSessionError(AiToolCall call) {
    return ToolExecutionOutput(
      result: AiToolResult(
        toolCallId: call.id,
        name: call.name,
        outputText: 'No live webpage is currently open. Navigate to a URL first.',
        isError: true,
      ),
      stepSummary: 'No active webpage',
    );
  }
}
