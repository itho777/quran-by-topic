/// Where a link inside a Razi reply should take the user.
///
/// The worker emits `https://tafseer.id/#sura/<s>/verse/<a>` for ayah citations
/// and `https://tafseer.id/#topic/<slug>` for curated topic pages; hadith rows
/// are plain `hadeeth.id` URLs. Parsing lives here as a pure function so the
/// routing contract is testable without a widget or a running router.
sealed class RaziLinkTarget {
  const RaziLinkTarget(this.url);

  final String url;
}

/// Open an in-app ayah detail page.
class RaziAyahTarget extends RaziLinkTarget {
  const RaziAyahTarget(super.url, this.surah, this.ayah);

  final int surah;
  final int ayah;

  String get route => '/surahs/$surah/ayahs/$ayah';
}

/// Open an in-app topic detail page.
class RaziTopicTarget extends RaziLinkTarget {
  const RaziTopicTarget(super.url, this.tagId);

  final String tagId;

  String get route => '/topics/$tagId';
}

/// Hand off to the browser (hadeeth.id).
class RaziExternalTarget extends RaziLinkTarget {
  const RaziExternalTarget(super.url, this.uri);

  final Uri uri;
}

/// A tafseer.id link the app cannot route yet.
class RaziUnsupportedTarget extends RaziLinkTarget {
  const RaziUnsupportedTarget(super.url, this.reason);

  final String reason;
}

final RegExp _verseFragment = RegExp(r'^sura/(\d+)/verse/(\d+)$');
final RegExp _topicFragment = RegExp(r'^topic/(.+)$');

/// Sentence punctuation and closing brackets wrap a citation in prose
/// (`[QS 3:200](…/#sura/3/verse/200))`), so trim them before matching — a
/// trailing `)` otherwise turns a valid ayah into an unsupported link.
String _trimFragment(String fragment) {
  var value = fragment.trim();
  const trailing = '.,;:!?)]}';
  while (value.isNotEmpty && trailing.contains(value[value.length - 1])) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// Classify [url]. Returns null when the URL is not a usable link.
RaziLinkTarget? parseRaziLink(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme) return null;

  final host = uri.host.toLowerCase();
  final isTafseer = host == 'tafseer.id' || host.endsWith('.tafseer.id');
  if (isTafseer) {
    // Match the hash FRAGMENT only: Android/browser URI normalization rewrites
    // the serialized form, and regexing the whole URL silently stops matching.
    final fragment = _trimFragment(uri.fragment);

    final verse = _verseFragment.firstMatch(fragment);
    if (verse != null) {
      final surah = int.tryParse(verse.group(1)!);
      final ayah = int.tryParse(verse.group(2)!);
      if (surah == null || surah < 1 || surah > 114 || ayah == null || ayah < 1) {
        return RaziUnsupportedTarget(url, 'invalid ayah reference');
      }
      return RaziAyahTarget(url, surah, ayah);
    }

    final topic = _topicFragment.firstMatch(fragment);
    if (topic != null) {
      final tagId = Uri.decodeComponent(topic.group(1)!).trim();
      if (tagId.isNotEmpty) return RaziTopicTarget(url, tagId);
    }

    return RaziUnsupportedTarget(url, 'unrecognised tafseer.id link');
  }

  if (host == 'hadeeth.id' || host.endsWith('.hadeeth.id')) {
    return RaziExternalTarget(url, uri);
  }

  return RaziUnsupportedTarget(url, 'unsupported host ${uri.host}');
}
