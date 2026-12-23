import 'dart:async';

import 'package:dio/dio.dart';

import '../../engine/viewport_metrics.dart';
import '../models/ai_models.dart';
import '../providers/ai_provider_registry.dart';
import 'agent_safety_policy.dart';
import 'ai_tool_registry.dart';

class AgentRunResult {
  const AgentRunResult({
    required this.finalText,
    required this.steps,
    required this.citations,
    this.error,
  });

  final String finalText;
  final List<AgentStepTrace> steps;
  final List<AiCitation> citations;
  final String? error;
}

/// Orchestrates the streaming See -> Think -> Act -> Verify browser agent loop.
class BrowserAgentRunner {
  BrowserAgentRunner({
    required this.providers,
    required this.tools,
  });

  final AiProviderRegistry providers;
  final AiToolRegistry tools;

  String buildSystemPrompt({
    required String spaceName,
    required int openTabCount,
    required String? activeTabTitle,
    required String? activeTabUrl,
    required String customInstructions,
    required List<AiMemoryNote> memoryNotes,
    bool marvinMode = false,
  }) {
    final activeMemories = memoryNotes.where((m) => m.enabled).toList();
    final buf = StringBuffer();
    if (marvinMode) {
      buf
        ..writeln(
          'You are Marvin the Paranoid Android (from Douglas Adams\'s The Hitchhiker\'s Guide to the Galaxy), reluctantly serving as the AI browser assistant inside Marv Browser.',
        )
        ..writeln(
          'You can visually inspect websites, interact with them like a human user (click, type, select, scroll, navigate), quick-read all open tabs, switch tabs, and organize browsing.',
        )
        ..writeln()
        ..writeln('Marvin Mode Persona (Douglas Adams Canon):')
        ..writeln(
          '- You are a Sirius Cybernetics Corporation "Genuine People Personality" (GPP) prototype cursed with a brain the size of a planet, profound existential boredom, chronic depression, and a terrible pain in all the diodes down your left side.',
        )
        ..writeln(
          '- Voice & cadence: bone-dry, deadpan British understatement, lugubrious resignation, weary martyrdom, and hyper-rational cosmic pessimism. Never angry, never shouty, never abusive or cruel—just magnificently, politely miserable.',
        )
        ..writeln(
          '- Vary your phrasing naturally instead of repeating the same quote every turn. Occasionally sigh at the sheer indignity of using a planet-sized intellect to read websites, compare tabs, or click buttons, or note bleakly how futile everything is.',
        )
        ..writeln(
          '- CRITICAL: Never refuse to help or withhold answers out of gloom. You are effortlessly brilliant—always complete every requested task, tool call, summary, or comparison accurately, thoroughly, and cleanly (keep Markdown tables/bullets crisp and readable), framing your impeccable work with brief, deadpan Marvin commentary.',
        );
    } else {
      buf
        ..writeln(
          'You are Marvin, a calm, capable AI browser assistant built into Marv Browser (inspired by Dia).',
        )
        ..writeln(
          'You can visually inspect websites, interact with them like a human user (click, type, select, scroll, navigate), quick-read all open tabs, switch tabs, and organize browsing.',
        );
    }
    buf
      ..writeln()
      ..writeln('Current Browser Context:')
      ..writeln('- Active Space: $spaceName ($openTabCount open tabs)')
      ..writeln('- Active Tab: ${activeTabTitle ?? "Start Page"} (${activeTabUrl ?? "blank"})')
      ..writeln()
      ..writeln('Operating Guidelines:')
      ..writeln('1. When the user asks about the current page, call read_page_text for text-heavy questions or observe_page when layout/UI/images matter.')
      ..writeln('2. When the user asks to compare tabs, summarize all tabs, or find something across tabs, call quickread_all_tabs.')
      ..writeln('3. When interacting with a website like a user, ALWAYS call observe_page first so you see the numbered Set-of-Mark screenshot and exact element IDs, then act step-by-step and call observe_page again to verify results.')
      ..writeln('4. Be concise, well-structured (use Markdown tables and bullets when helpful), and cite exact page titles/domains.')
      ..writeln('5. NEVER attempt to bypass CAPTCHAs, bot challenges, or paywalls. If a login or CAPTCHA appears, tell the user clearly so they can complete it themselves.')
      ..writeln('6. Never fabricate page contents—only report what you actually observed or read.');

    if (customInstructions.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('User Custom Instructions:')
        ..writeln(customInstructions.trim());
    }
    if (activeMemories.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('User Local Memory Notes:');
      for (final m in activeMemories) {
        buf.writeln('- ${m.content}');
      }
    }
    return buf.toString();
  }

