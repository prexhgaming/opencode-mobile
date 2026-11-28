import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Renders an assistant reply.
///
/// Prose goes through a real Markdown renderer (headings, lists, tables,
/// blockquotes, links, emphasis), while fenced code keeps a dedicated widget so
/// it can carry a language label and a copy button. Splitting on fences rather
/// than configuring the renderer's `pre` builder keeps the code chrome fully
/// under our control and avoids depending on the transitive `markdown` types.
class AssistantMessage extends StatelessWidget {
  const AssistantMessage({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) =>
      MessageBody(text: text, style: AppText.body);
}

/// Shared renderer, reused for replies, reasoning summaries and details.
class MessageBody extends StatelessWidget {
  const MessageBody({
    super.key,
    required this.text,
    this.style = AppText.body,
    this.selectable = false,
  });

  final String text;
  final TextStyle style;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final List<MessageBlock> blocks = MessageBlock.parse(text);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int index = 0; index < blocks.length; index++)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : AppSpacing.sm),
            child: blocks[index].isCode
                ? _CodeBlock(block: blocks[index])
                : _prose(context, blocks[index]),
          ),
      ],
    );
  }

  Widget _prose(BuildContext context, MessageBlock block) {
    return MarkdownBody(
      data: block.text,
      selectable: selectable,
      styleSheet: markdownStyleSheet(style),
      onTapLink: (String text, String? href, String title) {
        if (href != null && href.isNotEmpty) {
          showLinkSheet(context, href);
        }
      },
    );
  }
}

/// The Markdown style sheet, derived from [base] so callers keep their text
/// size and colour while every block element stays consistent.
MarkdownStyleSheet markdownStyleSheet(TextStyle base) {
  return MarkdownStyleSheet(
    p: base,
    a: base.copyWith(
      color: AppColors.accent,
      decoration: TextDecoration.underline,
      decorationColor: AppColors.accent.withAlpha(90),
    ),
    em: base.copyWith(fontStyle: FontStyle.italic),
    strong: base.copyWith(fontWeight: FontWeight.w700),
    del: base.copyWith(decoration: TextDecoration.lineThrough),
    code: AppText.mono.copyWith(
      fontSize: 12,
      backgroundColor: AppColors.codeSurface,
      color: AppColors.codeText,
    ),
    blockSpacing: AppSpacing.sm,
    h1: base.copyWith(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3),
    h2: base.copyWith(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3),
    h3: base.copyWith(fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.3),
    h4: base.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3),
    h5: base.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
    h6: base.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700),
    listBullet: base,
    listIndent: 18,
    listBulletPadding: const EdgeInsets.only(right: AppSpacing.xs),
    blockquote: base.copyWith(color: AppColors.textSecondary),
    blockquoteDecoration: const BoxDecoration(
      color: AppColors.surfaceMuted,
      border: Border(
        left: BorderSide(color: AppColors.accent, width: 3),
      ),
    ),
    blockquotePadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    horizontalRuleDecoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.border)),
    ),
    tableHead: base.copyWith(fontWeight: FontWeight.w700),
    tableBody: base,
    tableBorder: TableBorder.all(color: AppColors.border),
    tableCellsPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: 6,
    ),
    // Flexible columns keep a wide table inside the transcript width instead of
    // overflowing it; cells wrap rather than being cut off.
    tableColumnWidth: const FlexColumnWidth(),
  );
}

/// A fenced code block: light surface, language label, copy button.
class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.block});

  final MessageBlock block;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.codeSurface,
        borderRadius: AppRadii.smAll,
        border: Border.all(color: AppColors.codeBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              4,
              AppSpacing.xs,
              0,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    block.language.isEmpty
                        ? 'CODE'
                        : block.language.toUpperCase(),
                    style: AppText.sectionLabel.copyWith(
                      fontSize: 10,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                _CopyButton(text: block.text),
              ],
            ),
          ),
          ConstrainedBox(
            // Very long blocks scroll vertically; the width is the transcript's,
            // so the horizontal scroll below handles long lines.
            constraints: const BoxConstraints(maxHeight: 380),
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Text(block.text, style: AppText.mono),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Copies the block and confirms inline, so no snackbar covers the transcript.
class _CopyButton extends StatefulWidget {
  const _CopyButton({required this.text});

  final String text;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _copy,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        foregroundColor: _copied ? AppColors.success : AppColors.textSecondary,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(
        _copied ? Icons.check_rounded : Icons.copy_rounded,
        size: 14,
      ),
      label: Text(
        _copied ? 'Copied' : 'Copy',
        style: AppText.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: _copied ? AppColors.success : AppColors.textSecondary,
        ),
      ),
    );
  }
}

/// Opens a link's URL in a sheet with a copy action.
///
/// Deliberately no `url_launcher`: it would add a plugin and platform config for
/// a rare action, and a coding assistant's links are usually something the user
/// wants to copy into a terminal rather than open in a browser.
Future<void> showLinkSheet(BuildContext context, String href) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Link', style: AppText.sectionLabel),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              href,
              style: AppText.body.copyWith(color: AppColors.accent),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: href));
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.textOnAccent,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadii.smAll,
                  ),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy link'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// One parsed piece of a message: either prose or a code block.
class MessageBlock {
  const MessageBlock({
    required this.text,
    required this.isCode,
    this.language = '',
  });

  final String text;
  final bool isCode;
  final String language;

  /// Splits a message on ``` fences.
  ///
  /// A fence that never closes (the normal case mid-stream) is kept as a code
  /// block rather than dropped, so the text does not jump around while the
  /// model is still typing.
  static List<MessageBlock> parse(String source) {
    final List<MessageBlock> blocks = <MessageBlock>[];
    final StringBuffer buffer = StringBuffer();
    bool inCode = false;
    String language = '';

    void flush() {
      final String value = buffer.toString();
      if (value.trim().isNotEmpty) {
        blocks.add(
          MessageBlock(
            text: inCode ? value.trimRight() : value.trim(),
            isCode: inCode,
            language: language,
          ),
        );
      }
      buffer.clear();
    }

    for (final String line in source.split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        flush();
        if (inCode) {
          inCode = false;
          language = '';
        } else {
          inCode = true;
          language = line.trim().substring(3).trim();
        }
        continue;
      }
      buffer.writeln(line);
    }
    flush();
    return blocks;
  }
}
