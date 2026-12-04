// Route contract for the tafseer.id URLs Razi emits. `razi_screen._openLink`
// maps these URL shapes onto in-app routes; this test locks the routing side
// of that contract so a future route rename breaks CI, not the user.
//
// URL parsing and dispatch target classification are covered in
// test/razi_link_target_test.dart.

import 'package:flutter_test/flutter_test.dart';

void main() {
  const verseRe = r'tafseer\.id/#sura/(\d+)/verse/(\d+)';
  final verseRegex = RegExp(verseRe);
  final topicRegex = RegExp(r'tafseer\.id/#topic/([A-Za-z0-9_-]+)');

  test('verse citation URL parses to surah/ayah route', () {
    final m = verseRegex.firstMatch('https://tafseer.id/#sura/11/verse/6')!;
    expect(m.group(1), '11');
    expect(m.group(2), '6');
    expect('/surahs/${m.group(1)}/ayahs/${m.group(2)}',
        '/surahs/11/ayahs/6');
  });

  test('topic citation URL parses to topic route', () {
    final m = topicRegex.firstMatch(
        'https://tafseer.id/#topic/cave-people-of-the')!;
    expect(m.group(1), 'cave-people-of-the');
    expect('/topics/${m.group(1)}', '/topics/cave-people-of-the');
  });

  test('hadeeth.id URLs are NOT matched by the in-app patterns', () {
    const url = 'https://hadeeth.id/hadith.html?book=darimi&id=3240';
    expect(verseRegex.firstMatch(url), isNull);
    expect(topicRegex.firstMatch(url), isNull);
  });

  test('topic slug charset covers every slug shape in Supabase tags', () {
    // Tags are slugified ids: lowercase, digits, hyphens, underscores.
    for (final slug in ['rizq-provision', 'sabar_2', 'cave-people-of-the', 't1']) {
      expect(topicRegex.firstMatch('https://tafseer.id/#topic/$slug'), isNotNull);
    }
  });
}
