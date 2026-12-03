import 'package:flutter/material.dart';

/// Assistant replies are light markdown: `[QS 3:134](https://tafseer.id/#sura/3/verse/134)`
/// and `**bold**`. Plain `Text` prints the brackets, parentheses and the whole
/// URL; this renders the label as a tappable link and drops the raw syntax.
class RaziRichText extends StatelessWidget {
  const RaziRichText({
    super.key,
    required this.text,
    required this.style,
    required this.onLink,
  });

  final String text;
  final TextStyle style;
  final ValueChanged<String> onLink;

  static final RegExp _markdown = RegExp(
    r'\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)|\*\*([^*]+)\*\*',
  );
  static final RegExp _bareUrl = RegExp(r'https?:\/\/[^\s<>()]+', caseSensitive: false);

  static String _trimUrlPunctuation(String value) {
    var url = value;
    while (url.isNotEmpty && '.,;:!?'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    while (url.endsWith(')') &&
        '('.allMatches(url).length < ')'.allMatches(url).length) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  static InlineSpan _linkSpan(String label, String url, TextStyle style, ValueChanged<String> onLink) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onLink(url),
        child: Text(
          label,
          style: style.copyWith(
            color: Colors.tealAccent,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var index = 0;
    for (final match in _markdown.allMatches(text)) {
      if (match.start > index) {
        spans.addAll(_plainSpans(text.substring(index, match.start), style, onLink));
      }
      final label = match.group(1);
      final url = match.group(2);
      if (label != null && url != null) {
        spans.add(_linkSpan(label, url, style, onLink));
      } else if (match.group(3) != null) {
        spans.add(TextSpan(
          text: match.group(3),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ));
      }
      index = match.end;
    }
    if (index < text.length) {
      spans.addAll(_plainSpans(text.substring(index), style, onLink));
    }
    return RichText(text: TextSpan(style: style, children: spans));
  }

  static List<InlineSpan> _plainSpans(
    String value,
    TextStyle style,
    ValueChanged<String> onLink,
  ) {
    final spans = <InlineSpan>[];
    var index = 0;
    for (final match in _bareUrl.allMatches(value)) {
      final raw = match.group(0)!;
      final url = _trimUrlPunctuation(raw);
      if (match.start > index) {
        spans.add(TextSpan(text: value.substring(index, match.start)));
      }
      if (url.isEmpty) {
        spans.add(TextSpan(text: raw));
      } else {
        spans.add(_linkSpan(url, url, style, onLink));
        if (url.length < raw.length) {
          spans.add(TextSpan(text: raw.substring(url.length)));
        }
      }
      index = match.end;
    }
    if (index < value.length) {
      spans.add(TextSpan(text: value.substring(index)));
    }
    return spans;
  }
}
