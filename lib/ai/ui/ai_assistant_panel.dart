import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../../core/widgets/marv_toast.dart';
import '../models/ai_models.dart';

/// Dia-inspired Marvin Assistant UI used in BOTH:
/// - iPad / Tablet right-hand Side Panel (`⌘E`)
/// - Phone 3-detent Draggable Bottom Sheet with working 1:1 drag bar
class AiAssistantPanel extends ConsumerStatefulWidget {
  const AiAssistantPanel({
    super.key,
    required this.onOpenAiSettings,
    this.isPhoneSheet = false,
    this.scrollController,
    this.sheetController,
  });

  final VoidCallback onOpenAiSettings;
  final bool isPhoneSheet;
  final ScrollController? scrollController;
  final DraggableScrollableController? sheetController;

  @override
  ConsumerState<AiAssistantPanel> createState() => _AiAssistantPanelState();
}

class _AiAssistantPanelState extends ConsumerState<AiAssistantPanel> {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final Set<String> _attachedTabIds = {};
  bool _attachAllTabs = false;
  AiSkill? _selectedSkill;
  bool _showHistory = false;
  String? _inlineTrigger; // '@' or '/'

  @override
  void dispose() {
    _inputCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onInputChanged(String text) {
    final trimmed = text.trimLeft();
    if (trimmed.startsWith('/') && !trimmed.contains(' ')) {
      setState(() => _inlineTrigger = '/');
    } else if (text.endsWith('@') || RegExp(r'@[^\s]*$').hasMatch(text)) {
      setState(() => _inlineTrigger = '@');
    } else if (_inlineTrigger != null) {
      setState(() => _inlineTrigger = null);
    }
  }

  void _submit() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty && _selectedSkill == null) return;

    // Also parse explicit "/skill rest" if user typed it directly
    AiSkill? skill = _selectedSkill;
    var prompt = text;
    if (skill == null && text.startsWith('/')) {
      final parts = text.split(RegExp(r'\s+'));
      final slug = parts.first.substring(1).toLowerCase();
      final match = ref
          .read(aiControllerProvider)
          .skills
          .where((s) => s.slug.toLowerCase() == slug)
          .firstOrNull;
      if (match != null) {
        skill = match;
        prompt = parts.skip(1).join(' ').trim();
      }
    }

    final tabIds = _attachedTabIds.toList();
    final allTabs = _attachAllTabs;

    _inputCtrl.clear();
    setState(() {
      _attachedTabIds.clear();
      _attachAllTabs = false;
      _selectedSkill = null;
      _inlineTrigger = null;
    });

