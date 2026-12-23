import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:marv/ai/agent/agent_safety_policy.dart';
import 'package:marv/ai/agent/ai_tool_registry.dart';
import 'package:marv/ai/agent/browser_agent_runner.dart';
import 'package:marv/ai/context/html_text_extractor.dart';
import 'package:marv/ai/context/tab_content_cache.dart';
import 'package:marv/ai/models/ai_models.dart';
import 'package:marv/ai/providers/ai_provider_registry.dart';
import 'package:marv/ai/providers/anthropic_adapter.dart';
import 'package:marv/ai/providers/gemini_adapter.dart';
import 'package:marv/ai/providers/openai_compat_adapter.dart';
import 'package:marv/ai/state/ai_controller.dart';
import 'package:marv/ai/storage/ai_key_vault.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/core/models/browser_models.dart';
import 'package:marv/core/security/os_bridge.dart';
import 'package:marv/engine/native_input_channel.dart';
import 'package:marv/engine/viewport_metrics.dart';
import 'package:marv/features/adblock/adblock_engine.dart';
import 'package:marv/features/tabs/browser_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('Multi-Provider Request & SSE Serialization', () {
    test('Gemini adapter builds multimodal tool response and parses SSE chunks', () {
      final adapter = GeminiProviderAdapter();
      final body = adapter.buildRequestBody(
        systemPrompt: 'You are Marvin.',
        messages: [
          const AiWireMessage(role: 'user', text: 'Look at this site'),
          const AiWireMessage(
            role: 'assistant',
            toolCalls: [
              AiToolCall(
                id: 'c1',
                name: 'observe_page',
                arguments: {'includeScreenshot': true},
                providerMeta: {'thoughtSignature': 'sig_abc'},
              ),
            ],
          ),
          AiWireMessage(
            role: 'tool',
            toolResults: [
              AiToolResult(
                toolCallId: 'c1',
                name: 'observe_page',
                outputText: 'Found 3 buttons',
                imageBytes: Uint8List.fromList([1, 2, 3, 4]),
              ),
            ],
          ),
        ],
        tools: const [
          AiToolDeclaration(
            name: 'observe_page',
            description: 'Observe page',
            parameters: {'type': 'object', 'properties': {}},
          ),
        ],
      );

      final contents = body['contents'] as List;
      expect(contents.length, 3);
      // Thought signature preserved on model functionCall part
      final modelParts = (contents[1] as Map)['parts'] as List;
      expect((modelParts.first as Map)['thoughtSignature'], 'sig_abc');
      // Tool response includes both functionResponse AND inlineData vision image
      final toolParts = (contents[2] as Map)['parts'] as List;
      expect(toolParts.length, 2);
      expect((toolParts[1] as Map).containsKey('inlineData'), isTrue);

      // Parse SSE chunk with both text and functionCall
      final sseJson = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'Checking tabs...'},
                {
                  'functionCall': {
                    'name': 'quickread_all_tabs',
                    'args': {'maxCharsPerTab': 2000},
                  },
                  'thoughtSignature': 'sig_xyz',
                },
              ],
            },
          },
        ],
      });
      final delta = GeminiProviderAdapter.parseSseChunk(sseJson);
      expect(delta.textDelta, 'Checking tabs...');
      expect(delta.toolCalls.length, 1);
      expect(delta.toolCalls.first.name, 'quickread_all_tabs');
      expect(delta.toolCalls.first.providerMeta?['thoughtSignature'], 'sig_xyz');
    });

    test('Anthropic and OpenAI-compatible adapters embed tool screenshots cleanly', () {
      final claude = AnthropicProviderAdapter();
      final openai = OpenAiCompatProviderAdapter();
      final messages = [
        AiWireMessage(
          role: 'tool',
          toolResults: [
            AiToolResult(
              toolCallId: 'tc_1',
              name: 'observe_page',
              outputText: 'Viewport ready',
              imageBytes: Uint8List.fromList([9, 8, 7]),
            ),
          ],
        ),
      ];

      final claudeBody = claude.buildRequestBody(
        model: 'claude-sonnet-5-6',
        systemPrompt: 'Marv',
        messages: messages,
        tools: const [],
      );
      final cMsgs = claudeBody['messages'] as List;
      final cToolBlock = ((cMsgs.first as Map)['content'] as List).first as Map;
      expect((cToolBlock['content'] as List).length, 2);

      final oaiBody = openai.buildRequestBody(
        model: 'gpt-6.3-astra',
        systemPrompt: 'Marv',
        messages: messages,
        tools: const [],
      );
      final oMsgs = oaiBody['messages'] as List;
      // system + tool + user vision follow-up frame
      expect(oMsgs.length, 3);
      expect((oMsgs.last as Map)['role'], 'user');
    });
  });

  group('AgentSafetyPolicy', () {
    const safeButton = InteractiveElementNode(
      id: 1,
      tag: 'button',
      role: 'button',
      label: 'Next page',
      cssRect: ElementBounds(x: 10, y: 10, width: 80, height: 32),
      pixelRect: ElementBounds(x: 10, y: 10, width: 80, height: 32),
    );
    const buyButton = InteractiveElementNode(
      id: 2,
      tag: 'button',
      role: 'button',
      label: 'Buy Now — \$99',
      cssRect: ElementBounds(x: 10, y: 60, width: 120, height: 40),
      pixelRect: ElementBounds(x: 10, y: 60, width: 120, height: 40),
    );
    const passwordInput = InteractiveElementNode(
      id: 3,
      tag: 'input',
      role: 'password',
      label: 'Password',
      inputType: 'password',
      isSensitive: true,
      cssRect: ElementBounds(x: 10, y: 120, width: 200, height: 40),
      pixelRect: ElementBounds(x: 10, y: 120, width: 200, height: 40),
    );

    test('allows normal clicks, requires approval on purchases & passwords, hands off on CAPTCHA', () {
      expect(
        AgentSafetyPolicy.evaluate(
          call: const AiToolCall(id: '1', name: 'click_element', arguments: {'elementId': 1}),
          lastElements: const [safeButton, buyButton, passwordInput],
        ).outcome,
        SafetyOutcome.allow,
      );

      expect(
        AgentSafetyPolicy.evaluate(
          call: const AiToolCall(id: '2', name: 'click_element', arguments: {'elementId': 2}),
          lastElements: const [safeButton, buyButton, passwordInput],
        ).outcome,
        SafetyOutcome.requireApproval,
      );

      expect(
        AgentSafetyPolicy.evaluate(
          call: const AiToolCall(
            id: '3',
            name: 'type_text',
            arguments: {'elementId': 3, 'text': 'hunter2'},
          ),
          lastElements: const [safeButton, buyButton, passwordInput],
        ).outcome,
        SafetyOutcome.requireApproval,
      );

      expect(
        AgentSafetyPolicy.evaluate(
          call: const AiToolCall(id: '4', name: 'click_element', arguments: {'elementId': 1}),
          lastElements: const [safeButton],
          guardStatus: const PageGuardStatus(hasCaptcha: true),
        ).outcome,
        SafetyOutcome.handoffToUser,
      );
    });
  });

  group('Quick-Read HtmlTextExtractor & TabContentCache', () {
    test('strips scripts/nav/footer and decodes entities cleanly', () {
      const html = '''
        <html>
          <head><title>Marv &amp; Friends</title><style>.x{color:red}</style></head>
          <body>
            <nav>Menu Home About</nav>
            <article><h1>Don&#39;t Panic</h1><p>Calm browsing &mdash; everywhere.</p></article>
            <script>console.log("noise");</script>
            <footer>Copyright 2026</footer>
          </body>
        </html>
      ''';
      final extracted = HtmlTextExtractor.extract(html);
      expect(extracted.title, 'Marv & Friends');
      expect(extracted.text, contains("Don't Panic"));
      expect(extracted.text, contains('Calm browsing — everywhere.'));
      expect(extracted.text, isNot(contains('Menu Home')));
      expect(extracted.text, isNot(contains('console.log')));
    });

    test('never caches Private Space tab content', () async {
      final cache = TabContentCache();
      cache.put(
        tabId: 'p1',
        title: 'Private',
        url: 'https://private.example',
        text: 'Top secret',
        isPrivate: true,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final read = await cache.readTab(
        tab: BrowserTab(
          id: 'p1',
          spaceId: MarvDatabase.privateSpaceId,
          url: 'https://private.example',
          title: 'Private',
          isPrivate: true,
          lastActiveAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(read.source, 'hibernated');
      expect(read.text, isNot(contains('Top secret')));
    });
  });

  group('SQLite v2 AI Seeding & BYOK Gating', () {
    test('seeds 9 AI providers & built-in Dia /skills and gates AI strictly on saved key', () async {
      final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      final db = await MarvDatabase.open(overrideDb: raw);
      addTearDown(db.close);

      final providers = await db.getAiProviderConfigs();
      expect(providers.length, 9);
      expect(providers.first.type, AiProviderType.gemini);
      expect(providers.first.chatModel, 'gemini-helium');
      expect(providers.first.visionModel, 'gemini-4-hydrogen');

      final skills = await db.getAiSkills();
      expect(
        skills.map((s) => s.slug),
        containsAll(['summarize', 'compare', 'brief', 'act']),
      );

      final vault = AiKeyVault(inMemoryForTest: {});
      final dormantState = AiState(
        isLoaded: true,
        providers: providers,
        configuredKeyIds: (await vault.readAllKeys()).keys.toSet(),
      );
      expect(dormantState.isAiEnabled, isFalse);

      // Save Gemini key + enable Gemini config -> AI activates cleanly
      await vault.writeKey('provider-gemini', 'AIzaTestKey123');
      final enabledProviders = [
        for (final p in providers)
          if (p.id == 'provider-gemini') p.copyWith(enabled: true) else p,
      ];
      final activeState = AiState(
        isLoaded: true,
        providers: enabledProviders,
        configuredKeyIds: (await vault.readAllKeys()).keys.toSet(),
      );
      expect(activeState.isAiEnabled, isTrue);
      expect(activeState.activeProvider?.type, AiProviderType.gemini);
      expect(activeState.isAvailableForSpace(isPrivateSpace: false), isTrue);
      expect(activeState.isAvailableForSpace(isPrivateSpace: true), isFalse);

      // Persist Marvin Mode toggle in SQLite app_prefs and verify system prompt
      expect((await db.getAiSettings()).marvinMode, isFalse);
      await db.saveAiSettings(const AiSettings(marvinMode: true));
      expect((await db.getAiSettings()).marvinMode, isTrue);

      final osBridge = OsBridge();
      addTearDown(osBridge.dispose);
      final browserCtrl = BrowserController(
        db: db,
        adblock: AdblockEngine(),
        osBridge: osBridge,
      );
      final runner = BrowserAgentRunner(
        providers: AiProviderRegistry(),
        tools: AiToolRegistry(
          browserController: browserCtrl,
          tabCache: TabContentCache(),
          nativeInput: NativeInputChannel(),
        ),
      );

      final normalPrompt = runner.buildSystemPrompt(
        spaceName: 'Main',
        openTabCount: 2,
        activeTabTitle: 'Example',
        activeTabUrl: 'https://example.com',
        customInstructions: '',
        memoryNotes: const [],
        marvinMode: false,
      );
      final marvinPrompt = runner.buildSystemPrompt(
        spaceName: 'Main',
        openTabCount: 2,
        activeTabTitle: 'Example',
        activeTabUrl: 'https://example.com',
        customInstructions: '',
        memoryNotes: const [],
        marvinMode: true,
      );
      expect(normalPrompt, isNot(contains('Paranoid Android')));
      expect(marvinPrompt, contains('Paranoid Android'));
      expect(marvinPrompt, contains('brain the size of a planet'));
      expect(marvinPrompt, contains('diodes down your left side'));
    });
  });
}
