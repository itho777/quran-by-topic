# Asbabun Nuzul — Credits & Data Sources

Data sources for the asbabun nuzul (occasions of revelation) datasets used by
tafseer.id. Prepared 2027-01-01.

## The grid

Every dataset is plotted to the full **6,236-ayah grid** (Madinah mushaf,
Hafs riwayah, Kufan ayah counting; sequential IDs 1–6236 in mushaf order).
Each file has all 6,236 rows; empty text is explicit where a source reports
no occasion. Asbabun nuzul is inherently sparse — only a minority of ayat
have a reported occasion (union of the five packaged sources: 1,004 ayat, ~16%) —
so most rows are empty by design, not by omission.

Schema: `verse_key, surah, ayah, sequential_id, source_id, language, text,
has_text, range_note`. JSON files are `{metadata, rows}`; CSV files are rows only.

## Sources

### en.wahidi (existing, tafseer.id)
English *Asbab al-Nuzul* by Ali ibn Ahmad al-Wahidi (d. 468/1075), as
previously compiled and served from data.tafseer.id. 637 ayat, 85 surahs.
Same translation lineage as en.wahidi.v2 (altafsir.com). Wider ayah-range
expansion, but many texts are front-truncated by the original extraction
(missing opening verse quotation / isnad head). Retained for reference;
superseded by en.wahidi.v3.

### en.wahidi.v2 / en.wahidi.v3
English al-Wahidi via spa5k/tafsir_api, edition
`en-asbab-al-nuzul-by-al-wahidi`, sourced from altafsir.com. v2: 592 ayat,
83 surahs, clean untruncated text. **v3 (recommended)** merges v2 text with
the 45 ayat only the existing set carried (flagged "existing-only, manual
check" in `range_note`) and moves existing `[range]` prefixes into
`range_note`: 637 ayat, 85 surahs. Licence: spa5k repository is MIT; the
underlying English translation's rights are not cleared by that licence —
credit altafsir.com / the translation publisher and verify before
commercial redistribution.

### ar.wahidi
Arabic al-Wahidi, Quranpedia official data dump, book 2919, dump version
2026-12-25. 564 ayat, 82 surahs. Credit: **Quranpedia.net**
(https://quranpedia.net), dump version 2026-12-25. Quranpedia licence:
free inside apps, websites and research without attribution; republishing
as a downloadable dataset requires crediting Quranpedia.net with link and
dump version. Text preserved as in source (may contain HTML markup).

### ar.muharrar
*Al-Muharrar fi Asbab Nuzul al-Qur'an* by Khalid ibn Sulayman al-Muzaini
(2006 ed.), occasions gathered via the nine hadith books. Quranpedia dump
book 460, version 2026-12-25. 402 ayat, 58 surahs. Same Quranpedia licence
and credit as above; contemporary work — author's/publisher's rights apply.

### ar.sahih-asbab
Authenticated-occasions subset from *Sahih Asbab al-Nuzul* by Ibrahim
Muhammad al-Ali, via mostafaahmed97/asbab-al-nuzul-dataset (200 entries,
ranges expanded per-ayah). 275 ayat, 50 surahs. Repository MIT; the modern
book's text rights are not cleared by that licence. One source error
corrected: entry 96:6–20 lists a non-existent 96:20 (Al-'Alaq has 19 ayat),
dropped and flagged.

### ar.lubab
*Lubab al-Nuqul fi Asbab al-Nuzul* by Jalal al-Din al-Suyuti (d. 911/1505),
Arabic. Al-Suyuti's work deliberately adds occasions beyond al-Wahidi and
attributes each report to its hadith source. Digital text: OpenITI corpus
(0925AH), file `0911Suyuti.LubabNuqul.Shia002684-ara1`, from the
shiaonlinelibrary.com edition. Extracted 2027-01-01 by anchoring each
entry's `قوله تعالى` verse quotation to the ayah it quotes within its
surah section (Tanzil simple text used for quote matching), plus
surah-opening entries: **499 ayat, 94 surahs**, of which 155 ayat appear in
no other dataset here. **Caveat:** automated extraction from raw book text,
not a publisher's structured edition — short quotations were disambiguated
by entry order within the surah, a few sections lacking a surah heading in
this edition were assigned by unique global quote match (flagged in
`range_note`), 2 anchors and 7 surah-opening entries could not be anchored
reliably and were omitted rather than guessed, and entry boundaries follow
the next quotation anchor, so neighbouring-entry bleed is possible. Verify
before publication. Classical work, public domain in Arabic; check OpenITI
reuse terms for the digital text.

### id.kemenag_nuzul.v2
*Asbabun Nuzul: Kronologi dan Sebab Turun Wahyu Al-Qur'an*, Lajnah
Pentashihan Mushaf Al-Qur'an, Badan Litbang dan Diklat, Kementerian Agama
Republik Indonesia (editor: Dr. Muchlis M. Hanafi; 1st ed. 2015, 2nd ed.
2017). Indonesian. Extracted 2027-01-01 from the OCR full text hosted at
archive.org: 158 of the book's 196 "Sebab Nuzul" entries anchored to ayat,
covering 196 ayat across 39 surahs (the book treats ~40 surahs). Only the
"Sebab Nuzul" summary sections were extracted; Arabic text, verse
translation and footnote apparatus were excluded. **Caveat:** OCR extraction
— spelling follows the OCR (e.g. "al-Gur'an"), some Arabic-OCR fragments and
neighbouring-entry bleed may remain, and 38 entries could not be anchored
reliably and were omitted rather than guessed. Verify against the printed
book / official PDF (tashih.lpmqkemenag.id) before publication. Rights
remain with Kemenag RI; credit as above.

## Notes on method

- Range occasions are expanded to every ayah in the range, with the
  original range recorded in `range_note`.
- No text was authored by tafseer.id; all entries are reproduced from the
  sources above with the extraction defects noted.
- Classical works (al-Wahidi) are public domain in Arabic; translations and
  modern compilations carry the rights noted per source.
