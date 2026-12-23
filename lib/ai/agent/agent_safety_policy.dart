import '../../engine/viewport_metrics.dart';
import '../models/ai_models.dart';

enum SafetyOutcome { allow, requireApproval, handoffToUser }

class SafetyEvaluation {
  const SafetyEvaluation({
    required this.outcome,
    this.title = '',
    this.details = '',
    this.reason = '',
  });

  final SafetyOutcome outcome;
  final String title;
  final String details;
  final String reason;

  static const SafetyEvaluation allowed =
      SafetyEvaluation(outcome: SafetyOutcome.allow);
}

/// Evaluates every proposed agent tool call for financial, destructive,
/// credential, or anti-bot safety before execution.
class AgentSafetyPolicy {
  static final RegExp _highImpactLabelRe = RegExp(
    r'\b(buy now|purchase|place order|checkout|pay now|pay \$|confirm order|complete payment|subscribe|delete account|remove account|permanently delete|send email|send message|post comment|publish|transfer funds|wire transfer|authorize payment)\b',
    caseSensitive: false,
  );

  static SafetyEvaluation evaluate({
    required AiToolCall call,
    required List<InteractiveElementNode> lastElements,
    PageGuardStatus? guardStatus,
  }) {
    if (guardStatus != null &&
        guardStatus.hasCaptcha &&
        _isInteractionTool(call.name)) {
      return const SafetyEvaluation(
        outcome: SafetyOutcome.handoffToUser,
        title: 'Verification Required',
        details: 'This page is showing a CAPTCHA or anti-bot check.',
        reason:
            'Marvin does not bypass CAPTCHAs. Complete the check directly on the page and tap Resume.',
      );
    }

    if (call.name == 'click_element') {
      final id = (call.arguments['elementId'] as num?)?.toInt();
      final el = lastElements.where((e) => e.id == id).firstOrNull;
      if (el != null) {
        final combined = '${el.label} ${el.href ?? ''}'.trim();
        if (_highImpactLabelRe.hasMatch(combined)) {
          return SafetyEvaluation(
            outcome: SafetyOutcome.requireApproval,
            title: 'Confirm click on "${el.label.isEmpty ? '#$id' : el.label}"',
            details: 'Marvin wants to click a high-impact button or link.',
            reason: 'Detected financial, publishing, or destructive action.',
          );
        }
      }
    }

    if (call.name == 'type_text') {
      final id = (call.arguments['elementId'] as num?)?.toInt();
      final el = lastElements.where((e) => e.id == id).firstOrNull;
      if (el != null && el.isSensitive) {
        return SafetyEvaluation(
          outcome: SafetyOutcome.requireApproval,
          title: 'Sensitive input field (#$id)',
          details: 'Marvin wants to enter text into a password or payment field.',
          reason: 'Sensitive credential/payment input detected.',
        );
      }
      if (call.arguments['submit'] == true &&
          el != null &&
          _highImpactLabelRe.hasMatch(el.label)) {
        return SafetyEvaluation(
          outcome: SafetyOutcome.requireApproval,
          title: 'Confirm form submission',
          details: 'Marvin wants to submit "${el.label}".',
          reason: 'Submitting a high-impact form.',
        );
      }
    }

    if (call.name == 'close_tab') {
      return SafetyEvaluation(
        outcome: SafetyOutcome.requireApproval,
        title: 'Close browser tab',
        details: 'Marvin wants to close tab ${call.arguments['tabId'] ?? ''}.',
        reason: 'Confirm before closing one of your tabs.',
      );
    }

    return SafetyEvaluation.allowed;
  }

  static bool _isInteractionTool(String name) => const {
        'click_element',
        'click_at',
        'type_text',
        'select_option',
        'press_key',
      }.contains(name);
}
