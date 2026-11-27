import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
import 'package:opencode/shared/widgets/screen_header.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:provider/provider.dart';

/// AI chat for **one** project.
///
/// The conversation is loaded from and written to that project's own sandbox
/// (`<projectId>/chat/history.json`), so two projects can never share history.
/// The model call itself is still a stub — see [_stubReply].
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.projectId});

  /// Sandbox the screen is bound to; the screen never looks at other projects.
  final String projectId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  List<ChatMessage> _messages = <ChatMessage>[];
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final List<ChatMessage> history = await provider.loadChat(widget.projectId);
    if (!mounted) {
      return;
    }
    setState(() {
      _messages = List<ChatMessage>.of(history);
      _loading = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!_scroll.hasClients) {
        return;
      }
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _sending) {
      return;
    }
    final ProjectProvider provider = context.read<ProjectProvider>();
    final Project? project = provider.byId(widget.projectId);

    _input.clear();
    setState(() {
      _messages = <ChatMessage>[..._messages, ChatMessage.user(text)];
      _sending = true;
    });
    _scrollToBottom();
    await provider.saveChat(widget.projectId, _messages);

    if (!mounted) {
      return;
    }
    setState(() {
      _messages = <ChatMessage>[
        ..._messages,
        ChatMessage.assistant(_stubReply(project)),
      ];
      _sending = false;
    });
    _scrollToBottom();
    await provider.saveChat(widget.projectId, _messages);
  }

  /// Explicit placeholder for the future AI backend.
  ///
  /// It deliberately mentions the project sandbox, because the contract of this
  /// screen is that any model call receives **this** project's context only.
  String _stubReply(Project? project) {
    final String name = project?.name ?? widget.projectId;
    final String files = project?.fileSummary ?? '0 files';
    final String model = project?.model.label ?? 'configured';
    return 'History for "$name" is stored only inside this project '
        '(${widget.projectId}/chat/history.json).\n'
        'Context available: $name · $files.\n\n'
        'The model call is not wired up yet — the next step is to send this '
        'conversation to the $model backend with this project as the only '
        'context and stream the answer back here.';
  }

  @override
  Widget build(BuildContext context) {
    final ProjectProvider provider = context.watch<ProjectProvider>();
    final Project? project = provider.byId(widget.projectId);

    if (project == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              ScreenHeader(
                title: 'Chat',
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Text(
                      'This project no longer exists.\nIts workspace was deleted.',
                      textAlign: TextAlign.center,
                      style: AppText.bodySecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            ScreenHeader(
              title: project.name,
              subtitle: 'Isolated sandbox · ${project.id}',
              trailing: AppPill(
                label: project.model.shortLabel,
                icon: Icons.auto_awesome_rounded,
                background: AppColors.accentSoft,
                foreground: AppColors.accentDark,
                iconColor: AppColors.accent,
                maxLabelWidth: 120,
              ),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                    )
                  : (_messages.isEmpty
                      ? const _ChatEmptyState()
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.sm,
                            AppSpacing.lg,
                            AppSpacing.lg,
                          ),
                          itemCount: _messages.length,
                          itemBuilder: (BuildContext context, int index) =>
                              _ChatBubble(message: _messages[index]),
                        )),
            ),
            _ChatComposer(
              controller: _input,
              sending: _sending,
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatEmptyState extends StatelessWidget {
  const _ChatEmptyState();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SoftIconTile(
                size: 68,
                radius: 22,
                icon: Icons.forum_rounded,
                background: AppColors.accentSoft,
                foreground: AppColors.accent,
                borderColor: AppColors.beige,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'No messages yet',
                style: AppText.cardTitle.copyWith(fontSize: 16),
              ),
              const SizedBox(height: AppSpacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  'This chat belongs to this project only. Its history and '
                  'context stay inside its own sandbox folder.',
                  textAlign: TextAlign.center,
                  style: AppText.bodySecondary,
                ),
              ),
            ],
          ),
        ),
      );
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final bool isUser = message.isUser;
    final double maxWidth = MediaQuery.of(context).size.width * 0.82;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: isUser ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 6),
            bottomRight: Radius.circular(isUser ? 6 : 18),
          ),
          border: Border.all(
            color: isUser ? AppColors.accent : AppColors.border,
          ),
          boxShadow: AppShadows.subtle,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              message.content,
              style: AppText.body.copyWith(
                color: isUser ? AppColors.textOnAccent : AppColors.textPrimary,
                height: 1.42,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              Formatters.time(message.createdAt),
              style: AppText.caption.copyWith(
                color: isUser ? const Color(0xCCFFFFFF) : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatComposer extends StatelessWidget {
  const _ChatComposer({
    required this.controller,
    required this.sending,
    this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (String value) => onSend?.call(),
                  style: AppText.body,
                  decoration: InputDecoration(
                    hintText: 'Ask about this project…',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surfaceMuted,
                    hintStyle: AppText.bodySecondary
                        .copyWith(color: AppColors.textMuted),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.md,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: AppRadii.mdAll,
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: AppRadii.mdAll,
                      borderSide: const BorderSide(
                        color: AppColors.accent,
                        width: 1.3,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              AppButton(
                label: 'Send',
                icon: Icons.send_rounded,
                onPressed: sending ? null : onSend,
              ),
            ],
          ),
        ),
      );
}
