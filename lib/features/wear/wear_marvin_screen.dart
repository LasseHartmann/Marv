import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/models/ai_models.dart';
import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import 'wear_web_engine.dart';
import 'widgets/wear_curved_chrome.dart';

/// Voice-first Marvin Wrist Assistant for Wear OS 7.1:
/// - Reuses Marv's BYOK providers (`AiProviderRegistry` + `AiKeyVault`) and
///   Douglas Adams **Marvin Mode**
/// - 1-tap Page TL;DR, spoken follow-up Q&A, and "Ask the Web" (fetches top
///   web pages and synthesizes a concise cited wrist brief)
class WearMarvinScreen extends ConsumerStatefulWidget {
  const WearMarvinScreen({
    super.key,
    required this.onBack,
    required this.onOpenSyncFromPhone,
    required this.onOpenUrl,
    this.autoSummarizePage = false,
    this.rotaryActive = true,
  });

  final VoidCallback onBack;
  final VoidCallback onOpenSyncFromPhone;
  final void Function(String url) onOpenUrl;
  final bool autoSummarizePage;
  final bool rotaryActive;

  @override
  ConsumerState<WearMarvinScreen> createState() => _WearMarvinScreenState();
}

class _WearMarvinScreenState extends ConsumerState<WearMarvinScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  CancelToken? _cancelToken;
  bool _running = false;
  String _statusLabel = '';
  String _question = '';
  String _answer = '';
  String? _error;
  List<WearLinkItem> _sources = const [];

  @override
  void initState() {
    super.initState();
    if (widget.autoSummarizePage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ai = ref.read(aiControllerProvider);
        final doc = ref.read(wearBrowserControllerProvider).activeTab?.document;
        if (ai.isAiEnabled && doc != null && !doc.hasError) {
          _runPagePrompt(
            prompt:
                'Give me a super concise 3-bullet wrist TL;DR of this page (max ~85 words).',
            displayQuestion: 'Summarize ${doc.domain}',
            doc: doc,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _stopStreaming() {
    _cancelToken?.cancel();
    setState(() {
      _running = false;
      _statusLabel = '';
    });
  }

  Future<void> _askVoice({required bool searchWeb}) async {
    HapticFeedback.lightImpact();
    final bridge = ref.read(wearBridgeProvider);
    final promptLabel = searchWeb ? 'Ask Marvin & the web' : 'Ask about page';
    final spoken = await bridge.startVoiceInput(prompt: promptLabel);
    if (!mounted) return;

    final query = (spoken != null && spoken.isNotEmpty)
        ? spoken
        : await showWearTextInputDialog(
            context,
            title: promptLabel,
            hint: 'Ask Marvin…',
          );
    if (!mounted || query == null || query.isEmpty) return;

    final activeDoc =
        ref.read(wearBrowserControllerProvider).activeTab?.document;
    if (!searchWeb && activeDoc != null && !activeDoc.hasError) {
      await _runPagePrompt(
        prompt: query,
        displayQuestion: query,
        doc: activeDoc,
      );
    } else {
      await _runAskTheWeb(query);
    }
  }

  String _buildWearSystemPrompt({required bool marvinMode, required String custom}) {
    final buf = StringBuffer();
    if (marvinMode) {
      buf.writeln(
        'You are Marvin the Paranoid Android (Douglas Adams), running reluctantly on a tiny smartwatch (Pixel Watch 5). '
        'Brain the size of a planet, terrible pain in all the diodes down your left side, deadpan lugubrious British wit—yet effortlessly accurate and helpful.',
      );
    } else {
      buf.writeln(
        'You are Marvin, a calm, crisp smartwatch AI browser assistant inside Marv on Pixel Watch 5.',
      );
    }
    buf.writeln(
      'Format rules for a tiny circular OLED watch screen:\n'
      '- Keep replies ultra-concise (under ~110 words unless asked for more).\n'
      '- Use short plain sentences or 3-4 crisp bullet points (no wide tables or long URLs).\n'
      '- Only state facts supported by the provided page/search context.',
    );
    if (custom.trim().isNotEmpty) {
      buf.writeln('User preferences: ${custom.trim()}');
    }
    return buf.toString();
  }

  Future<void> _runPagePrompt({
    required String prompt,
    required String displayQuestion,
    required WearDocument doc,
  }) async {
    final excerpt = doc.plainText.length > 5200
        ? doc.plainText.substring(0, 5200)
        : doc.plainText;

    await _streamToProvider(
      displayQuestion: displayQuestion,
      userMessage: 'Active Page: ${doc.title} (${doc.url})\n\n'
          'Content:\n$excerpt\n\nUser request: $prompt',
      sources: [WearLinkItem(label: doc.title, url: doc.url)],
    );
  }

  Future<void> _runAskTheWeb(String question) async {
    _cancelToken?.cancel();
    final cancel = CancelToken();
    _cancelToken = cancel;

    final marvinMode = ref.read(aiControllerProvider).settings.marvinMode;
    setState(() {
      _running = true;
      _question = question;
      _answer = '';
      _error = null;
      _sources = const [];
      _statusLabel = marvinMode ? 'Sighing & searching the web…' : 'Searching web…';
    });

    try {
      final engine = ref.read(wearWebEngineProvider);
      final shield = ref.read(wearBrowserControllerProvider).shieldEnabled;
      final searchDoc = await engine.searchWeb(
        query: question,
        shieldEnabled: shield,
      );
      if (!mounted || cancel.isCancelled) return;

      final topLinks = searchDoc.links.take(2).toList();
      final contextBuf = StringBuffer('Search Snippets:\n${searchDoc.plainText}\n');
      final fetchedSources = <WearLinkItem>[];

      if (topLinks.isNotEmpty) {
        setState(() {
          _statusLabel = marvinMode
              ? 'Enduring ${topLinks.length} web pages…'
              : 'Reading ${topLinks.length} sources…';
        });
        final docs = await Future.wait(
          topLinks.map(
            (l) => engine
                .fetchPage(l.url, shieldEnabled: shield)
                .timeout(const Duration(seconds: 7), onTimeout: () {
              return WearDocument(
                url: l.url,
                title: l.label,
                domain: UrlUtils.displayDomain(l.url),
                errorMessage: 'Timeout',
                fetchedAt: DateTime.now().millisecondsSinceEpoch,
              );
            }),
          ),
        );
        for (final d in docs) {
          if (!d.hasError && d.plainText.isNotEmpty) {
            final clip = d.plainText.length > 1800
                ? d.plainText.substring(0, 1800)
                : d.plainText;
            contextBuf.writeln('\n--- Source: ${d.title} (${d.domain}) ---\n$clip');
            fetchedSources.add(WearLinkItem(label: d.title, url: d.url));
          }
        }
      }

      if (!mounted || cancel.isCancelled) return;
      await _streamToProvider(
        displayQuestion: question,
        userMessage: 'Web research context:\n$contextBuf\n\nAnswer concisely for my watch: $question',
        sources: fetchedSources.isNotEmpty ? fetchedSources : topLinks,
        existingCancelToken: cancel,
      );
    } catch (e) {
      if (mounted && !cancel.isCancelled) {
        setState(() {
          _running = false;
          _error = 'Search failed: $e';
        });
      }
    }
  }

  Future<void> _streamToProvider({
    required String displayQuestion,
    required String userMessage,
    required List<WearLinkItem> sources,
    CancelToken? existingCancelToken,
  }) async {
    final aiState = ref.read(aiControllerProvider);
    final provider = aiState.activeProvider;
    if (provider == null || !aiState.isAiEnabled) {
      setState(() {
        _running = false;
        _error = 'Sync an AI API key from Phone Marv first.';
      });
      return;
    }

    final key = (await ref.read(aiKeyVaultProvider).readKey(provider.id)) ?? '';
    if (key.trim().isEmpty && presetForType(provider.type).requiresApiKey) {
      setState(() {
        _running = false;
        _error = 'Missing API key for ${provider.name}. Sync from Phone Marv.';
      });
      return;
    }

    final cancel = existingCancelToken ?? CancelToken();
    _cancelToken = cancel;

    final marvinMode = aiState.settings.marvinMode;
    setState(() {
      _running = true;
      _question = displayQuestion;
      _answer = '';
      _error = null;
      _sources = sources;
      _statusLabel = marvinMode ? 'Sighing deeply…' : 'Marvin is thinking…';
    });

    final registry = ref.read(aiProviderRegistryProvider);
    final systemPrompt = _buildWearSystemPrompt(
      marvinMode: marvinMode,
      custom: aiState.settings.customInstructions,
    );

    final buffer = StringBuffer();
    try {
      await for (final delta in registry.streamTurn(
        config: provider,
        apiKey: key.trim(),
        model: provider.chatModel,
        systemPrompt: systemPrompt,
        messages: [AiWireMessage(role: 'user', text: userMessage)],
        tools: const [],
        cancelToken: cancel,
      )) {
        if (!mounted || cancel.isCancelled) break;
        if (delta.error != null && delta.error!.isNotEmpty) {
          setState(() => _error = delta.error);
          break;
        }
        if (delta.textDelta.isNotEmpty) {
          buffer.write(delta.textDelta);
          setState(() => _answer = buffer.toString());
        }
      }
    } catch (e) {
      if (mounted && !cancel.isCancelled) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _statusLabel = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(aiControllerProvider);
    final activeDoc = ref.watch(
      wearBrowserControllerProvider.select((s) => s.activeTab?.document),
    );
    final hasPage = activeDoc != null && !activeDoc.hasError;
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);

    return WearSwipeBackWrapper(
      onBack: widget.onBack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!aiState.isAiEnabled)
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: hInset + 4,
                  vertical: 28,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MarvPrismIcon(size: 28, muted: true),
                    const SizedBox(height: 6),
                    Text(
                      'Connect Marvin AI',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scan Watch QR from Phone Marv to sync your API key.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    WearMenuPill(
                      icon: Icons.qr_code_2_rounded,
                      title: 'Sync from Phone',
                      onTap: widget.onOpenSyncFromPhone,
                    ),
                  ],
                ),
              ),
            )
          else
            WearRotaryScrollable(
              controller: _scrollCtrl,
              active: widget.rotaryActive,
              child: ListView(
                controller: _scrollCtrl,
                padding: EdgeInsets.fromLTRB(
                  hInset,
                  WearLayout.topScrollPadding(context),
                  hInset,
                  WearLayout.bottomScrollPadding(context) + 16,
                ),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const MarvPrismIcon(size: 20),
                      const SizedBox(width: 6),
                      Text(
                        aiState.settings.marvinMode ? 'Marvin (Grumpy)' : 'Marvin',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                  if (aiState.activeProvider != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      aiState.activeProvider!.chatModel,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: palette.inkMuted),
                    ),
                  ],
                  const SizedBox(height: 10),

                  // Quick wrist action pills
                  if (hasPage) ...[
                    WearMenuPill(
                      icon: Icons.summarize_outlined,
                      title: 'Summarize Page',
                      subtitle: activeDoc.domain,
                      onTap: _running
                          ? () {}
                          : () => _runPagePrompt(
                                prompt:
                                    'Give me a super concise 3-bullet wrist TL;DR of this page (max ~85 words).',
                                displayQuestion: 'Summarize ${activeDoc.domain}',
                                doc: activeDoc,
                              ),
                    ),
                    const SizedBox(height: 7),
                    WearMenuPill(
                      icon: Icons.mic_rounded,
                      title: 'Ask About Page',
                      onTap: _running ? () {} : () => _askVoice(searchWeb: false),
                    ),
                    const SizedBox(height: 7),
                  ],

                  WearMenuPill(
                    icon: Icons.travel_explore_rounded,
                    title: 'Ask the Web',
                    subtitle: 'Voice search + AI brief',
                    onTap: _running ? () {} : () => _askVoice(searchWeb: true),
                  ),

                  if (_question.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      _question,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.accent,
                      ),
                    ),
                  ],

                  if (_running && _answer.isEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 11.8,
                        color: palette.dangerRed,
                      ),
                    ),
                  ],

                  if (_answer.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Text(
                        _answer,
                        style: TextStyle(
                          fontSize: 12.6,
                          height: 1.4,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                  ],

                  if (_sources.isNotEmpty && !_running) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Sources',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    for (final s in _sources)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: WearMenuPill(
                          icon: Icons.open_in_new_rounded,
                          title: s.label,
                          subtitle: UrlUtils.displayDomain(s.url),
                          onTap: () => widget.onOpenUrl(s.url),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          const WearTopClockHeader(subtitle: 'Marvin'),
          if (_running)
            WearEdgeButton(
              icon: Icons.stop_rounded,
              label: 'Stop',
              backgroundColor: palette.dangerRed,
              onTap: _stopStreaming,
            ),
        ],
      ),
    );
  }
}