    ref.read(aiControllerProvider.notifier).sendPrompt(
          prompt: prompt,
          attachedTabIds: tabIds,
          attachAllSpaceTabs: allTabs,
          skill: skill,
        );
  }

  @override
  Widget build(BuildContext context) {
    final ai = ref.watch(aiControllerProvider);
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final browser = ref.watch(browserControllerProvider);
    final palette = context.marv;
    final activeProvider = ai.activeProvider;
    final openWebTabs =
        browser.activeSpaceTabs.where((t) => !t.isBlank).toList();

    final headerRow = Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        widget.isPhoneSheet ? 2 : 10,
        8,
        8,
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 16,
              color: palette.accent,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Marvin',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: palette.inkPrimary,
                  ),
                ),
                if (activeProvider != null)
                  Text(
                    '${activeProvider.name} · ${activeProvider.chatModel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Chat History',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              _showHistory
                  ? Icons.chat_bubble_outline_rounded
                  : Icons.history_rounded,
              size: 19,
              color: palette.inkSecondary,
            ),
            onPressed: () {
              aiCtrl.refreshConversationsForCurrentSpace();
              setState(() => _showHistory = !_showHistory);
            },
          ),
          IconButton(
            tooltip: 'New Chat',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.edit_square,
              size: 18,
              color: palette.inkSecondary,
            ),
            onPressed: () {
              setState(() => _showHistory = false);
              aiCtrl.startNewChat();
            },
          ),
          IconButton(
            tooltip: 'Marvin Settings & Keys',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.tune_rounded,
              size: 18,
              color: palette.inkSecondary,
            ),
            onPressed: widget.onOpenAiSettings,
          ),
          IconButton(
            tooltip: 'Close',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 19,
              color: palette.inkSecondary,
            ),
            onPressed: aiCtrl.closePanel,
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: widget.isPhoneSheet
            ? const BorderRadius.vertical(top: Radius.circular(24))
            : null,
        border: widget.isPhoneSheet
            ? Border(top: BorderSide(color: palette.hairline))
            : Border(left: BorderSide(color: palette.hairline)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
          if (widget.isPhoneSheet && widget.sheetController != null)
            MarvSheetDragHandle(
              controller: widget.sheetController!,
              minSize: 0.24,
              maxSize: 0.94,
              snapSizes: const [0.34, 0.62, 0.94],
              onDismiss: aiCtrl.closePanel,
              child: headerRow,
            )
          else
            headerRow,
          Divider(height: 1, color: palette.hairline),

          // Body: History OR Chat / Empty Starter
          Expanded(
            child: _showHistory
                ? _ConversationHistoryList(
                    conversations: ai.conversations,
                    activeId: ai.activeConversationId,
                    onSelect: (id) {
                      aiCtrl.selectConversation(id);
                      setState(() => _showHistory = false);
                    },
                    onDelete: aiCtrl.deleteConversation,
                  )
                : ai.messages.isEmpty
                    ? _EmptyStarterView(
                        scrollController: widget.scrollController,
                        openTabCount: openWebTabs.length,
                        skills: ai.skills,
                        onInvokeSkill: (skill) {
                          aiCtrl.sendPrompt(prompt: '', skill: skill);
                        },
                        onQuickAction: (prompt, {bool allTabs = false}) {
                          aiCtrl.sendPrompt(
                            prompt: prompt,
                            attachAllSpaceTabs: allTabs,
                          );
                        },
                      )
                    : ListView.builder(
                        controller: widget.scrollController,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                        itemCount: ai.messages.length,
                        itemBuilder: (context, idx) {
                          final msg = ai.messages[idx];
                          final isLastStreaming = ai.isStreaming &&
                              idx == ai.messages.length - 1 &&
                              msg.role == 'assistant';
                          return _MessageBubble(
                            message: msg,
                            isStreaming: isLastStreaming,
                            statusLabel: ai.activeStatus,
                            onTapCitation: (c) {
                              final browserCtrl = ref
                                  .read(browserControllerProvider.notifier);
                              if (c.tabId != null &&
                                  browser.tabById(c.tabId) != null) {
                                browserCtrl.selectTab(c.tabId!);
                              } else if (c.url.isNotEmpty) {
                                browserCtrl.openNewTab(url: c.url);
                              }
                            },
                          );
                        },
                      ),
          ),

          // Inline @mention or /skill picker popover
          if (_inlineTrigger == '/')
            _InlineSkillPicker(
              skills: ai.skills,
              filter: _inputCtrl.text.trim().replaceFirst('/', ''),
              onPick: (skill) {
                setState(() {
                  _selectedSkill = skill;
                  _inlineTrigger = null;
                  _inputCtrl.clear();
                });
                _focusNode.requestFocus();
              },
            )
          else if (_inlineTrigger == '@')
            _InlineTabMentionPicker(
              tabs: openWebTabs,
              onPickAll: () {
                setState(() {
                  _attachAllTabs = true;
                  _inlineTrigger = null;
                  _stripTrailingAt();
                });
              },
              onPickTab: (tabId) {
                setState(() {
                  _attachedTabIds.add(tabId);
                  _inlineTrigger = null;
                  _stripTrailingAt();
                });
              },
            ),

          // Attached Context Chips (@tab, @All Tabs, /skill)
          if (_selectedSkill != null ||
              _attachAllTabs ||
              _attachedTabIds.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  if (_selectedSkill != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text('/${_selectedSkill!.slug}'),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => setState(() => _selectedSkill = null),
                      ),
                    ),
                  if (_attachAllTabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        avatar: const Icon(Icons.layers_outlined, size: 15),
                        label: Text('@All Tabs (${openWebTabs.length})'),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => setState(() => _attachAllTabs = false),
                      ),
                    ),
                  for (final tid in _attachedTabIds)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(
                          '@${UrlUtils.displayDomain(browser.tabById(tid)?.url ?? 'Tab')}',
                        ),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () =>
                            setState(() => _attachedTabIds.remove(tid)),
                      ),
                    ),
                ],
              ),
            ),

          // Bottom Composer (1:1 instant Padding so Gboard animates at 120fps)
          Builder(
            builder: (context) {
              final keyboardInset = widget.isPhoneSheet
                  ? MediaQuery.viewInsetsOf(context).bottom
                  : 0.0;
              return SafeArea(
                top: false,
                bottom: keyboardInset == 0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 6, 12, keyboardInset + 10),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: palette.hairline),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Mention @tab or @All Tabs',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.alternate_email_rounded,
                            size: 19,
                            color: _inlineTrigger == '@'
                                ? palette.accent
                                : palette.inkMuted,
                          ),
                          onPressed: () => setState(() {
                            _inlineTrigger = _inlineTrigger == '@' ? null : '@';
                          }),
                        ),
                        IconButton(
                          tooltip: 'Run /skill',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.bolt_rounded,
                            size: 19,
                            color: _inlineTrigger == '/'
                                ? palette.accent
                                : palette.inkMuted,
                          ),
                          onPressed: () => setState(() {
                            _inlineTrigger = _inlineTrigger == '/' ? null : '/';
                          }),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _inputCtrl,
                            focusNode: _focusNode,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: palette.inkPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: _selectedSkill != null
                                  ? 'Add details for /${_selectedSkill!.slug}…'
                                  : 'Ask Marvin, @tabs, or /skills…',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: palette.inkMuted,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 10,
                              ),
                            ),
                            onChanged: _onInputChanged,
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                        if (ai.isStreaming)
                          IconButton(
                            tooltip: 'Stop',
                            icon: Icon(
                              Icons.stop_circle_rounded,
                              color: palette.dangerRed,
                              size: 26,
                            ),
                            onPressed: aiCtrl.stopGeneration,
                          )
                        else
                          IconButton(
                            tooltip: 'Send',
                            icon: Icon(
                              Icons.arrow_upward_rounded,
                              color: palette.accent,
                              size: 22,
                            ),
                            onPressed: _submit,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
        ),
      ),
    );
  }

  void _stripTrailingAt() {
    final next = _inputCtrl.text.replaceFirst(RegExp(r'@[^\s]*$'), '');
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }
}

