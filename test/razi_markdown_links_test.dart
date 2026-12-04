import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders citation label, hides markdown, tap returns URL',
      (tester) async {
    final tapped = <String>[];
    const url = 'https://tafseer.id/#sura/3/verse/134';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarkdownBody(
          data: 'Lihat [QS 3:134]($url) dan **menahan amarah**.',
          onTapLink: (text, href, title) => tapped.add(href!),
          styleSheet: MarkdownStyleSheet(p: const TextStyle(fontSize: 14, color: Colors.white)),
        ),
      ),
    ));

    final link = find.byWidgetPredicate(
      (widget) => widget is RichText && widget.text.toPlainText().contains('QS 3:134'),
    );
    expect(link, findsOneWidget);
    expect(tester.widget<RichText>(link).text.toPlainText(), contains('QS 3:134'));
    expect(tester.widget<RichText>(link).text.toPlainText(), isNot(contains('https://')));
    final paragraphs = tester.renderObjectList<RenderParagraph>(find.byType(RichText));
    final paragraph = paragraphs.firstWhere((p) => p.text.toPlainText().contains('QS 3:134'));
    final start = paragraph.text.toPlainText().indexOf('QS 3:134');
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + 1));
    await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
    await tester.pumpAndSettle();
    expect(tapped, <String>[url]);
  });

  testWidgets('MarkdownBody exposes topic, ayah and external links on taps',
      (tester) async {
    final tapped = <String>[];
    const topic = 'https://tafseer.id/#topic/cave-people-of-the';
    const ayah = 'https://tafseer.id/#sura/18/verse/10';
    const hadith = 'https://hadeeth.id/hadith.html?book=darimi&id=3240';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarkdownBody(
          data: '[People of the Cave]($topic), [Al-Kahf 18:10]($ayah), [Hadith]($hadith).',
          onTapLink: (text, href, title) => tapped.add(href!),
          styleSheet: MarkdownStyleSheet(a: const TextStyle(color: Colors.teal, decoration: TextDecoration.underline)),
        ),
      ),
    ));

    final paragraphs = tester.renderObjectList<RenderParagraph>(find.byType(RichText));
    final paragraph = paragraphs.firstWhere((p) => p.text.toPlainText().contains('People of the Cave'));
    for (final (label, href) in [
      ('People of the Cave', topic),
      ('Al-Kahf 18:10', ayah),
      ('Hadith', hadith),
    ]) {
      final plain = paragraph.text.toPlainText();
      final start = plain.indexOf(label);
      expect(start, greaterThanOrEqualTo(0));
      final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + 1));
      expect(boxes, isNotEmpty);
      await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
      await tester.pumpAndSettle();
      expect(tapped.last, href);
    }
    expect(tapped, [topic, ayah, hadith]);
  });

  testWidgets('plain text taps do not fire onTapLink', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarkdownBody(
          data: 'No links here.',
          onTapLink: (text, href, title) => tapped.add(href ?? ''),
        ),
      ),
    ));
    await tester.tap(find.text('No links here.'));
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);
  });


}
