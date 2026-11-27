import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Renders an assistant reply.
///
/// Only two constructs are supported — fenced code blocks and `inline code` —
/// because that is what the agent actually emits. A full Markdown package would
/// be a large dependency for the benefit of a heading or two, so the parser
/// below stays deliberately small and predictable.
class AssistantMessage extends StatelessWidget {
  const AssistantMessage({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) =>
      MessageBody(text: text, style: AppText.body);
}

/// Shared text renderer, reused for replies, reasoning summaries and details.
class MessageBody extends StatelessWidget {
  const MessageBody({
    super.key,
    required this.text,
    this.style = AppText.body,
  });

  final String text;
  final TextStyle style;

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
                : _paragraph(blocks[index], style),
          ),
      ],
    );
  }

  Widget _paragraph(MessageBlock block, TextStyle base) {
    final List<InlineSpan> spans = <InlineSpan>[];
    final RegExp inline = RegExp(r'`([^`\n]+)`');
    int cursor = 0;
    for (final RegExpMatch match in inline.allMatches(block.text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: block.text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: AppText.mono.copyWith(
            backgroundColor: AppColors.surfaceMuted,
            color: AppColors.textPrimary,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < block.text.length) {
      spans.add(TextSpan(text: block.text.substring(cursor)));
    }
    return Text.rich(TextSpan(children: spans), style: base);
  }
}

/// A fenced code block, scrollable horizontally so long lines stay readable.
class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.block});

  final MessageBlock block;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (block.language.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Text(
                block.language.toUpperCase(),
                style: AppText.sectionLabel,
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.text,
              style: AppText.mono.copyWith(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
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