class _EmptyStarterView extends StatelessWidget {
  const _EmptyStarterView({
    required this.openTabCount,
    required this.skills,
    required this.onInvokeSkill,
    required this.onQuickAction,
    this.scrollController,
  });

  final int openTabCount;
  final List<AiSkill> skills;
  final ValueChanged<AiSkill> onInvokeSkill;
  final void Function(String prompt, {bool allTabs}) onQuickAction;
  final ScrollController? scrollController;

  static const _priorityOrder = [
    'summarize',
    'compare',
    'brief',
    'act',
    'extract',
    'explain',
    'draft',
  ];

  List<AiSkill> _orderedStarterSkills(List<AiSkill> input) {
    final sorted = List<AiSkill>.from(input);
    sorted.sort((a, b) {
      final ia = _priorityOrder.indexOf(a.slug);
      final ib = _priorityOrder.indexOf(b.slug);
      if (ia != -1 && ib != -1) return ia.compareTo(ib);
      if (ia != -1) return -1;
      if (ib != -1) return 1;
      return a.slug.compareTo(b.slug);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      children: [
        Text(
          'What can Marvin help with?',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: palette.inkPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Marvin can look at and interact with this website, quick-read all $openTabCount open ${openTabCount == 1 ? 'tab' : 'tabs'}, or switch tabs for you.',
          style: TextStyle(fontSize: 13, color: palette.inkMuted),
        ),
        const SizedBox(height: 16),
        for (final skill in _orderedStarterSkills(skills))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: () => onInvokeSkill(skill),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.hairline),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '/${skill.slug}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              skill.name,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: palette.inkPrimary,
                              ),
                            ),
                            Text(
                              skill.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MessageBubble extends StatefulWidget {
  const _MessageBubble({
    required this.message,
    required this.isStreaming,
    required this.statusLabel,
    required this.onTapCitation,
  });

  final AiChatMessage message;
  final bool isStreaming;
  final String statusLabel;
  final ValueChanged<AiCitation> onTapCitation;

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble> {
  bool _stepsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final isUser = widget.message.role == 'user';

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.accent.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.message.contextChips.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final c in widget.message.contextChips)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            c,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: palette.accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Text(
                widget.message.content,
                style: TextStyle(
                  fontSize: 14.5,
                  color: palette.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Collapsible Agent Steps Timeline
          if (widget.message.agentSteps.isNotEmpty) ...[
            InkWell(
              onTap: () => setState(() => _stepsExpanded = !_stepsExpanded),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.hairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      size: 14,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${widget.message.agentSteps.length} browser ${widget.message.agentSteps.length == 1 ? 'step' : 'steps'}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _stepsExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 16,
                      color: palette.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
            if (_stepsExpanded)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final step in widget.message.agentSteps)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${step.stepNumber}. ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: step.isError
                                    ? palette.dangerRed
                                    : palette.accent,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                step.summary,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],

          // Streaming status or Markdown response
          if (widget.message.content.isEmpty && widget.isStreaming)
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
                Text(
                  widget.statusLabel.isEmpty ? 'Thinking…' : widget.statusLabel,
                  style: TextStyle(fontSize: 13, color: palette.inkMuted),
                ),
              ],
            )
          else
            MarkdownBody(
              data: widget.message.content,
              selectable: true,
              styleSheet: MarkdownStyleSheet(
                p: TextStyle(
                  fontSize: 14.5,
                  height: 1.48,
                  color: palette.inkPrimary,
                ),
                h1: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.inkPrimary,
                ),
                h2: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.inkPrimary,
                ),
                h3: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: palette.inkPrimary,
                ),
                code: TextStyle(
                  fontSize: 13,
                  color: palette.inkPrimary,
                  backgroundColor: palette.surfaceElevated,
                ),
                codeblockDecoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.hairline),
                ),
                tableBorder: TableBorder.all(color: palette.hairline),
              ),
            ),

          // Citations + Copy button
          if (!widget.isStreaming && widget.message.content.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final c in widget.message.citations.take(6))
                  ActionChip(
                    avatar: const Icon(Icons.link_rounded, size: 14),
                    label: Text(
                      UrlUtils.displayDomain(c.url),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: palette.surfaceElevated,
                    side: BorderSide(color: palette.hairline),
                    onPressed: () => widget.onTapCitation(c),
                  ),
                InkWell(
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(text: widget.message.content),
                    );
                    MarvToast.show(
                      context,
                      'Copied response',
                      icon: Icons.check_rounded,
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 15,
                      color: palette.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InlineSkillPicker extends StatelessWidget {
  const _InlineSkillPicker({
    required this.skills,
    required this.filter,
    required this.onPick,
  });

  final List<AiSkill> skills;
  final String filter;
  final ValueChanged<AiSkill> onPick;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final lower = filter.toLowerCase();
    final matched = skills
        .where(
          (s) =>
              s.slug.toLowerCase().contains(lower) ||
              s.name.toLowerCase().contains(lower),
        )
        .take(5)
        .toList();
    if (matched.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in matched)
              ListTile(
                dense: true,
                leading: Text(
                  '/${s.slug}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: palette.accent,
                  ),
                ),
                title: Text(s.name, style: const TextStyle(fontSize: 13.5)),
                subtitle: Text(
                  s.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
                onTap: () => onPick(s),
              ),
          ],
        ),
      ),
    );
  }
}

