import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tafseer_id/features/razi/razi_rich_text.dart';

void main() {
  testWidgets('renders citation label, hides markdown, tap returns URL',
      (tester) async {
    final tapped = <String>[];
    const url = 'https://tafseer.id/#sura/3/verse/134';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RaziRichText(
          text: 'Lihat [QS 3:134]($url) dan **menahan amarah**.',
          style: const TextStyle(fontSize: 14, color: Colors.white),
          onLink: tapped.add,
        ),
      ),
    ));

    expect(find.text('QS 3:134'), findsOneWidget);
    final rich = tester.widget<RichText>(find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains('Lihat'),
    ));
    final root = rich.text as TextSpan;
    final plain = root.toPlainText();
    expect(plain, isNot(contains('https://')));
    expect(plain, isNot(contains('**')));
    final bold = (root.children ?? <InlineSpan>[])
        .whereType<TextSpan>()
        .any((span) => span.text == 'menahan amarah');
    expect(bold, isTrue);

    await tester.tap(find.text('QS 3:134'));
    await tester.pumpAndSettle();
    expect(tapped, <String>[url]);
  });

  testWidgets('bare URLs on their own lines become tappable links',
      (tester) async {
    final tapped = <String>[];
    // Exact shape the worker emits when qwen answers with raw links
    // (measured live: reply starts with URL lines, then prose).
    const reply = 'https://tafseer.id/#sura/15/verse/87\n'
        'https://hadeeth.id/hadith.html?book=darimi&id=3240\n'
        '\n'
        'Al-Fatihah is identified with the "seven oft-repeated verses".';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RaziRichText(
          text: reply,
          style: const TextStyle(fontSize: 14, color: Colors.white),
          onLink: tapped.add,
        ),
      ),
    ));

    expect(find.text('https://tafseer.id/#sura/15/verse/87'), findsOneWidget);
    expect(
      find.text('https://hadeeth.id/hadith.html?book=darimi&id=3240'),
      findsOneWidget,
    );

    await tester.tap(find.text('https://tafseer.id/#sura/15/verse/87'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('https://hadeeth.id/hadith.html?book=darimi&id=3240'));
    await tester.pumpAndSettle();
    expect(tapped, <String>[
      'https://tafseer.id/#sura/15/verse/87',
      'https://hadeeth.id/hadith.html?book=darimi&id=3240',
    ]);
  });
}
