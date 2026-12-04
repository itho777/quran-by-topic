import 'package:flutter_test/flutter_test.dart';
import 'package:tafseer_id/features/razi/razi_link_target.dart';

void main() {
  test('ayah citations map to the in-app ayah route', () {
    final target = parseRaziLink('https://tafseer.id/#sura/18/verse/10');
    expect(target, isA<RaziAyahTarget>());
    target as RaziAyahTarget;
    expect(target.surah, 18);
    expect(target.ayah, 10);
    expect(target.route, '/surahs/18/ayahs/10');
  });

  test('topic citations keep the full hierarchical slug', () {
    final target = parseRaziLink(
      'https://tafseer.id/#topic/akhlak-akhlak-mulia-sabar',
    );
    expect(target, isA<RaziTopicTarget>());
    target as RaziTopicTarget;
    expect(target.tagId, 'akhlak-akhlak-mulia-sabar');
    expect(target.route, '/topics/akhlak-akhlak-mulia-sabar');
  });

  test('trailing sentence punctuation does not leak into the slug', () {
    final target = parseRaziLink('https://tafseer.id/#topic/provisions-as-test.')!
        as RaziTopicTarget;
    expect(target.tagId, 'provisions-as-test');

    final ayah = parseRaziLink('https://tafseer.id/#sura/3/verse/200).')!
        as RaziAyahTarget;
    expect(ayah.ayah, 200);
  });

  test('hadeeth.id links are classified for external hand-off', () {
    final target = parseRaziLink(
      'https://hadeeth.id/hadith.html?book=darimi&id=3240',
    );
    expect(target, isA<RaziExternalTarget>());
    expect((target as RaziExternalTarget).uri.queryParameters['book'], 'darimi');
  });

  test('out-of-range ayah numbers are rejected, not routed', () {
    expect(parseRaziLink('https://tafseer.id/#sura/115/verse/1'),
        isA<RaziUnsupportedTarget>());
    expect(parseRaziLink('https://tafseer.id/#sura/2/verse/0'),
        isA<RaziUnsupportedTarget>());
  });

  test('an unrecognised tafseer.id link is unsupported, never external', () {
    expect(parseRaziLink('https://tafseer.id/about'),
        isA<RaziUnsupportedTarget>());
    expect(parseRaziLink('https://tafseer.id/#/search?q=sabar'),
        isA<RaziUnsupportedTarget>());
  });

  test('unrelated hosts are unsupported and non-URLs are null', () {
    expect(parseRaziLink('https://example.com/x'), isA<RaziUnsupportedTarget>());
    expect(parseRaziLink('not a url'), isNull);
  });

  test('the fragment contract holds even when the path looks like a citation', () {
    // Guards against regressing to a whole-URL regex: a sura path WITHOUT the
    // hash fragment is not a citation shape the worker emits.
    expect(parseRaziLink('https://tafseer.id/sura/18/verse/10'),
        isA<RaziUnsupportedTarget>());
  });
}