class _InlineTabMentionPicker extends StatelessWidget {
  const _InlineTabMentionPicker({
    required this.tabs,
    required this.onPickAll,
    required this.onPickTab,
  });

  final List<dynamic> tabs;
  final VoidCallback onPickAll;
  final ValueChanged<String> onPickTab;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      constraints: const BoxConstraints(maxHeight: 200),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              dense: true,
              leading: Icon(Icons.layers_outlined, size: 18, color: palette.accent),
              title: Text('@All Open Tabs (${tabs.length})'),
              subtitle: const Text('Quick-read every tab in this Space'),
              onTap: onPickAll,
            ),
            for (final t in tabs)
              ListTile(
                dense: true,
                leading: const Icon(Icons.tab_rounded, size: 17),
                title: Text(
                  t.title as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  UrlUtils.displayDomain(t.url as String),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
                onTap: () => onPickTab(t.id as String),
              ),
          ],
        ),
      ),
    );
  }
}

class _ConversationHistoryList extends StatelessWidget {
  const _ConversationHistoryList({
    required this.conversations,
    required this.activeId,
    required this.onSelect,
    required this.onDelete,
  });

  final List<AiConversation> conversations;
  final String? activeId;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    if (conversations.isEmpty) {
      return Center(
        child: Text(
          'No previous chats in this Space.',
          style: TextStyle(color: palette.inkMuted),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: conversations.length,
      itemBuilder: (context, idx) {
        final c = conversations[idx];
        return ListTile(
          dense: true,
          selected: c.id == activeId,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
          title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            onPressed: () => onDelete(c.id),
          ),
          onTap: () => onSelect(c.id),
        );
      },
    );
  }
}