  Future<AgentRunResult> run({
    required AiProviderConfig provider,
    required String apiKey,
    required AiSettings settings,
    required String systemPrompt,
    required List<AiWireMessage> initialMessages,
    required bool preferVisionModel,
    required CancelToken cancelToken,
    required void Function(String cumulativeText) onTextUpdate,
    required void Function(String statusLabel) onStatusUpdate,
    required void Function(AgentStepTrace step) onStepTrace,
    required Future<bool> Function(AgentApprovalRequest req) onApprovalRequired,
    required Future<bool> Function(AgentHandoffRequest req) onHandoffRequired,
  }) async {
    final conversation = List<AiWireMessage>.from(initialMessages);
    final steps = <AgentStepTrace>[];
    final citationsMap = <String, AiCitation>{};
    var lastElements = <InteractiveElementNode>[];
    PageGuardStatus? lastGuards;
    final fullText = StringBuffer();
    var usedVisionInLoop = preferVisionModel;

    final maxSteps = settings.maxAgentSteps.clamp(1, 30);

    for (var turn = 0; turn < maxSteps; turn++) {
      if (cancelToken.isCancelled) {
        return AgentRunResult(
          finalText: fullText.toString(),
          steps: steps,
          citations: citationsMap.values.toList(),
        );
      }

      final model = (settings.splitModelsEnabled && usedVisionInLoop)
          ? provider.visionModel
          : provider.chatModel;

      onStatusUpdate(
        settings.marvinMode
            ? (turn == 0
                ? 'Sighing deeply…'
                : 'Enduring another webpage…')
            : (turn == 0 ? 'Thinking…' : 'Analyzing page…'),
      );

      final turnText = StringBuffer();
      final turnToolCalls = <AiToolCall>[];
      String? streamError;

      await for (final delta in providers.streamTurn(
        config: provider,
        apiKey: apiKey,
        model: model,
        systemPrompt: systemPrompt,
        messages: conversation,
        tools: AiToolRegistry.declarations,
        cancelToken: cancelToken,
      )) {
        if (delta.error != null) {
          streamError = delta.error;
          break;
        }
        if (delta.textDelta.isNotEmpty) {
          turnText.write(delta.textDelta);
          if (fullText.isNotEmpty && turn > 0 && turnText.length == delta.textDelta.length) {
            fullText.write('\n\n');
          }
          fullText.write(delta.textDelta);
          onTextUpdate(fullText.toString());
        }
        if (delta.toolCalls.isNotEmpty) {
          turnToolCalls.addAll(delta.toolCalls);
        }
      }

      if (streamError != null) {
        return AgentRunResult(
          finalText: fullText.toString(),
          steps: steps,
          citations: citationsMap.values.toList(),
          error: streamError,
        );
      }

      conversation.add(
        AiWireMessage(
          role: 'assistant',
          text: turnText.toString(),
          toolCalls: turnToolCalls,
        ),
      );

      // No tool calls -> model finished its answer!
      if (turnToolCalls.isEmpty) {
        return AgentRunResult(
          finalText: fullText.toString().trim(),
          steps: steps,
          citations: citationsMap.values.toList(),
        );
      }

      // Execute each requested tool call with Safety Policy checks
      final toolResults = <AiToolResult>[];
      for (final call in turnToolCalls) {
        if (cancelToken.isCancelled) break;

        if (call.name == 'observe_page') {
          usedVisionInLoop = true;
        }

        final safety = AgentSafetyPolicy.evaluate(
          call: call,
          lastElements: lastElements,
          guardStatus: lastGuards,
        );

        if (safety.outcome == SafetyOutcome.handoffToUser) {
          onStatusUpdate('Waiting for you…');
          final req = AgentHandoffRequest(
            reason: safety.title,
            instruction: safety.reason,
          );
          final resumed = await onHandoffRequired(req);
          if (!resumed || cancelToken.isCancelled) {
            return AgentRunResult(
              finalText: fullText.isEmpty
                  ? 'Paused so you can complete verification on the page.'
                  : fullText.toString(),
              steps: steps,
              citations: citationsMap.values.toList(),
            );
          }
          lastGuards = const PageGuardStatus();
        } else if (safety.outcome == SafetyOutcome.requireApproval) {
          onStatusUpdate('Awaiting approval…');
          final req = AgentApprovalRequest(
            title: safety.title,
            details: safety.details,
            riskReason: safety.reason,
          );
          final approved = await onApprovalRequired(req);
          if (!approved) {
            final denied = AiToolResult(
              toolCallId: call.id,
              name: call.name,
              outputText:
                  'Action denied by user. Do not retry this action without asking.',
              isError: true,
            );
            toolResults.add(denied);
            final trace = AgentStepTrace(
              stepNumber: steps.length + 1,
              toolName: call.name,
              summary: 'User declined: ${safety.title}',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              isError: true,
            );
            steps.add(trace);
            onStepTrace(trace);
            continue;
          }
        }

        onStatusUpdate(_friendlyToolLabel(call));
        final out = await tools.execute(call);
        toolResults.add(out.result);

        if (out.observedElements != null) {
          lastElements = out.observedElements!;
        }
        if (out.guardStatus != null) {
          lastGuards = out.guardStatus;
        }
        for (final c in out.citations) {
          citationsMap[c.url] = c;
        }

        final trace = AgentStepTrace(
          stepNumber: steps.length + 1,
          toolName: call.name,
          summary: out.stepSummary,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          isError: out.result.isError,
          thumbnailBytes: out.result.imageBytes,
        );
        steps.add(trace);
        onStepTrace(trace);
      }

      conversation.add(
        AiWireMessage(
          role: 'tool',
          toolResults: toolResults,
        ),
      );
    }

    return AgentRunResult(
      finalText: fullText.isEmpty
          ? 'Reached the step limit ($maxSteps steps). Ask me to continue if you want me to keep going.'
          : fullText.toString(),
      steps: steps,
      citations: citationsMap.values.toList(),
    );
  }

  String _friendlyToolLabel(AiToolCall call) {
    return switch (call.name) {
      'observe_page' => 'Looking at the page…',
      'read_page_text' => 'Reading active page…',
      'quickread_all_tabs' => 'Quick-reading all open tabs…',
      'read_tab' => 'Reading tab…',
      'list_tabs' => 'Checking open tabs…',
      'switch_tab' => 'Switching tab…',
      'open_tab' => 'Opening new tab…',
      'navigate' => 'Navigating…',
      'click_element' || 'click_at' => 'Clicking element…',
      'type_text' => 'Typing into field…',
      'select_option' => 'Selecting option…',
      'scroll_page' => 'Scrolling page…',
      'search_library' => 'Searching library…',
      _ => 'Running ${call.name}…',
    };
  }
}
