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

  testWidgets('renders linked topic and ayah citations as tappable spans',
      (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RaziRichText(
          text: 'People of the Cave topic: '
              '[People of the Cave](https://tafseer.id/#topic/cave-people-of-the) '
              'and [Al-Kahf 18:10](https://tafseer.id/#sura/18/verse/10).',
          style: const TextStyle(fontSize: 14, color: Colors.white),
          onLink: tapped.add,
        ),
      ),
    ));

    await tester.tap(find.text('People of the Cave', skipOffstage: false).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Al-Kahf 18:10'));
    await tester.pumpAndSettle();
    expect(tapped, <String>[
      'https://tafseer.id/#topic/cave-people-of-the',
      'https://tafseer.id/#sura/18/verse/10',
    ]);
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
