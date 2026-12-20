import 'package:flutter/material.dart';

/// Zero-dependency lightweight Markdown renderer tailored for release notes
/// and compact in-app announcements (headings, lists, bold, inline code, rules).
class SimpleMarkdownView extends StatelessWidget {
  final String data;
  final TextStyle? baseStyle;

  const SimpleMarkdownView({super.key, required this.data, this.baseStyle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final defaultStyle = (baseStyle ?? theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: baseStyle?.fontSize ?? 13.5,
          height: 1.5,
          color: baseStyle?.color ?? theme.colorScheme.onSurface,
        );
    final codeBg = isDark ? const Color(0xFF27272A) : const Color(0xFFF4F4F5);
    final codeFg = isDark ? const Color(0xFF67E8F9) : const Color(0xFF0F766E);
    final mutedColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
    final ruleColor = isDark ? const Color(0xFF3F3F46) : const Color(0xFFE4E4E7);

    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final widgets = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trim();

      if (trimmed.isEmpty) {
        if (widgets.isNotEmpty) {
          widgets.add(const SizedBox(height: 6));
        }
        continue;
      }

      if (RegExp(r'^(-{3,}|\*{3,})$').hasMatch(trimmed)) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: ruleColor),
          ),
        );
        continue;
      }

      // Headings (#, ##, ###)
      final headingMatch = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final content = headingMatch.group(2)!.trim();
        final size = level == 1
            ? 16.5
            : level == 2
            ? 15.0
            : 14.0;
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 8, bottom: 4),
            child: Text.rich(
              _parseInline(
                content,
                defaultStyle.copyWith(fontSize: size, fontWeight: FontWeight.w800),
                codeBg,
                codeFg,
              ),
            ),
          ),
        );
        continue;
      }

      // Unordered list (-, *, •) with simple nesting indent
      final bulletMatch = RegExp(r'^(\s*)([-*•])\s+(.*)$').firstMatch(raw);
      if (bulletMatch != null) {
        final indentSpaces = bulletMatch.group(1)!.length;
        final indent = (indentSpaces ~/ 2) * 14.0;
        final content = bulletMatch.group(3)!.trim();
        widgets.add(
          Padding(
            padding: EdgeInsets.only(left: indent, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 6),
                  child: Text(
                    indentSpaces >= 2 ? '◦' : '•',
                    style: defaultStyle.copyWith(
                      fontWeight: FontWeight.w800,
                      color: mutedColor,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _parseInline(content, defaultStyle, codeBg, codeFg),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      // Ordered list (1. item)
      final orderedMatch = RegExp(r'^(\s*)(\d+\.)\s+(.*)$').firstMatch(raw);
      if (orderedMatch != null) {
        final indent = (orderedMatch.group(1)!.length ~/ 2) * 14.0;
        final marker = orderedMatch.group(2)!;
        final content = orderedMatch.group(3)!.trim();
        widgets.add(
          Padding(
            padding: EdgeInsets.only(left: indent, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    marker,
                    style: defaultStyle.copyWith(
                      fontWeight: FontWeight.w700,
                      color: mutedColor,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _parseInline(content, defaultStyle, codeBg, codeFg),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      // Regular paragraph line
      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: Text.rich(
            _parseInline(trimmed, defaultStyle, codeBg, codeFg),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  TextSpan _parseInline(
    String text,
    TextStyle base,
    Color codeBg,
    Color codeFg,
  ) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*(.+?)\*\*|`([^`]+)`)');
    var cursor = 0;

    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final boldText = m.group(2);
      final codeText = m.group(3);
      if (boldText != null) {
        spans.add(
          TextSpan(
            text: boldText,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
      } else if (codeText != null) {
        spans.add(
          TextSpan(
            text: ' $codeText ',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 13.5) - 1,
              backgroundColor: codeBg,
              color: codeFg,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(style: base, children: spans);
  }
}
