import 'dart:async';

import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/web_audio_player.dart';

import '../../core/local_db.dart';

import '../../core/cdn_translation_service.dart';

import '../../core/theme.dart';
import '../../core/settings_manager.dart';
import '../../core/murajaah_service.dart';

import '../../core/bookmarks_manager.dart';

import '../../core/quran_sources.dart';

import '../../core/quran_coords.dart';
import '../../core/quran_verse_utils.dart';
import '../../core/juz_data.dart';

import '../../shared/widgets/reciter_picker_sheet.dart';
import '../../shared/widgets/juz_marker_icon.dart';

import 'widgets/quran_page_image.dart';

import 'source_picker_sheet.dart';

class MushafScreen extends ConsumerStatefulWidget {

  final int? initialPage;

  final String? initialVerseKey;

  const MushafScreen({super.key, this.initialPage, this.initialVerseKey});

  @override

  ConsumerState<MushafScreen> createState() => _MushafScreenState();

}

class _MushafScreenState extends ConsumerState<MushafScreen> {

  // Page navigation state

  late final PageController _pageController;

  late int _currentPage;

  bool _loading = false;

  List<Map<String, dynamic>> _pageVerses = [];

  List<Map<String, dynamic>>? _prefetchedPageVerses;
  int? _prefetchedPageNum;

  Map<int, String> _translations = {};

  Map<int, Map<String, String>> _surahNames = {};

  List<Map<String, dynamic>> _jumpSurahs = [];

  int _selectedJumpSurahId = 1;

  final _jumpAyahController = TextEditingController(text: '1');

  String _selectedSource = 'id.kemenag';

  String get _currentLang => ref.watch(settingsProvider).appLanguage;

  // Floating menus and panels visibility


  bool _menusVisible = true;
  bool _studyPanelOpen = true;
  Timer? _menuCollapseTimer;
  bool _studyMenuBarVisible = true;
  Timer? _studyMenuCollapseTimer;


  // Active Ayah details

  int? _selectedVerseId;

  String _selectedVerseKey = '';

  bool _isBookmarked = false;

  bool _loadingDetails = false;

  int? _playingVerseId;

  // Study Panel Settings & Navigation

  // Fix #4: Default to translation (not transliteration) — set dynamically in initState
  String _studyContentTab = 'translation';

  double _fontSize = 15.0;

  // Audio Playback State

  final WebAudioPlayer _audioPlayer = WebAudioPlayer();

  bool _isPlaying = false;

  bool _playAfterPageLoad = false;



  late StreamSubscription _playerStateSubscription;

  late StreamSubscription _playerCompleteSubscription;

  // Zoom state for Mushaf page
  final Map<int, TransformationController> _transformControllers = {};
  bool _isZoomed = false;
  String? _lastSyncedMurajaahVerseKey;

  // Last tap global position (captured onTapDown, used for pill placement)
  Offset _lastTapGlobal = Offset.zero;
  OverlayEntry? _versePillOverlay;
  bool _verseTappedThisCycle = false; // prevents outer GestureDetector from toggling menus on verse tap

  // Scrolling reference

  final Map<int, GlobalKey> _verseKeys = {};

  final ScrollController _studyPanelScrollController = ScrollController();
  // Per-page scroll controllers for fullWidth mode (one per page slot).
  final Map<int, ScrollController> _fullWidthScrollControllers = {};

  ScrollController _scrollCtrlForPage(int pageNum) =>
      _fullWidthScrollControllers.putIfAbsent(pageNum, () => ScrollController());

  /// GlobalKey on the study panel so we can measure its actual rendered height.
  final GlobalKey _studyPanelKey = GlobalKey();

  /// Draggable study panel height. User can resize by pulling the handle.
  double _studyPanelHeight = 245.0;
  static const double _kPanelMinHeight = 120.0;
  static const double _kPanelDefaultHeight = 245.0;

  /// Returns the actual rendered height of the study panel, or a safe default.
  double get _actualPanelHeight {
    final ctx = _studyPanelKey.currentContext;
    if (ctx != null) {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) return box.size.height;
    }
    return _studyPanelHeight;
  }

  // Pre-indexed: page -> list of (globalAyahId, x, y) tuples, built once from the static coords.

  // Each entry: [globalAyahId, x, y]

  late final Map<int, List<List<double>>> _coordsByPage;

  final Map<String, String> _transOptions = {

    'id.kemenag': 'Kemenag RI (ID)',

    'en.sahih': 'Sahih International (EN)',

    'en.yusufali': 'Yusuf Ali (EN)',

    'en.pickthall': 'Pickthall (EN)',

    'en.shakir': 'Shakir (EN)',

  };

  // Per-tab source selectors

  String _translitSource = 'id.kemenag_translit'; // Kemenag official romanization

  String _tafsirSource = 'en.katsir_pdf';              // Ibn Kathir EN (clean PDF)

  String _nuzulSource = 'en.wahidi';               // Al-Wahidi EN

  final Map<String, String> _translitOptions = {

    'id.kemenag_translit': 'Kemenag (ID)',

    'en.transliteration': 'International (EN)',

  };

  final Map<String, String> _tafsirOptions = {

    'en.katsir_pdf': 'Ibn Kathir (EN)',

    'id.jalalayn': 'Jalalayn (ID)',

    'en.jalalayn': 'Jalalayn (EN)',

    'ar.jalalayn': 'Jalalayn (AR)',

    'en.maududi': 'Maududi (EN)',

    'id.muntakhab': 'Muntakhab (ID)',

  };

  final Map<String, String> _nuzulOptions = {

    'en.wahidi': 'Al-Wahidi (EN)',

    'id.kemenag_nuzul': 'Kemenag RI (ID)',

  };

  @override

  void initState() {

    super.initState();

    WakelockPlus.enable().ignore();

    // Build a fast page -> coords index from the static quranCoordsData list.

    final Map<int, List<List<double>>> byPage = {};

    for (int i = 0; i < quranCoordsData.length; i += 4) {

      final page = quranCoordsData[i].toInt();

      final ayah = quranCoordsData[i + 1];

      final x    = quranCoordsData[i + 2];

      final y    = quranCoordsData[i + 3];

      byPage.putIfAbsent(page, () => []).add([ayah, x, y]);

    }

    _coordsByPage = byPage;

    // Initialise page from optional deep-link param

    _currentPage = widget.initialPage ?? 293;

    _pageController = PageController(initialPage: _currentPage - 1);

    _selectedSource = ref.read(settingsProvider).defaultTranslationSource;

    _fontSize = ref.read(settingsProvider).translationFontSize;

    // Initialise study sources based on current language

    final initLang = ref.read(settingsProvider).appLanguage;

    if (initLang == 'en') {

      _selectedSource = 'en.sahih';

      _translitSource = 'en.transliteration';

      _tafsirSource = 'en.katsir_pdf';

      _nuzulSource = 'en.wahidi';

      // Fix #4: Default study tab is translation for English too
      _studyContentTab = 'translation';

    } else {

      _selectedSource = 'id.kemenag';

      _translitSource = 'id.kemenag_translit';

      _tafsirSource = 'id.jalalayn';

      _nuzulSource = 'id.kemenag_nuzul';

      // Fix #4: Default study tab is translation
      _studyContentTab = 'translation';

    }

    _loadSurahNames();

    if (widget.initialVerseKey != null) {

      _loadFromVerseKey(widget.initialVerseKey!);

    } else {

      _loadPageData(_currentPage);

    }

    debugPrint('MushafScreen initState: _currentPage = $_currentPage');

    // Always collapse the root bottom nav bar immediately when entering the Mushaf screen.

    // Capture the notifier before the callback to avoid using ref after dispose.

    final hideNavNotifier = ref.read(hideNavBarProvider.notifier);

    WidgetsBinding.instance.addPostFrameCallback((_) {

      if (mounted) hideNavNotifier.state = true;

      final murajaah = ref.read(murajaahProvider);
      if (murajaah.sessionActive && murajaah.currentVerse != null) {
        _handleMurajaahVerseChange(
          murajaah.currentVerse!.verseKey,
          murajaah.currentVerse!.globalId,
          murajaah.currentVerse!.svgVerseId,
        );
      }

    });

    // Bind AudioPlayer Listeners

    _playerStateSubscription = _audioPlayer.onStateChange.listen((playing) {

      if (mounted) {

        setState(() {

          _isPlaying = playing;

        });

      }

    });

    _playerCompleteSubscription = _audioPlayer.onComplete.listen((_) async {

      debugPrint('onPlayerComplete: fired! playing=$_playingVerseId, verses=${_pageVerses.length}');

      if (_playingVerseId != null && _pageVerses.isNotEmpty) {

        final currentIndex = _pageVerses.indexWhere((v) => v['id'] == _playingVerseId);

        if (currentIndex != -1 && currentIndex + 1 < _pageVerses.length) {

          // Play next verse on the page

          final nextVerse = _pageVerses[currentIndex + 1];

          await _playAudioForVerse(nextVerse);

        } else {

          // Advance to the next page

          if (_currentPage < 604) {

            debugPrint('onPlayerComplete: last verse, set playAfterPageLoad=true, next page');

            _playAfterPageLoad = true;

            _nextPage();

          } else {

            // End of Quran reached

            if (mounted) {

              setState(() {

                _isPlaying = false;

                _playingVerseId = null;

              });

            }

          }

        }

      }

    });

    // Start auto collapse timer for floating menus
    _startMenuCollapseTimer();
    _startStudyMenuCollapseTimer();
  }



  @override
  void dispose() {
    debugPrint('MushafScreen dispose');
    WakelockPlus.disable().ignore();
    _menuCollapseTimer?.cancel();
    _studyMenuCollapseTimer?.cancel();
    _dismissVersePill();
    for (final c in _transformControllers.values) {
      c.dispose();
    }
    _transformControllers.clear();

    _playerStateSubscription.cancel();

    _playerCompleteSubscription.cancel();

    _audioPlayer.dispose();

    _pageController.dispose();
    _studyPanelScrollController.dispose();
    for (final sc in _fullWidthScrollControllers.values) {
      sc.dispose();
    }
    _fullWidthScrollControllers.clear();

    _jumpAyahController.dispose();

    // Restore the root bottom nav bar when leaving the Mushaf screen.

    Future.microtask(() {

      try {

        ref.read(hideNavBarProvider.notifier).state = false;

      } catch (_) {}

    });

    super.dispose();

  }

  Future<void> _loadSurahNames() async {

    try {

      final res = await Supabase.instance.client

          .from('surahs')

          .select('id, name_en, name_id, ayas')

          .order('id', ascending: true);

      final list = List<Map<String, dynamic>>.from(res);

      final namesMap = <int, Map<String, String>>{};

      for (final s in list) {

        namesMap[s['id'] as int] = {

          'name_en': s['name_en'] as String? ?? '',

          'name_id': s['name_id'] as String? ?? s['name_en'] as String? ?? '',

        };

      }

      if (mounted) {

        setState(() {

          _surahNames = namesMap;

          _jumpSurahs = list;

          // Pre-select based on current page

          if (_pageVerses.isNotEmpty) {

            _selectedJumpSurahId = _pageVerses.first['sura_id'] as int? ?? 1;

          }

        });

      }

    } catch (e) {

      debugPrint('Error loading surah names: $e');

    }

  }

  Future<void> _loadPageData(int pageNum) async {

    debugPrint('loadPageData: page=$pageNum, playAfter=$_playAfterPageLoad');

    // Try synchronous cache load to preserve browser autoplay gesture context
    final bool hasCache = (_prefetchedPageNum == pageNum && _prefetchedPageVerses != null && _prefetchedPageVerses!.isNotEmpty);
    if (hasCache) {
      final cachedVerses = List<Map<String, dynamic>>.from(_prefetchedPageVerses!);
      _prefetchedPageVerses = null;
      _prefetchedPageNum = null;
      debugPrint('loadPageData: using prefetched verses for page=$pageNum');

      if (mounted) {
        setState(() {
          _pageVerses = cachedVerses;
        });
      }

      if (_selectedVerseId == null || !cachedVerses.any((v) => v['id'] == _selectedVerseId)) {
        await _selectVerse(cachedVerses.first, fetchDetails: !_playAfterPageLoad);
      } else {
        final current = cachedVerses.firstWhere((v) => v['id'] == _selectedVerseId, orElse: () => cachedVerses.first);
        await _selectVerse(current, fetchDetails: !_playAfterPageLoad);
      }

      if (_playAfterPageLoad) {
        _playAfterPageLoad = false;
        final firstVerse = cachedVerses.first;
        debugPrint('loadPageData done (cached): auto-play first verse ID=${firstVerse['id']}');
        _playAudioForVerse(firstVerse); // Trigger synchronously without await
      }
    }

    if (mounted && !hasCache) setState(() => _loading = true);

    try {

      final versesRes = await Supabase.instance.client

          .from('verses')

          .select('id, ayah_number, verse_key, text_ar, sura_id, page_number, juz_number')

          .eq('page_number', pageNum);

      final versesList = List<Map<String, dynamic>>.from(versesRes);

      versesList.sort((a, b) {

        int suraComp = (a['sura_id'] as int).compareTo(b['sura_id'] as int);

        if (suraComp != 0) return suraComp;

        return (a['ayah_number'] as int).compareTo(b['ayah_number'] as int);

      });

      if (versesList.isNotEmpty) {

        final verseIds = versesList.map((v) => v['id'] as int).toList();

        final transRes = await Supabase.instance.client

            .from('translations')

            .select('verse_id, text')

            .eq('source_id', _selectedSource)

            .inFilter('verse_id', verseIds);

        final transMap = <int, String>{};

        for (final r in transRes) {

          transMap[r['verse_id'] as int] = r['text'] as String;

        }

        if (mounted) {

          setState(() {

            _pageVerses = versesList;

          });

        }

        await _loadPageTexts();

        // Auto-select first verse on new page if none is selected

        if (_selectedVerseId == null || !versesList.any((v) => v['id'] == _selectedVerseId)) {

          await _selectVerse(versesList.first, fetchDetails: !_playAfterPageLoad);

        } else {

          // Resync selected verse reference

          final current = versesList.firstWhere((v) => v['id'] == _selectedVerseId, orElse: () => versesList.first);

          await _selectVerse(current, fetchDetails: !_playAfterPageLoad);

        }

        debugPrint('loadPageData done: check playAfter=$_playAfterPageLoad');

        if (_playAfterPageLoad) {

          _playAfterPageLoad = false;

          final firstVerse = versesList.first;

          debugPrint('loadPageData done: auto-play first verse ID=${firstVerse['id']}');

          await _playAudioForVerse(firstVerse);

        }

        // Trigger background prefetch for next page
        if (pageNum < 604) {
          _prefetchNextPage(pageNum + 1);
        }

      } else {

        if (mounted) {

          setState(() {

            _pageVerses = [];

            _translations = {};

            _selectedVerseId = null;

          });

        }

      }

    } catch (e) {

      debugPrint('Error loading page data: $e');

    } finally {

      if (mounted) setState(() => _loading = false);

    }

  }

  Future<void> _prefetchNextPage(int nextPageNum) async {
    try {
      final versesRes = await Supabase.instance.client
          .from('verses')
          .select('id, ayah_number, verse_key, text_ar, sura_id, page_number, juz_number')
          .eq('page_number', nextPageNum);

      final versesList = List<Map<String, dynamic>>.from(versesRes);
      versesList.sort((a, b) {
        int suraComp = (a['sura_id'] as int).compareTo(b['sura_id'] as int);
        if (suraComp != 0) return suraComp;
        return (a['ayah_number'] as int).compareTo(b['ayah_number'] as int);
      });

      if (mounted) {
        _prefetchedPageVerses = versesList;
        _prefetchedPageNum = nextPageNum;
        debugPrint('prefetch: loaded page $nextPageNum (${versesList.length} verses)');
      }
    } catch (e) {
      debugPrint('Error prefetching page $nextPageNum: $e');
    }
  }

  Future<void> _loadFromVerseKey(String key) async {

    if (mounted) setState(() => _loading = true);

    try {

      final res = await Supabase.instance.client

          .from('verses')

          .select('page_number, id')

          .eq('verse_key', key)

          .maybeSingle();

      if (res != null && res['page_number'] != null) {

        final pageNum = (res['page_number'] as num).toInt();

        final vId = (res['id'] as num).toInt();

        setState(() {

          _currentPage = pageNum;

          _selectedVerseId = vId;

          _selectedVerseKey = key;

        });

        _pageController.jumpToPage(pageNum - 1);

        await _loadPageData(pageNum);

        // The study sheet starts at the top of the page unless it is scrolled
        // to the verse that was actually requested, so a deep link to 2:45
        // opened with 2:38 in the sheet and the highlight on 2:45.
        if (mounted && _selectedVerseId != null) {
          _scrollToActiveVerse(_selectedVerseId!, alignment: 0.0);
        }

      } else {

        await _loadPageData(_currentPage);

      }

    } catch (e) {

      debugPrint('Error loading from verse key: $e');

      await _loadPageData(_currentPage);

    }

  }

  Future<void> _loadPageTexts() async {

    if (_pageVerses.isEmpty) return;

    if (mounted) setState(() => _loadingDetails = true);

    try {

      final verseIds = _pageVerses.map((v) => v['id'] as int).toList();

      final Map<int, String> textsMap = {};

      if (_studyContentTab == 'transliteration') {

        final res = await Supabase.instance.client

            .from('translations')

            .select('verse_id, text')

            .eq('source_id', _translitSource)

            .inFilter('verse_id', verseIds);

        for (final r in res) {

          textsMap[r['verse_id'] as int] = r['text'] as String;

        }

      } else if (_studyContentTab == 'translation') {

        final primarySources = {
          'en.sahih',
          'id.kemenag',
          'id.indonesian',
          'en.transliteration',
          'id.kemenag_translit',
        };

        final isPrimary = primarySources.contains(_selectedSource);
        bool loadedFromSupabase = false;

        if (isPrimary) {
          try {
            final res = await Supabase.instance.client
                .from('translations')
                .select('verse_id, text')
                .eq('source_id', _selectedSource)
                .inFilter('verse_id', verseIds);

            if (res.isNotEmpty) {
              loadedFromSupabase = true;
              for (final r in res) {
                textsMap[r['verse_id'] as int] = r['text'] as String;
              }
            }
          } catch (_) {}
        }

        if (!loadedFromSupabase) {
          // 1. Try local DB first
          final localDb = LocalDatabase.instance;
          final verseKeys = _pageVerses.map((v) => (v['verse_key'] as String?) ?? '').toList();
          final localTrans = await localDb.getBatchTextData('translations', _selectedSource, verseKeys);
          for (final v in _pageVerses) {
            final vKey = v['verse_key'] as String?;
            final vId = v['id'] as int?;
            if (vKey != null && vId != null && localTrans.containsKey(vKey)) {
              textsMap[vId] = localTrans[vKey]!;
            }
          }

          // 2. Fetch missing from CDN
          final missingVerses = _pageVerses.where((v) {
            final vId = v['id'] as int?;
            return vId != null && !textsMap.containsKey(vId);
          }).toList();

          if (missingVerses.isNotEmpty) {
            try {
              final cdn = CdnTranslationService.instance;
              for (final v in missingVerses) {
                final vKey = v['verse_key'] as String?;
                final vId = v['id'] as int?;
                if (vKey != null && vId != null) {
                  final text = await cdn.getVerse(_selectedSource, vKey);
                  if (text != null) {
                    textsMap[vId] = text;
                    unawaited(localDb.saveTextData('translations', vKey, _selectedSource, text));
                  }
                }
              }
            } catch (_) {}
          }
        }

      } else if (_studyContentTab == 'tafsir') {

        final res = await Supabase.instance.client

            .from('tafsirs')

            .select('verse_id, text')

            .eq('source_id', _tafsirSource)

            .inFilter('verse_id', verseIds);

        for (final r in res) {

          textsMap[r['verse_id'] as int] = r['text'] as String;

        }

        // Some rows repeat the previous verse's passage (the Ibn Kathir EN

        // import is off by one on several verses). A repeated passage is not

        // this verse's commentary: use the CDN copy keyed by verse instead.

        final prev = await Supabase.instance.client

            .from('tafsirs')

            .select('verse_id, text')

            .eq('source_id', _tafsirSource)

            .inFilter('verse_id', verseIds.map((id) => id - 1).toList());

        final prevMap = <int, String>{

          for (final r in prev) r['verse_id'] as int: (r['text'] as String?) ?? '',

        };

        for (final v in _pageVerses) {

          final vId = v['id'] as int?;

          if (vId == null) continue;

          final own = textsMap[vId];

          if (own == null || own.isEmpty || own != prevMap[vId - 1]) continue;

          final vKey = v['verse_key'] as String? ?? '';

          final cdnTxt = await CdnTranslationService.instance.getVerse(_tafsirSource, vKey);

          if (cdnTxt != null && cdnTxt.isNotEmpty && cdnTxt != own) {

            textsMap[vId] = cdnTxt;

          }

        }

      } else if (_studyContentTab == 'nuzul') {

        final res = await Supabase.instance.client

            .from('asbabun_nuzul')

            .select('verse_id, text')

            .eq('source_id', _nuzulSource)

            .inFilter('verse_id', verseIds);

        for (final r in res) {

          textsMap[r['verse_id'] as int] = r['text'] as String;

        }

      }

      if (mounted) {

        setState(() {

          _translations = textsMap;

        });

      }

    } catch (e) {

      debugPrint('Error loading page texts: $e');

    } finally {

      if (mounted) setState(() => _loadingDetails = false);

    }

  }

  Future<void> _selectVerse(Map<String, dynamic> verse, {bool fetchDetails = true, bool autoScroll = false}) async {
    final vId = verse['id'] as int;

    final vKey = (verse['verse_key'] as String?) ?? '';

    if (vId != _selectedVerseId) {

      if (!_isPlaying) {

        _audioPlayer.stop();

      }

    }

    if (mounted) {

      setState(() {

        _selectedVerseId = vId;

        _selectedVerseKey = vKey;

        if (!_isPlaying) {

          _playingVerseId = vId;

        }

      });

    }

    if (autoScroll) _scrollToActiveVerse(vId, alignment: 0.0);

    final surahId = verse['sura_id'] as int? ?? 1;

    final ayahNum = verse['ayah_number'] as int? ?? 1;

    final s = _surahNames[surahId];

    final surahName = s != null ? (s['name_en'] ?? '') : 'Surah $surahId';

    BookmarksManager.saveLastRead(

      surahId: surahId,

      ayahNumber: ayahNum,

      surahName: surahName,

    );

    _checkBookmarkStatus();

  }

  /// Looks up the mushaf page for a verse using the SVG sequential ID (1–6236).
  int? _getPageForSvgVerseId(int svgVerseId) {
    for (int i = 0; i < quranCoordsData.length; i += 4) {
      if (quranCoordsData[i + 1].toInt() == svgVerseId) {
        return quranCoordsData[i].toInt();
      }
    }
    return null;
  }

  /// In full-width mode, scrolls the SingleChildScrollView so the active SVG
  /// verse (identified by its sequential ID) is centred in the visible area
  /// above the study panel. Uses quranCoordsData Y coordinate (SVG space
  /// 0–550) converted to pixel offset.
  void _scrollFullWidthToSvgVerse(int svgVerseId, double pageH, double panelH) {
    // Find verse Y coordinate in SVG viewBox space (0–550)
    double? verseY;
    for (int i = 0; i < quranCoordsData.length; i += 4) {
      if (quranCoordsData[i + 1].toInt() == svgVerseId) {
        verseY = quranCoordsData[i + 3]; // Y value
        break;
      }
    }
    final sc = _fullWidthScrollControllers[_currentPage];
    if (verseY == null || sc == null || !sc.hasClients) return;

    // Convert SVG Y (0–550) to pixel offset in the rendered page
    final pixelY = (verseY / 550.0) * pageH;
    // Visible height above the panel
    final visibleH = sc.position.viewportDimension;
    // Centre the verse in visible area
    final targetOffset = (pixelY - (visibleH - panelH) / 2).clamp(
      0.0,
      sc.position.maxScrollExtent,
    );
    sc.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
  }

  /// Converts a Supabase DB verse ID to the SVG sequential verse ID (1–6236)
  /// by looking up (sura_id, ayah_number) from the currently loaded page verses.
  /// Returns null if the verse is not found in _pageVerses.
  int? _svgIdForDbId(int? dbId) {
    if (dbId == null) return null;
    final verse = _pageVerses.where((v) => v['id'] == dbId).firstOrNull;
    if (verse == null) return null;
    final suraId = verse['sura_id'] as int?;
    final ayahNum = verse['ayah_number'] as int?;
    if (suraId == null || ayahNum == null) return null;
    return quranSvgVerseId(suraId, ayahNum);
  }

  /// Called from the murajaah listener in build() whenever the playing verse changes.
  /// Navigates the PageView to the correct mushaf page if needed, highlights the
  /// verse, and scrolls the study panel list to bring it into view.
  Future<void> _handleMurajaahVerseChange(
      String verseKey, int globalVerseId, int svgVerseId) async {
    if (!mounted) return;

    // Fast path: find target page from local coords using the sequential SVG verse ID (1–6236)
    int? targetPage = _getPageForSvgVerseId(svgVerseId);

    // Fallback to Supabase if not found (shouldn't happen for valid verse)
    if (targetPage == null) {
      try {
        final res = await Supabase.instance.client
            .from('verses')
            .select('page_number')
            .eq('verse_key', verseKey)
            .maybeSingle();

        if (res != null && res['page_number'] != null) {
          targetPage = (res['page_number'] as num).toInt();
        }
      } catch (e) {
        debugPrint('Fallback page lookup error: $e');
      }
    }

    if (targetPage == null) return;

    if (targetPage != _currentPage) {
      if (mounted) {
        setState(() {
          _currentPage = targetPage!;
          _selectedVerseId = globalVerseId;
          _selectedVerseKey = verseKey;
        });
      }

      if (_pageController.hasClients) {
        _pageController.jumpToPage(targetPage - 1);
      }
      await _loadPageData(targetPage);
    } else {
      if (mounted) {
        setState(() {
          _selectedVerseId = globalVerseId;
          _selectedVerseKey = verseKey;
        });
      }
    }

    if (mounted) {
      _scrollToActiveVerse(globalVerseId, alignment: 0.0);
    }
  }

  void _scrollToActiveVerse(int vId, {double alignment = 0.0}) {

    // Note: study panel open/close is controlled manually by user only.
    // Do NOT auto-open the panel when audio plays.


    final idx = _pageVerses.indexWhere((v) => v['id'] == vId);
    if (idx < 0) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_studyPanelScrollController.hasClients) return;

      // Scroll immediately and smoothly to the estimated offset
      const double approxCardHeight = 150.0;
      const double listPadding = 12.0;
      final approxOffset = (listPadding + idx * approxCardHeight).clamp(
        0.0,
        _studyPanelScrollController.position.maxScrollExtent,
      );

      _studyPanelScrollController.animateTo(
        approxOffset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      ).then((_) {
        // After reaching the estimated area, precisely align the card if rendered
        final key = _verseKeys[vId];
        if (key?.currentContext != null) {
          Scrollable.ensureVisible(
            key!.currentContext!,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            alignment: 0.0,
          );
        }
      });
    });
  }

  String _getAudioUrl(int surahId, int ayahNum, {bool useMirror = true}) {

    final reciter = ref.read(settingsProvider).selectedReciter;

    return QuranSources.buildAudioUrl(reciter, surahId, ayahNum, useMirror: useMirror);

  }

  Future<void> _playAudioForVerse(Map<String, dynamic> verse, {bool isFallback = false}) async {

    final surahId = verse['sura_id'] as int;

    final ayahNum = verse['ayah_number'] as int;

    final vId = verse['id'] as int;

    final url = _getAudioUrl(surahId, ayahNum, useMirror: !isFallback);

    debugPrint('playAudioForVerse: $surahId:$ayahNum ID=$vId url=$url (fallback=$isFallback)');

    if (mounted) {

      setState(() {

        _playingVerseId = vId;

        _selectedVerseId = vId;

        _selectedVerseKey = (verse['verse_key'] as String?) ?? '';

        _isPlaying = true;

      });

    }

    _checkBookmarkStatus();

    _scrollToActiveVerse(vId, alignment: 0.0);

    // Fix #2: Fully select the active playing verse so the study panel is in sync.
    _selectVerse(verse, fetchDetails: true, autoScroll: true);

    final s = _surahNames[surahId];

    final surahName = s != null ? (s['name_en'] ?? '') : 'Surah $surahId';

    BookmarksManager.saveLastRead(

      surahId: surahId,

      ayahNumber: ayahNum,

      surahName: surahName,

    );

    try {

      _audioPlayer.play(url);

      if (mounted) {

        setState(() {

          _isPlaying = true;

        });

      }

      // Prefetch next ayah while this one plays — eliminates gap on completion
      _prefetchNextAyah(verse);

    } catch (e) {

      debugPrint('Error playing audio on $surahId:$ayahNum: $e');

      if (!isFallback) {

        debugPrint('Attempting fallback to primary everyayah.com server...');

        await _playAudioForVerse(verse, isFallback: true);

      }

    }

  }

  /// Prefetch the next verse audio so the gap between ayahs is near-zero.
  void _prefetchNextAyah(Map<String, dynamic> currentVerse) {
    if (_pageVerses.isEmpty) return;
    final currentIndex = _pageVerses.indexWhere((v) => v['id'] == currentVerse['id']);
    if (currentIndex == -1) return;
    Map<String, dynamic>? nextVerse;
    if (currentIndex + 1 < _pageVerses.length) {
      nextVerse = _pageVerses[currentIndex + 1];
    } else if (_currentPage < 604) {
      // Can't prefetch cross-page easily — skip
      return;
    }
    if (nextVerse == null) return;
    final surahId = nextVerse['sura_id'] as int;
    final ayahNum = nextVerse['ayah_number'] as int;
    final nextUrl = _getAudioUrl(surahId, ayahNum);
    _audioPlayer.prefetch(nextUrl); // fire and forget — async internally
  }

  Future<void> _toggleAudio() async {
    // Check if Murajaah is active — if so, pause/resume Murajaah instead
    final murajaahState = ref.read(murajaahProvider);
    if (murajaahState.sessionActive) {
      if (murajaahState.isPlaying || murajaahState.isPaused) {
        if (murajaahState.isPlaying) {
          ref.read(murajaahProvider.notifier).pause();
        } else {
          ref.read(murajaahProvider.notifier).resume();
        }
        return;
      }
    }

    // Normal mushaf audio toggle
    if (_isPlaying) {

      _audioPlayer.pause();

      if (mounted) {

        setState(() {

          _isPlaying = false;

        });

      }

    } else {

      if (_playingVerseId != null && _playingVerseId == _selectedVerseId && !_audioPlayer.isPlaying && _audioPlayer.hasSource) {

        _audioPlayer.resume();

        if (mounted) {

          setState(() {

            _isPlaying = true;

          });

        }

      } else if (_selectedVerseId != null) {

        final currentVerse = _pageVerses.firstWhere((v) => v['id'] == _selectedVerseId, orElse: () => {});

        if (currentVerse.isNotEmpty) {

          await _playAudioForVerse(currentVerse);

        }

      } else if (_playingVerseId != null) {

        final currentVerse = _pageVerses.firstWhere((v) => v['id'] == _playingVerseId, orElse: () => {});

        if (currentVerse.isNotEmpty) {

          await _playAudioForVerse(currentVerse);

        }

      }

    }

  }

  void _onPageChanged(int index) {
    int pageNum = index + 1;
    debugPrint('onPageChanged: index=$index, pageNum=$pageNum, playAfter=$_playAfterPageLoad');

    // Reset zoom transform on all pages when page changes
    for (final c in _transformControllers.values) {
      c.value = Matrix4.identity();
    }

    final sc = _fullWidthScrollControllers[_currentPage];
    if (sc != null && sc.hasClients) {
      sc.jumpTo(0.0);
    }

    setState(() {
      _currentPage = pageNum;
      _isZoomed = false;
    });

    _loadPageData(pageNum);
  }

  void _nextPage() {

    if (_currentPage < 604) {

      _pageController.nextPage(

          duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);

    }

  }

  void _prevPage() {

    if (_currentPage > 1) {

      _pageController.previousPage(

          duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);

    }

  }

  void _toggleMenus() {
    final nowVisible = !_menusVisible;

    setState(() {
      _menusVisible = nowVisible;
      _studyMenuBarVisible = nowVisible;
    });

    ref.read(hideNavBarProvider.notifier).state = !nowVisible;

    if (nowVisible) {
      _startMenuCollapseTimer();
    } else {
      _menuCollapseTimer?.cancel();
      _studyMenuCollapseTimer?.cancel();
    }
  }

  void _startMenuCollapseTimer() {
    _menuCollapseTimer?.cancel();
    _studyMenuCollapseTimer?.cancel();

    _menuCollapseTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _menusVisible = false;
          _studyMenuBarVisible = false;
        });
        ref.read(hideNavBarProvider.notifier).state = true;
      }
    });
  }

  void _onUserInteraction() {
    _startMenuCollapseTimer();
    if (!_menusVisible || !_studyMenuBarVisible) {
      setState(() {
        _menusVisible = true;
        _studyMenuBarVisible = true;
      });
      ref.read(hideNavBarProvider.notifier).state = false;
    }
  }

  void _startStudyMenuCollapseTimer() {
    _startMenuCollapseTimer();
  }

  void _onStudyPanelInteraction() {
    _startMenuCollapseTimer();
    if (!_studyMenuBarVisible) {
      setState(() {
        _studyMenuBarVisible = true;
      });
    }
  }



  void _onImageTapped(double relX, double relY) {

    if (_pageVerses.isEmpty) return;

    final clickX = relX * 345.0;

    final clickY = relY * 550.0;

    final pageCoords = _coordsByPage[_currentPage];

    if (pageCoords == null || pageCoords.isEmpty) return;

    double minDistanceSq = double.infinity;

    int closestAyahId = -1;

    for (final entry in pageCoords) {

      final x = entry[1];

      final y = entry[2];

      final dx = x - clickX;

      final dy = y - clickY;

      final distSq = dx * dx + dy * dy;

      if (distSq < minDistanceSq) {

        minDistanceSq = distSq;

        closestAyahId = entry[0].toInt();

      }

    }

    if (closestAyahId != -1) {

      final match = _pageVerses.firstWhere(

        (v) => v['id'] == closestAyahId,

        orElse: () => {},

      );

      if (match.isNotEmpty) {

        _verseTappedThisCycle = true;
        _selectVerse(match);
        _showVersePill(match, _lastTapGlobal);

      }

    }

  }

  void _onVerseSelectedBySurahAyah(int surah, int ayah) {

    if (_pageVerses.isEmpty) return;

    final match = _pageVerses.firstWhere(

      (v) => (v['sura_id'] as int) == surah && (v['ayah_number'] as int) == ayah,

      orElse: () => {},

    );

    if (match.isNotEmpty) {

      _selectVerse(match);

    }

  }

  // Called on mobile (WebView) verse tap — has real screen-global position for pill
  void _onVerseTappedGlobal(int surah, int ayah, Offset globalPos) {
    if (_pageVerses.isEmpty) return;
    final match = _pageVerses.firstWhere(
      (v) => (v['sura_id'] as int) == surah && (v['ayah_number'] as int) == ayah,
      orElse: () => {},
    );
    if (match.isNotEmpty) {
      _verseTappedThisCycle = true;
      _selectVerse(match);
      _showVersePill(match, globalPos);
    }
  }

  void _dismissVersePill() {
    _versePillOverlay?.remove();
    _versePillOverlay = null;
  }

  void _showVersePill(Map<String, dynamic> verse, Offset globalPos) {
    _dismissVersePill();

    final verseKey = verse['verse_key'] as String? ?? '';
    final surahId  = verse['sura_id'] as int? ?? 1;
    final ayahNum  = verse['ayah_number'] as int? ?? 1;

    final overlay = Overlay.of(context);
    final screenSize = MediaQuery.of(context).size;

    const pillW = 220.0; // icons-only pill is narrower
    const pillH = 48.0;
    const margin = 12.0;

    double left = globalPos.dx - pillW / 2;
    left = left.clamp(margin, screenSize.width - pillW - margin);

    // Prefer below the tap so pill doesn't cover the ayah start
    double top = globalPos.dy + margin;
    if (top + pillH > screenSize.height - margin) {
      // Not enough space below — go above
      top = globalPos.dy - pillH - margin;
    }
    top = top.clamp(margin, screenSize.height - pillH - margin);

    _versePillOverlay = OverlayEntry(builder: (ctx) {
      return _MushafPill(
        left: left,
        top: top,
        verseKey: verseKey,
        isBookmarked: _isBookmarked,
        studyPanelOpen: _studyPanelOpen,
        isPlaying: _isPlaying,
        onDismiss: _dismissVersePill,
        onPlayPause: () {
          _toggleAudio();
          _dismissVersePill();
        },
        onTafsir: () {
          _dismissVersePill();
          setState(() => _studyPanelOpen = !_studyPanelOpen);
        },
        onBookmark: () async {
          final surahName = _surahNames[surahId]?['name_en'] ?? 'Surah $surahId';
          final textAr = verse['text_ar'] as String? ?? '';
          final translation = _translations[verse['id'] as int?] ?? '';
          await BookmarksManager.toggleBookmark(
            surahId: surahId,
            ayahNumber: ayahNum,
            surahName: surahName,
            verseKey: verseKey,
            textAr: textAr,
            translation: translation,
          );
          _checkBookmarkStatus();
          _dismissVersePill();
        },
        onShare: () {
          _dismissVersePill();
          _copyActiveAyah();
        },
        onMenu: () {
          _dismissVersePill();
          setState(() { _menusVisible = true; _studyMenuBarVisible = true; });
          ref.read(hideNavBarProvider.notifier).state = false;
          _startMenuCollapseTimer();
        },
      );
    });

    overlay.insert(_versePillOverlay!);
  }

  void _copyActiveAyah() {

    if (_selectedVerseId == null || _pageVerses.isEmpty) return;

    final current = _pageVerses.firstWhere(

      (v) => v['id'] == _selectedVerseId,

      orElse: () => _pageVerses.first,

    );

    final surahId = current['sura_id'];

    final ayahNum = current['ayah_number'];

    // Share link matches the full-web hash routing format.
    // Web: tafseer.id/#sura/{surahId}/verse/{ayahNum}
    const webBase = 'https://tafseer.id';
    final link = '$webBase/#sura/$surahId/verse/$ayahNum';

    final text = "${current['text_ar']}\n\n${_translations[_selectedVerseId] ?? ''}\n(${current['verse_key']})\n\n$link";

    Clipboard.setData(ClipboardData(text: text));

    final lang = ref.read(settingsProvider).appLanguage;

    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text(lang == 'en' ? 'Ayah + link copied!' : 'Ayat & tautan berhasil disalin!'),

        behavior: SnackBarBehavior.floating,

        showCloseIcon: true,

        duration: const Duration(seconds: 5),

      ),

    );

  }

  Future<void> _checkBookmarkStatus() async {
    if (_selectedVerseKey.isEmpty) {
      if (mounted) {
        setState(() {
          _isBookmarked = false;
        });
      }
      return;
    }
    final bookmarked = await BookmarksManager.isBookmarked(_selectedVerseKey);
    if (mounted) {
      setState(() {
        _isBookmarked = bookmarked;
      });
    }
  }

  Future<void> _toggleBookmarkActive() async {
    if (_selectedVerseId == null || _pageVerses.isEmpty) return;
    final current = _pageVerses.firstWhere(
      (v) => v['id'] == _selectedVerseId,
      orElse: () => _pageVerses.first,
    );
    final surahId = current['sura_id'] as int? ?? 1;
    final ayahNum = current['ayah_number'] as int? ?? 1;
    final s = _surahNames[surahId];
    final surahName = s != null ? (s['name_en'] ?? '') : 'Surah $surahId';
    final verseKey = current['verse_key'] as String? ?? '';
    final textAr = current['text_ar'] as String? ?? '';
    final translation = _translations[_selectedVerseId] ?? '';

    final added = await BookmarksManager.toggleBookmark(
      surahId: surahId,
      ayahNumber: ayahNum,
      surahName: surahName,
      verseKey: verseKey,
      textAr: textAr,
      translation: translation,
    );

    setState(() {
      _isBookmarked = added;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added
                ? (_currentLang == 'en' ? 'Added to Bookmarks' : 'Ditambahkan ke Bookmark')
                : (_currentLang == 'en' ? 'Removed from Bookmarks' : 'Dihapus dari Bookmark'),
          ),
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  void _showBookmarkOptions(BuildContext context) {
    final isEn = _currentLang == 'en';
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 16),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: Icon(
                  _isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                  color: AppTheme.primary,
                ),
                title: Text(
                  _isBookmarked 
                      ? (isEn ? 'Remove from Bookmarks' : 'Hapus dari Bookmark')
                      : (isEn ? 'Add to Bookmarks' : 'Tambah ke Bookmark'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.onSurface,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleBookmarkActive();
                },
              ),
              ListTile(
                leading: Icon(Icons.bookmark_outline, color: AppTheme.secondary),
                title: Text(
                  isEn ? 'Go to Bookmarks Page' : 'Buka Halaman Bookmark',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.onSurface,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/bookmarks');
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  // Computed max ayahs for the currently selected jump-surah

  int get _jumpMaxAyas {

    if (_jumpSurahs.isEmpty) return 7;

    final s = _jumpSurahs.firstWhere(

      (x) => x['id'] == _selectedJumpSurahId,

      orElse: () => {'ayas': 7},

    );

    return (s['ayas'] as num?)?.toInt() ?? 7;

  }

  // Navigate to Mushaf page for the selected surah:ayah

  Future<void> _jumpToVerse(int surahId, int ayahNumber) async {

    // Fetch the page number for the target verse

    final res = await Supabase.instance.client

        .from('verses')

        .select('page_number')

        .eq('sura_id', surahId)

        .eq('ayah_number', ayahNumber)

        .maybeSingle();

    if (!mounted) return;

    if (res != null && res['page_number'] != null) {

      final targetPage = (res['page_number'] as num).toInt();

      _pageController.jumpToPage(targetPage - 1);

      await _loadPageData(targetPage);

      if (!mounted) return;

      final verse = _pageVerses.firstWhere(

        (v) => v['sura_id'] == surahId && v['ayah_number'] == ayahNumber,

        orElse: () => _pageVerses.first,

      );

      await _selectVerse(verse);

    }

  }

  void _doJumpToAyah() {

    final ayah = int.tryParse(_jumpAyahController.text) ?? 1;

    final clamped = ayah.clamp(1, _jumpMaxAyas).toInt();

    _jumpToVerse(_selectedJumpSurahId, clamped);

  }

  /// Jump to the first ayah of a Juz (1-30)

  void _doJumpToJuz(int juz) {

    final data = JuzData.getJuz(juz);

    if (data == null) return;

    final (suraId, ayahNumber) = JuzData.parseStart(data['start'] as String);

    _jumpToVerse(suraId, ayahNumber);

  }

  /// Juz number of the first verse on the current mushaf page (0 = unknown)

  int get _currentJuz {

    if (_pageVerses.isEmpty) return 0;

    final suraId = _pageVerses.first['sura_id'] as int? ?? 0;

    final ayahNumber = _pageVerses.first['ayah_number'] as int? ?? 0;

    var current = 0;

    for (final j in JuzData.juzList) {

      final (js, ja) = JuzData.parseStart(j['start'] as String);

      if (js < suraId || (js == suraId && ja <= ayahNumber)) {

        current = j['juz'] as int;

      } else {

        break;

      }

    }

    return current;

  }

  // Searchable surah picker bottom sheet — same UX as Home & Surah pages

  void _showJumpSurahPicker() {

    final isEn = _currentLang == 'en';

    showModalBottomSheet(

      context: context,

      backgroundColor: AppTheme.surfaceContainerHigh,

      isScrollControlled: true,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),

      ),

      builder: (ctx) {

        String query = '';

        return StatefulBuilder(builder: (ctx2, setSheet) {

          final filtered = _jumpSurahs.where((s) {

            if (query.isEmpty) return true;

            final nameEn = (s['name_en'] ?? '').toLowerCase();

            final nameId = (s['name_id'] ?? '').toLowerCase();

            final id = '${s['id']}';

            final q = query.toLowerCase();

            return nameEn.contains(q) || nameId.contains(q) || id.contains(q);

          }).toList();

          return Container(

            height: MediaQuery.of(ctx2).size.height * 0.7,

            padding: EdgeInsets.only(

              top: 16,

              left: 16,

              right: 16,

              bottom: MediaQuery.of(ctx2).viewInsets.bottom + 16,

            ),

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.stretch,

              children: [

                Row(

                  children: [

                    Expanded(

                      child: Text(

                        isEn ? 'Select Surah' : 'Pilih Surah',

                        style: TextStyle(

                          color: AppTheme.primary,

                          fontSize: 16,

                          fontWeight: FontWeight.bold,

                        ),

                      ),

                    ),

                    IconButton(

                      icon: Icon(Icons.close, color: AppTheme.outline),

                      onPressed: () => Navigator.pop(ctx2),

                    ),

                  ],

                ),

                const SizedBox(height: 10),

                TextField(

                  autofocus: true,

                  onChanged: (v) => setSheet(() => query = v),

                  style: TextStyle(color: AppTheme.onSurface),

                  decoration: InputDecoration(

                    hintText: isEn ? 'Search by name or number...' : 'Cari surah...',

                    hintStyle: TextStyle(color: AppTheme.outline),

                    prefixIcon: Icon(Icons.search, color: AppTheme.outline),

                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

                  ),

                ),

                const SizedBox(height: 12),

                Expanded(

                  child: ListView.builder(

                    itemCount: filtered.length,

                    itemBuilder: (_, i) {

                      final s = filtered[i];

                      final name = isEn

                          ? (s['name_en'] ?? '')

                          : (s['name_id'] ?? s['name_en'] ?? '');

                      final isSelected = s['id'] == _selectedJumpSurahId;

                      return ListTile(

                        leading: Container(

                          width: 36,

                          height: 36,

                          alignment: Alignment.center,

                          decoration: BoxDecoration(

                            color: isSelected ? AppTheme.primary : AppTheme.surfaceContainer,

                            borderRadius: BorderRadius.circular(8),

                          ),

                          child: Text(

                            '${s['id']}',

                            style: TextStyle(

                              color: isSelected ? Colors.white : AppTheme.outline,

                              fontSize: 12,

                              fontWeight: FontWeight.bold,

                            ),

                          ),

                        ),

                        title: Text(

                          name,

                          style: TextStyle(

                            color: isSelected ? AppTheme.primary : AppTheme.onSurface,

                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,

                          ),

                        ),

                        subtitle: Text(

                          '${s['ayas'] ?? ''} ${isEn ? 'verses' : 'ayat'}',

                          style: TextStyle(color: AppTheme.outline, fontSize: 11),

                        ),

                        trailing: isSelected ? Icon(Icons.check, color: AppTheme.primary) : null,

                        onTap: () {

                          setState(() {

                            _selectedJumpSurahId = s['id'] as int;

                            _jumpAyahController.text = '1';

                          });

                          Navigator.pop(ctx2);

                        },

                      );

                    },

                  ),

                ),

              ],

            ),

          );

        });

      },

    );

  }

  // Jump to Ayah — bottom sheet with same UX as Home & Surah screens

  void _showJumpDialog() {

    final isEn = _currentLang == 'en';

    // Pre-select the surah of the first verse on the current page

    if (_pageVerses.isNotEmpty) {

      _selectedJumpSurahId = _pageVerses.first['sura_id'] as int? ?? _selectedJumpSurahId;

    }

    showModalBottomSheet(

      context: context,

      backgroundColor: AppTheme.surfaceContainerHigh,

      isScrollControlled: true,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),

      ),

      builder: (ctx) {

        bool juzMode = false;

        final currentJuz = _currentJuz;

        return StatefulBuilder(builder: (ctx2, setSheet) {

          Widget modeChip({

            required String label,

            required Widget icon,

            required bool active,

            required VoidCallback onTap,

          }) {

            final color = active ? AppTheme.primary : AppTheme.outline;

            return Expanded(

              child: GestureDetector(

                onTap: onTap,

                behavior: HitTestBehavior.opaque,

                child: Container(

                  padding: const EdgeInsets.symmetric(vertical: 10),

                  decoration: BoxDecoration(

                    color: active

                        ? AppTheme.primary.withValues(alpha: 0.15)

                        : AppTheme.surfaceContainer,

                    borderRadius: BorderRadius.circular(10),

                    border: Border.all(

                      color: active

                          ? AppTheme.primary

                          : AppTheme.outlineVariant.withValues(alpha: 0.5),

                    ),

                  ),

                  child: Row(

                    mainAxisAlignment: MainAxisAlignment.center,

                    children: [

                      IconTheme.merge(
                        data: IconThemeData(color: color, size: 16),
                        child: icon,
                      ),

                      const SizedBox(width: 6),

                      Text(

                        label,

                        style: TextStyle(

                          fontSize: 11,

                          fontWeight: FontWeight.bold,

                          letterSpacing: 0.5,

                          color: color,

                        ),

                      ),

                    ],

                  ),

                ),

              ),

            );

          }

          Widget juzGrid() {

            return GridView.builder(

              shrinkWrap: true,

              padding: EdgeInsets.zero,

              physics: const NeverScrollableScrollPhysics(),

              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(

                crossAxisCount: 6,

                mainAxisSpacing: 8,

                crossAxisSpacing: 8,

                childAspectRatio: 1.0,

              ),

              itemCount: JuzData.juzList.length,

              itemBuilder: (c, i) {

                final data = JuzData.juzList[i];

                final juz = data['juz'] as int;

                final isCurrent = juz == currentJuz;

                final start = data['start'] as String;

                return InkWell(

                  borderRadius: BorderRadius.circular(10),

                  onTap: () {

                    Navigator.pop(ctx2);

                    _doJumpToJuz(juz);

                  },

                  child: Container(

                    decoration: BoxDecoration(

                      color: isCurrent

                          ? AppTheme.primary.withValues(alpha: 0.18)

                          : AppTheme.surfaceContainer,

                      borderRadius: BorderRadius.circular(10),

                      border: Border.all(

                        color: isCurrent

                            ? AppTheme.primary

                            : AppTheme.outlineVariant.withValues(alpha: 0.5),

                      ),

                    ),

                    child: Column(

                      mainAxisAlignment: MainAxisAlignment.center,

                      children: [

                        Text(

                          JuzData.toArabic(juz),

                          style: TextStyle(

                            fontSize: 15,

                            fontWeight: FontWeight.bold,

                            color: isCurrent ? AppTheme.primary : AppTheme.onSurface,

                          ),

                        ),

                        Text(

                          JuzData.toArabic(start),

                          style: TextStyle(

                            fontSize: 8,

                            color: AppTheme.outline,

                          ),

                        ),

                      ],

                    ),

                  ),

                );

              },

            );

          }

          return Padding(

            padding: EdgeInsets.only(

              top: 20,

              left: 20,

              right: 20,

              bottom: MediaQuery.of(ctx2).viewInsets.bottom + 24,

            ),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              crossAxisAlignment: CrossAxisAlignment.stretch,

              children: [

                // Header

                Row(

                  crossAxisAlignment: CrossAxisAlignment.center,

                  children: [

                    const Padding(

                      padding: EdgeInsets.only(right: 12),

                      child: JuzMarkerIcon(height: 64, label: '\u062c\u0632\u0621'),

                    ),

                    Expanded(

                      child: Text(

                        isEn ? 'Jump to Surah / Juz' : 'Lompat ke Surah / Juz',

                        style: TextStyle(

                          color: AppTheme.primary,

                          fontSize: 16,

                          fontWeight: FontWeight.bold,

                        ),

                      ),

                    ),

                    IconButton(

                      icon: Icon(Icons.close, color: AppTheme.outline),

                      onPressed: () => Navigator.pop(ctx2),

                    ),

                  ],

                ),

                const SizedBox(height: 16),

                // Mode toggle: Surah / Juz

                Row(

                  children: [

                    modeChip(

                      label: 'SURAH',

                      icon: const Icon(Icons.menu_book, size: 16),

                      active: !juzMode,

                      onTap: () => setSheet(() => juzMode = false),

                    ),

                    const SizedBox(width: 8),

                    modeChip(

                      label: 'JUZ',

                      icon: const JuzMarkerIcon(height: 17, label: null),

                      active: juzMode,

                      onTap: () => setSheet(() => juzMode = true),

                    ),

                  ],

                ),

                const SizedBox(height: 14),

                if (juzMode)

                  juzGrid()

                else

                // Surah selector + Ayah input + Go button (same layout as Home)

                Row(

                  crossAxisAlignment: CrossAxisAlignment.end,

                  children: [

                    // Surah selector

                    Expanded(

                      flex: 3,

                      child: Column(

                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [

                          Text(

                            isEn ? 'SURAH' : 'SURAH',

                            style: TextStyle(

                              color: AppTheme.outline,

                              fontSize: 9,

                              fontWeight: FontWeight.bold,

                              letterSpacing: 1.0,

                            ),

                          ),

                          const SizedBox(height: 6),

                          InkWell(

                            onTap: _showJumpSurahPicker,

                            borderRadius: BorderRadius.circular(14),

                            child: Container(

                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),

                              decoration: BoxDecoration(

                                color: AppTheme.surfaceContainer,

                                borderRadius: BorderRadius.circular(14),

                                border: Border.all(color: AppTheme.outlineVariant.withValues(alpha: 0.5)),

                              ),

                              child: Row(

                                children: [

                                  Expanded(

                                    child: Builder(builder: (_) {

                                      final s = _jumpSurahs.isNotEmpty

                                          ? _jumpSurahs.firstWhere(

                                              (x) => x['id'] == _selectedJumpSurahId,

                                              orElse: () => _jumpSurahs.first,

                                            )

                                          : null;

                                      final name = s == null

                                          ? ''

                                          : isEn

                                              ? '${s['id']}. ${s['name_en'] ?? ''}'

                                              : '${s['id']}. ${s['name_id'] ?? s['name_en'] ?? ''}';

                                      return Text(

                                        name,

                                        style: TextStyle(color: AppTheme.onSurface, fontSize: 14),

                                        overflow: TextOverflow.ellipsis,

                                      );

                                    }),

                                  ),

                                  Icon(Icons.search, color: AppTheme.outline, size: 18),

                                ],

                              ),

                            ),

                          ),

                        ],

                      ),

                    ),

                    const SizedBox(width: 12),

                    // Ayah number input

                    Expanded(

                      flex: 2,

                      child: Column(

                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [

                          Text(

                            isEn ? 'AYAH (1-$_jumpMaxAyas)' : 'AYAT (1-$_jumpMaxAyas)',

                            style: TextStyle(

                              color: AppTheme.outline,

                              fontSize: 9,

                              fontWeight: FontWeight.bold,

                              letterSpacing: 1.0,

                            ),

                          ),

                          const SizedBox(height: 6),

                          TextField(

                            controller: _jumpAyahController,

                            keyboardType: TextInputType.number,

                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],

                            style: TextStyle(color: AppTheme.onSurface),

                            onSubmitted: (_) {

                              Navigator.pop(ctx2);

                              _doJumpToAyah();

                            },

                            onChanged: (val) {

                              if (val.isNotEmpty) {

                                final num = int.tryParse(val);

                                if (num != null) {

                                  if (num > _jumpMaxAyas) {

                                    _jumpAyahController.text = _jumpMaxAyas.toString();

                                    _jumpAyahController.selection = TextSelection.fromPosition(

                                      TextPosition(offset: _jumpAyahController.text.length),

                                    );

                                  } else if (num < 1) {

                                    _jumpAyahController.text = '1';

                                    _jumpAyahController.selection = TextSelection.fromPosition(

                                      TextPosition(offset: _jumpAyahController.text.length),

                                    );

                                  }

                                }

                              }

                              setSheet(() {});

                            },

                            decoration: const InputDecoration(

                              hintText: '1',

                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),

                            ),

                          ),

                        ],

                      ),

                    ),

                    const SizedBox(width: 12),

                    // Go button

                    ElevatedButton(

                      onPressed: () {

                        Navigator.pop(ctx2);

                        _doJumpToAyah();

                      },

                      style: ElevatedButton.styleFrom(

                        backgroundColor: AppTheme.primaryContainer,

                        foregroundColor: AppTheme.onPrimary,

                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),

                        shape: RoundedRectangleBorder(

                          borderRadius: BorderRadius.circular(14),

                        ),

                      ),

                      child: Row(

                        mainAxisSize: MainAxisSize.min,

                        children: [

                          Text(isEn ? 'GO' : 'BUKA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),

                          const SizedBox(width: 4),

                          Icon(Icons.arrow_forward, size: 14),

                        ],

                      ),

                    ),

                  ],

                ),

                const SizedBox(height: 8),

              ],

            ),

          );

        });

      },

    );

  }

  String _getSurahName() {

    if (_pageVerses.isEmpty || _surahNames.isEmpty) return '';

    final first = _pageVerses.first;

    final surahId = first['sura_id'] as int? ?? 1;

    final s = _surahNames[surahId];

    if (s == null) return 'Surah $surahId';

    return _currentLang == 'en'

        ? (s['name_en'] ?? '')

        : (s['name_id'] ?? s['name_en'] ?? '');

  }

  @override

  Widget build(BuildContext context) {

    // Auto-navigate to correct page and scroll study panel when Murajaah audio plays
    final murajaahState = ref.watch(murajaahProvider);
    if (murajaahState.sessionActive && murajaahState.isPlaying && murajaahState.currentVerse != null) {
      final verse = murajaahState.currentVerse!;
      if (_lastSyncedMurajaahVerseKey != verse.verseKey) {
        _lastSyncedMurajaahVerseKey = verse.verseKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _handleMurajaahVerseChange(verse.verseKey, verse.globalId, verse.svgVerseId);
          }
        });
      }
    } else if (!murajaahState.sessionActive) {
      _lastSyncedMurajaahVerseKey = null;
    }


    final mediaQuery = MediaQuery.of(context);
    final isMobileLandscape = mediaQuery.orientation == Orientation.landscape && mediaQuery.size.shortestSide < 600;
    // Study panel is independent of top menus — it only follows _studyPanelOpen
    final showStudyPanel = _studyPanelOpen && !isMobileLandscape;


    final activeTabTitle = {

      'translation': _currentLang == 'en' ? 'Translation' : 'Terjemahan',

      'transliteration': _currentLang == 'en' ? 'Transliteration' : 'Transliterasi',

      'tafsir': 'Tafsir',

      'nuzul': 'Asbabun Nuzul',

    }[_studyContentTab]!;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // If there is a page on GoRouter's stack, pop it normally.
        // Otherwise go back to the surahs list rather than exiting the app.
        final router = GoRouter.of(context);
        if (router.canPop()) {
          router.pop();
        } else {
          context.go('/surahs');
        }
      },
      child: Scaffold(

      backgroundColor: AppTheme.background,

      body: Stack(

        children: [

          // ──── Background / Swipe View ──────────────────────────────────────────────────────────────────────────────────

          // ── Full-screen cream background so no dark gap shows above/below page card ──
          Positioned.fill(
            child: Container(color: const Color(0xFFFBF9F1)),
          ),

          // ── Background / Swipe View ─────────────────────────────────────────────────

          GestureDetector(

            onTap: () {
              if (_verseTappedThisCycle) {
                _verseTappedThisCycle = false;
                return; // verse tap handled — don't toggle menus
              }
              _dismissVersePill();
              _toggleMenus();
            },

            onTapDown: (details) {
              _lastTapGlobal = details.globalPosition;
            },

            behavior: HitTestBehavior.translucent,

            child: Stack(

              children: [

                ScrollConfiguration(

                  behavior: MouseDragScrollBehavior(),

                  // RTL: Arabic reads right-to-left; page 1 is rightmost

                  child: PageView.builder(

                    controller: _pageController,

                    reverse: true,

                    // Disable horizontal swipe only when user has zoomed in.
                    physics: _isZoomed
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),

                    itemCount: 604,

                    onPageChanged: _onPageChanged,

                    itemBuilder: (context, index) {

                      int pageNum = index + 1;
                      final fullWidth = ref.watch(settingsProvider).mushafFullWidth;
                      const aspectRatio = 345.0 / 550.0;

                      final screenW = mediaQuery.size.width;
                      final screenH = mediaQuery.size.height;
                      // System safe-area only — the only truly stable inset.
                      // Used for the stationary path so nothing dynamic can shift the page.
                      final safeBottom = mediaQuery.padding.bottom;
                      // navBarOffset removed — menus are floating overlays, page must never resize for them
                      const navBarOffset = 0.0;

                      final bottomInset = showStudyPanel
                          ? _actualPanelHeight
                          : (20.0 + safeBottom);
                      // topInset fixed at 0 — top toolbar floats over page, never pushes it
                      const topInset = 0.0;
                      final availViewportH = screenH - topInset - bottomInset;

                      // ── Page size computed against raw screen — no component heights subtracted.
                      //    The top menu bar and study bar are floating overlays; they must not
                      //    influence whether the page "fits" or how large it is rendered.
                      double pageW, pageH;
                      if (fullWidth) {
                        pageW = screenW > 650.0 ? 650.0 : screenW;
                        pageH = pageW / aspectRatio;
                      } else {
                        // Fit-to-raw-screen: height-first if it fits, otherwise width-first.
                        if (screenH.isFinite && screenH * aspectRatio <= screenW) {
                          pageH = screenH;
                          pageW = screenH * aspectRatio;
                        } else {
                          pageW = screenW.isFinite ? screenW : 400;
                          pageH = pageW / aspectRatio;
                        }
                      }

                      // Fits if the page is no taller than the raw screen AND study is closed.
                      // This check uses only fixed dimensions so it never flips due to
                      // dynamic component heights (study menu bar auto-hide, etc.).
                      final fitsVertically = !showStudyPanel && pageH <= screenH;

                      final murajaahState = ref.watch(murajaahProvider);
                      final isMurajaahActive = murajaahState.sessionActive && murajaahState.isPlaying;
                      final murajaahVerse = murajaahState.currentVerse;

                      final effectivePlayingVerseId = isMurajaahActive
                          ? murajaahVerse?.svgVerseId
                          : (_isPlaying ? _svgIdForDbId(_playingVerseId) : null);

                      final effectiveSelectedVerseId = isMurajaahActive
                          ? (murajaahVerse?.svgVerseId ?? _svgIdForDbId(_selectedVerseId))
                          : _svgIdForDbId(_selectedVerseId);

                      final panelHeightPx = showStudyPanel
                          ? (_actualPanelHeight + navBarOffset)
                          : 0.0;

                      final activeSvgId = effectivePlayingVerseId ?? effectiveSelectedVerseId;
                      // Landscape: a tapped verse is already visible, so only follow
                      // audio playback. Re-centering on tap shifted the page.
                      final followActiveVerse = !isMobileLandscape || effectivePlayingVerseId != null;
                      if (fullWidth && activeSvgId != null && followActiveVerse) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _scrollFullWidthToSvgVerse(activeSvgId, pageH, panelHeightPx);
                        });
                      }

                      final pageImage = buildQuranPageImage(
                        context,
                        pageNum,
                        onTap: _onUserInteraction,
                        onTapWithPosition: _onImageTapped,
                        onVerseTapped: _onVerseSelectedBySurahAyah,
                        onVerseTappedGlobal: _onVerseTappedGlobal,
                        selectedVerseId: effectiveSelectedVerseId,
                        playingVerseId: effectivePlayingVerseId,
                        fullWidth: fullWidth,
                        viewportWidth: pageW,
                        panelHeight: panelHeightPx,
                      );

                      // Page card is always exactly the SVG's natural height.
                      // The full-screen cream Positioned.fill behind the PageView
                      // handles any uncovered area so no dark gap appears.
                      final pageDecorationBox = Container(
                        width: pageW,
                        height: pageH,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFBF9F1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            )
                          ],
                        ),
                        child: pageImage,
                      );

                      // ── STATIONARY PATH: page fits in raw screen, study closed.
                      //    Use OverflowBox with exact screen dimensions to override any
                      //    parent constraints or layout rebuild shifts. This guarantees
                      //    the Quran page remains 100% stationary at the screen center.
                      if (fitsVertically) {
                        if (fullWidth) {
                          return OverflowBox(
                            minWidth: screenW,
                            maxWidth: screenW,
                            minHeight: screenH,
                            maxHeight: screenH,
                            alignment: Alignment.center,
                            child: Center(
                              child: SingleChildScrollView(
                                controller: _scrollCtrlForPage(pageNum),
                                physics: const NeverScrollableScrollPhysics(),
                                child: pageDecorationBox,
                              ),
                            ),
                          );
                        } else {
                          final controller = _transformControllers.putIfAbsent(
                            pageNum,
                            () => TransformationController()
                              ..addListener(() {
                                if (pageNum == _currentPage) {
                                  final zoomed = _transformControllers[pageNum]!.value.getMaxScaleOnAxis() > 1.01;
                                  if (zoomed != _isZoomed && mounted) {
                                    setState(() => _isZoomed = zoomed);
                                  }
                                }
                              }),
                          );
                          return OverflowBox(
                            minWidth: screenW,
                            maxWidth: screenW,
                            minHeight: screenH,
                            maxHeight: screenH,
                            alignment: Alignment.center,
                            child: InteractiveViewer(
                              key: ValueKey('iv_fit_$pageNum'),
                              transformationController: controller,
                              maxScale: 4.0,
                              minScale: 1.0,
                              panEnabled: true,
                              scaleEnabled: true,
                              child: Center(child: pageDecorationBox),
                            ),
                          );
                        }
                      }

                      // ── SCROLL PATH: page is taller than visible area (small screen
                      //    or study panel open). Top-align the page and pad by the exact
                      //    bottomInset so the page fills flush to the study panel.
                      return Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: 0.0,
                            bottom: bottomInset,
                          ),
                          child: fullWidth
                              ? SizedBox(
                                  width: pageW,
                                  child: SingleChildScrollView(
                                    controller: _scrollCtrlForPage(pageNum),
                                    physics: const ClampingScrollPhysics(),
                                    scrollDirection: Axis.vertical,
                                    child: pageDecorationBox,
                                  ),
                                )
                              : Builder(builder: (ctx) {
                                  final controller = _transformControllers.putIfAbsent(
                                    pageNum,
                                    () => TransformationController()
                                      ..addListener(() {
                                        if (pageNum == _currentPage) {
                                          final zoomed = _transformControllers[pageNum]!.value.getMaxScaleOnAxis() > 1.01;
                                          if (zoomed != _isZoomed && mounted) {
                                            setState(() => _isZoomed = zoomed);
                                          }
                                        }
                                      }),
                                  );
                                  return InteractiveViewer(
                                    key: ValueKey('iv_fit_$pageNum'),
                                    transformationController: controller,
                                    maxScale: 4.0,
                                    minScale: 1.0,
                                    panEnabled: true,
                                    scaleEnabled: true,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: pageDecorationBox,
                                    ),
                                  );
                                }),
                        ),
                      );


                    },



                ),

              ),

                // Swipe Arrow Indicators (for Desktop/Web preview)

                // RTL: left arrow = forward (next page), right arrow = back (prev page)

                PositionChangedArrowButton(

                  alignment: Alignment.centerLeft,

                  icon: Icons.chevron_left,

                  onTap: _nextPage,

                  visible: _currentPage < 604 && _menusVisible,

                ),

                PositionChangedArrowButton(

                  alignment: Alignment.centerRight,

                  icon: Icons.chevron_right,

                  onTap: _prevPage,

                  visible: _currentPage > 1 && _menusVisible,

                ),

              ],

            ),

          ),

          // ──── Slide-Down Top Menu ────────────────────────────────────────────────────────────────────────────────────────────

          AnimatedPositioned(

            duration: const Duration(milliseconds: 300),

            curve: Curves.easeInOut,

            top: _menusVisible ? 0 : -110,

            left: 0,

            right: 0,

            child: ClipRRect(

              child: BackdropFilter(

                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),

                child: Container(

                  height: 96,

                  padding: const EdgeInsets.only(top: 32, left: 16, right: 16),

                  decoration: BoxDecoration(

                    color: AppTheme.background.withValues(alpha: 0.85),

                    border: Border(

                      bottom: BorderSide(color: AppTheme.outlineVariant, width: 0.5),

                    ),

                  ),

                  child: Row(

                    children: [

                      // Active Ayah Name Label

                      Expanded(

                        child: Column(

                          crossAxisAlignment: CrossAxisAlignment.start,

                          mainAxisAlignment: MainAxisAlignment.center,

                          children: [

                            Text(

                              _selectedVerseKey,

                              style: TextStyle(

                                color: AppTheme.primary,

                                fontSize: 16,

                                fontWeight: FontWeight.bold,

                              ),

                            ),

                            const SizedBox(height: 2),

                            Text(

                              '${_getSurahName()} • ${(_currentLang == 'en' ? 'Page $_currentPage' : 'Halaman $_currentPage')}',

                              style: TextStyle(

                                color: AppTheme.outline,

                                fontSize: 11,

                              ),

                            ),

                          ],

                        ),

                      ),

                      // ── Compact controls: 3 primary + overflow ───────────
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 1. Play / Pause — handles both Murajaah and normal playback
                          Consumer(
                            builder: (context, ref, _) {
                              final mState = ref.watch(murajaahProvider);
                              final isMurajaahPlaying =
                                  mState.sessionActive && mState.isPlaying;
                              final showPause = isMurajaahPlaying || _isPlaying;
                              return IconButton(
                                icon: Icon(
                                  showPause
                                      ? Icons.pause_circle
                                      : Icons.play_circle,
                                  color: isMurajaahPlaying
                                      ? AppTheme.secondary
                                      : AppTheme.primary,
                                  size: 28,
                                ),
                                tooltip: isMurajaahPlaying
                                    ? 'Pause Murajaah'
                                    : (showPause ? 'Pause' : 'Play'),
                                onPressed: _toggleAudio,
                              );
                            },
                          ),

                          // 2. Bookmark
                          IconButton(
                            icon: Icon(
                              _isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                              color: _isBookmarked ? Colors.amber : AppTheme.primary,
                            ),
                            tooltip: _currentLang == 'en' ? 'Bookmark' : 'Bookmark',
                            onPressed: () => _showBookmarkOptions(context),
                          ),

                          // 3. Study panel toggle
                          IconButton(
                            icon: Icon(
                              _studyPanelOpen
                                  ? Icons.chrome_reader_mode
                                  : Icons.chrome_reader_mode_outlined,
                              color: _studyPanelOpen ? AppTheme.primary : AppTheme.outline,
                            ),
                            tooltip: _studyPanelOpen ? 'Close panel' : 'Open study panel',
                            onPressed: () => setState(() => _studyPanelOpen = !_studyPanelOpen),
                          ),

                          // 4. Overflow — secondary actions
                          PopupMenuButton<String>(
                            icon: Icon(Icons.more_vert, color: AppTheme.primary),
                            tooltip: _currentLang == 'en' ? 'More' : 'Lainnya',
                            color: AppTheme.surfaceContainerHigh,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            onSelected: (value) async {
                              switch (value) {
                                case 'lang_en':
                                  ref.read(settingsProvider.notifier).setAppLanguage('en');
                                  setState(() {
                                    _selectedSource = 'en.sahih';
                                    _translitSource = 'en.transliteration';
                                    _tafsirSource   = 'en.katsir_pdf';
                                    _nuzulSource    = 'en.wahidi';
                                  });
                                  _loadPageTexts();
                                  break;
                                case 'lang_id':
                                  ref.read(settingsProvider.notifier).setAppLanguage('id');
                                  setState(() {
                                    _selectedSource = 'id.kemenag';
                                    _translitSource = 'id.kemenag_translit';
                                    _tafsirSource   = 'id.jalalayn';
                                    _nuzulSource    = 'id.kemenag_nuzul';
                                  });
                                  _loadPageTexts();
                                  break;
                                case 'reciter':
                                  _showReciterPicker();
                                  break;
                                case 'info':
                                  if (_selectedVerseId != null && _pageVerses.isNotEmpty) {
                                    final current = _pageVerses.firstWhere(
                                      (v) => v['id'] == _selectedVerseId,
                                      orElse: () => _pageVerses.first,
                                    );
                                    final sId  = current['sura_id'];
                                    final aNum = current['ayah_number'];
                                    if (sId == null || aNum == null) return;
                                    _menuCollapseTimer?.cancel();
                                    _studyMenuCollapseTimer?.cancel();
                                    ref.read(hideNavBarProvider.notifier).state = false;
                                    // ── same URL-building script as search result cards ──
                                    final base = '/surahs/$sId/ayahs/$aNum';
                                    final p = <String, String>{};
                                    if (_studyContentTab == 'tafsir') {
                                      p['tab'] = '1';
                                      if (_tafsirSource.isNotEmpty) p['tafsir'] = _tafsirSource;
                                    } else if (_studyContentTab == 'nuzul') {
                                      p['tab'] = '2';
                                    } else {
                                      p['tab'] = '0';
                                    }
                                    final url = p.isEmpty ? base
                                        : '$base?${p.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
                                    context.go(url);
                                    if (mounted) {
                                      ref.read(hideNavBarProvider.notifier).state = true;
                                    }
                                  }
                                  break;
                                case 'jump':
                                  _showJumpDialog();
                                  break;
                                case 'share':
                                  _copyActiveAyah();
                                  break;
                                case 'murajaah':
                                  context.go('/murajaah');
                                  break;
                                case 'settings':
                                  context.push('/settings');
                                  break;
                              }
                            },
                            itemBuilder: (ctx) {
                              final isEn = _currentLang == 'en';
                              return [
                                // Language header
                                PopupMenuItem<String>(
                                  enabled: false,
                                  height: 28,
                                  child: Text(
                                    isEn ? 'LANGUAGE' : 'BAHASA',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AppTheme.outline,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                                PopupMenuItem<String>(
                                  value: 'lang_en',
                                  child: Row(children: [
                                    Icon(Icons.language, size: 18,
                                        color: _currentLang == 'en' ? AppTheme.primary : AppTheme.outline),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text('English', style: TextStyle(
                                      fontSize: 13,
                                      color: _currentLang == 'en' ? AppTheme.primary : AppTheme.onSurface,
                                      fontWeight: _currentLang == 'en' ? FontWeight.bold : FontWeight.normal,
                                    ))),
                                    if (_currentLang == 'en')
                                      Icon(Icons.check, size: 14, color: AppTheme.primary),
                                  ]),
                                ),
                                PopupMenuItem<String>(
                                  value: 'lang_id',
                                  child: Row(children: [
                                    Icon(Icons.language, size: 18,
                                        color: _currentLang == 'id' ? AppTheme.primary : AppTheme.outline),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text('Indonesia', style: TextStyle(
                                      fontSize: 13,
                                      color: _currentLang == 'id' ? AppTheme.primary : AppTheme.onSurface,
                                      fontWeight: _currentLang == 'id' ? FontWeight.bold : FontWeight.normal,
                                    ))),
                                    if (_currentLang == 'id')
                                      Icon(Icons.check, size: 14, color: AppTheme.primary),
                                  ]),
                                ),
                                const PopupMenuDivider(),
                                PopupMenuItem<String>(
                                  value: 'reciter',
                                  child: Row(children: [
                                    Icon(Icons.record_voice_over, size: 18, color: AppTheme.primary),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Select Reciter' : 'Pilih Qori',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                                PopupMenuItem<String>(
                                  value: 'info',
                                  child: Row(children: [
                                    Icon(Icons.info_outline, size: 18, color: AppTheme.primary),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Ayah Detail' : 'Detail Ayat',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                                PopupMenuItem<String>(
                                  value: 'murajaah',
                                  child: Row(children: [
                                    const Icon(Icons.headphones_rounded, size: 18, color: Color(0xFF4CAF50)),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Murajaah' : 'Murājaah',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                                PopupMenuItem<String>(
                                  value: 'jump',
                                  child: Row(children: [
                                    Icon(Icons.explore_outlined, size: 18, color: AppTheme.primary),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Jump to Surah / Juz' : 'Loncat ke Surah / Juz',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                                PopupMenuItem<String>(
                                  value: 'share',
                                  child: Row(children: [
                                    Icon(Icons.share, size: 18, color: AppTheme.primary),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Copy & Share' : 'Salin & Bagikan',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                                const PopupMenuDivider(),
                                PopupMenuItem<String>(
                                  value: 'settings',
                                  child: Row(children: [
                                    Icon(Icons.settings_outlined, size: 18, color: AppTheme.outline),
                                    const SizedBox(width: 10),
                                    Text(isEn ? 'Settings' : 'Pengaturan',
                                        style: const TextStyle(fontSize: 13)),
                                  ]),
                                ),
                              ];
                            },
                          ),
                        ],
                      ),

                    ],

                  ),

                ),

              ),

            ),

          ),

          // ──── Slide-Up Study Panel (Bottom) ──────────────────────────────────────────────────────────────────────


          AnimatedPositioned(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            bottom: showStudyPanel ? 0 : -320,
            left: 0,
            right: 0,
            child: GestureDetector(
              // Drag the handle to resize the panel
              onVerticalDragUpdate: (details) {
                final screenH = MediaQuery.of(context).size.height;
                setState(() {
                  _studyPanelHeight = (_studyPanelHeight - details.delta.dy)
                      .clamp(_kPanelMinHeight, screenH * 0.70);
                });
              },
              onVerticalDragEnd: (_) {
                // Snap to default if close to it (within 30px)
                if ((_studyPanelHeight - _kPanelDefaultHeight).abs() < 30) {
                  setState(() => _studyPanelHeight = _kPanelDefaultHeight);
                }
              },
              child: SizedBox(
                height: _studyPanelHeight,
                child: Container(
                  key: _studyPanelKey,
                  height: _studyPanelHeight,


              decoration: BoxDecoration(

                color: AppTheme.surfaceContainer.withValues(alpha: 0.95),

                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),

                boxShadow: [

                  BoxShadow(

                    color: Colors.black.withValues(alpha: 0.12),

                    blurRadius: 10,

                  )

                ],

              ),

              child: Column(

                children: [

                  // ── Drag handle pill ──────────────────────────────────────────
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.outlineVariant.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  // Tab Navigation & Action Bar
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                    height: _studyMenuBarVisible ? 50.0 : 0.0,
                    clipBehavior: Clip.antiAlias,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(
                        color: _studyMenuBarVisible ? AppTheme.outlineVariant : Colors.transparent,
                        width: 0.5,
                      )),
                    ),


                    child: Row(

                      children: [

                        // Tab selector — compact dropdown
                        _buildStudyTabDropdown(),

                        const Spacer(),

                        // Source selector button for active tab


                        IconButton(
                          icon: Icon(Icons.swap_horiz, size: 18, color: AppTheme.primary),
                          tooltip: _currentLang == 'en' ? 'Switch source' : 'Ganti sumber',
                          onPressed: () {
                            _onStudyPanelInteraction();
                            _showSourcePicker();
                          },
                        ),


                        // Adjust font size button


                        IconButton(
                          icon: Icon(Icons.format_size, size: 18, color: AppTheme.primary),
                          onPressed: () {
                            _onStudyPanelInteraction();
                            showModalBottomSheet(


                              context: context,

                              backgroundColor: AppTheme.surfaceContainerHigh,

                              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),

                              builder: (context) {

                                return StatefulBuilder(

                                  builder: (context, setSheetState) {

                                    return Container(

                                      padding: const EdgeInsets.all(20),

                                      child: Column(

                                        mainAxisSize: MainAxisSize.min,

                                        children: [

                                          Text(

                                            _currentLang == 'en' ? 'Font Size' : 'Ukuran Font',

                                            style: TextStyle(fontWeight: FontWeight.bold),

                                          ),

                                          Slider(

                                            value: _fontSize,

                                            min: 12,

                                            max: 28,

                                            activeColor: AppTheme.primary,

                                            onChanged: (val) {

                                              setSheetState(() => _fontSize = val);

                                              setState(() => _fontSize = val);

                                            },

                                          ),

                                        ],

                                      ),

                                    );

                                  },

                                );

                              },

                            );

                          },

                        ),

                        // Close panel button

                        IconButton(

                          icon: Icon(Icons.close, size: 18, color: AppTheme.outline),

                          onPressed: () => setState(() => _studyPanelOpen = false),

                        ),

                      ],

                    ),

                  ),

                  // List of page verses showing translation details dynamically


                  Expanded(
                    child: _loading
                        ? Center(child: CircularProgressIndicator(color: AppTheme.primary))
                        : Listener(
                            onPointerDown: (_) {
                              _onUserInteraction();
                              _onStudyPanelInteraction();
                            },
                            child: ListView.builder(


                              controller: _studyPanelScrollController,

                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

                            itemCount: _pageVerses.length,

                            itemBuilder: (context, index) {

                              final v = _pageVerses[index];

                              final vId = v['id'] as int;

                              final isSelected = vId == _selectedVerseId;

                              final murajaahState = ref.watch(murajaahProvider);
                              final isMurajaahPlaying = murajaahState.sessionActive &&
                                  murajaahState.isPlaying &&
                                  murajaahState.currentVerse?.verseKey == v['verse_key'];
                              final isPlaying = (vId == _playingVerseId && _isPlaying) || isMurajaahPlaying;

                              final key = _verseKeys.putIfAbsent(vId, () => GlobalKey());

                              final content = _translations[vId] ?? '';

                              final arabicText = v['text_ar'] as String? ?? '';

                              // Color priority: playing > selected > neutral

                              final Color bgColor = isPlaying

                                  ? AppTheme.secondary.withValues(alpha: 0.10)

                                  : isSelected

                                      ? AppTheme.primary.withValues(alpha: 0.08)

                                      : AppTheme.surfaceContainerLow;

                              final Color borderColor = isPlaying

                                  ? AppTheme.secondary

                                  : isSelected

                                      ? AppTheme.primary

                                      : AppTheme.outlineVariant.withValues(alpha: 0.3);

                              final double borderWidth = (isSelected || isPlaying) ? 1.5 : 1.0;

                              return Container(

                                key: key,

                                margin: const EdgeInsets.only(bottom: 8),

                                decoration: BoxDecoration(

                                  color: bgColor,

                                  borderRadius: BorderRadius.circular(12),

                                  border: Border.all(color: borderColor, width: borderWidth),

                                ),

                                child: InkWell(

                                  borderRadius: BorderRadius.circular(12),

                                  onTap: () => _selectVerse(v),

                                  child: Padding(

                                    padding: const EdgeInsets.all(12),

                                    child: Column(

                                      crossAxisAlignment: CrossAxisAlignment.stretch,

                                      children: [

                                        // Header row: verse key badge + status label + detail link

                                        Row(

                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                                          children: [

                                            // Left: verse key + detail link

                                            Row(

                                              mainAxisSize: MainAxisSize.min,

                                              children: [

                                                Container(

                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),

                                                  decoration: BoxDecoration(

                                                    color: AppTheme.surfaceContainerHigh,

                                                    borderRadius: BorderRadius.circular(6),

                                                  ),

                                                  child: Text(

                                                    v['verse_key'] ?? '',

                                                    style: TextStyle(color: AppTheme.outline, fontSize: 10, fontWeight: FontWeight.bold),

                                                  ),

                                                ),

                                                const SizedBox(width: 8),

                                                // ──── Detail page link ────────────────────────────────────────────────

                                                InkWell(

                                                  onTap: () async {

                                                    final sId = v['sura_id'] as int;

                                                    final aNum = v['ayah_number'] as int;

                                                    // Cancel timers so they can't re-hide nav bar
                                                    _menuCollapseTimer?.cancel();
                                                    _studyMenuCollapseTimer?.cancel();
                                                    ref.read(hideNavBarProvider.notifier).state = false;

                                                    // ── same URL-building script as search result cards ──
                                                    final base = '/surahs/$sId/ayahs/$aNum';
                                                    final p = <String, String>{};
                                                    if (_studyContentTab == 'tafsir') {
                                                      p['tab'] = '1';
                                                      if (_tafsirSource.isNotEmpty) p['tafsir'] = _tafsirSource;
                                                    } else if (_studyContentTab == 'nuzul') {
                                                      p['tab'] = '2';
                                                    } else {
                                                      p['tab'] = '0';
                                                    }
                                                    final url = p.isEmpty ? base
                                                        : '$base?${p.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

                                                    if (mounted) {
                                                      context.go(url);
                                                      ref.read(hideNavBarProvider.notifier).state = true;
                                                    }

                                                  },

                                                  borderRadius: BorderRadius.circular(4),

                                                  child: Padding(

                                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),

                                                    child: Row(

                                                      mainAxisSize: MainAxisSize.min,

                                                      children: [

                                                        Text(

                                                          _currentLang == 'en' ? 'Details' : 'Detail',

                                                          style: TextStyle(

                                                            color: AppTheme.primary,

                                                            fontSize: 10,

                                                            fontWeight: FontWeight.w600,

                                                          ),

                                                        ),

                                                        const SizedBox(width: 2),

                                                        Icon(Icons.open_in_new, color: AppTheme.primary, size: 10),

                                                      ],

                                                    ),

                                                  ),

                                                ),

                                              ],

                                            ),

                                            // Right: playback / tab status

                                            Row(

                                              mainAxisSize: MainAxisSize.min,

                                              children: [

                                                if (isPlaying)

                                                  Padding(

                                                    padding: EdgeInsets.only(right: 4),

                                                    child: Icon(Icons.volume_up, color: AppTheme.secondary, size: 14),

                                                  ),

                                                if (isPlaying)

                                                  Text(

                                                    'PLAYING',

                                                    style: TextStyle(

                                                      color: AppTheme.secondary,

                                                      fontSize: 9,

                                                      fontWeight: FontWeight.bold,

                                                    ),

                                                  )

                                                else if (isSelected)

                                                  Text(

                                                    activeTabTitle.toUpperCase(),

                                                    style: TextStyle(

                                                      color: AppTheme.primary,

                                                      fontSize: 9,

                                                      fontWeight: FontWeight.bold,

                                                    ),

                                                  ),

                                              ],

                                            ),

                                          ],

                                        ),

                                        // Arabic text of the ayah (always visible)

                                        const SizedBox(height: 8),

                                        // Translation / Transliteration / Tafsir / Nuzul content

                                        _loadingDetails && isSelected

                                            ? Align(

                                                alignment: Alignment.centerLeft,

                                                child: SizedBox(

                                                  width: 16,

                                                  height: 16,

                                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),

                                                ),

                                              )

                                            : content.isNotEmpty

                                                ? AppTheme.buildFormattedText(

                                                    content,

                                                    TextStyle(

                                                      color: AppTheme.onSurface,

                                                      fontSize: _fontSize,

                                                      height: 1.6,

                                                    ),

                                                  )

                                                : const SizedBox.shrink(),

                                      ],

                                    ),

                                  ),

                                ),

                              );

                            },

                          ),

                        ),

                    ),

                ],

              ),

            ),

          ),

        ),

      ),

        ],


      ),

    ), // Scaffold
    ); // PopScope

  }

  // ──── Study-panel tab: compact pop-up menu ────────────────────────────────────────────────────────────────────
  Widget _buildStudyTabDropdown() {
    final tabLabels = {
      'transliteration': _currentLang == 'en' ? 'Transliteration' : 'Transliterasi',
      'translation'    : _currentLang == 'en' ? 'Translation'     : 'Terjemahan',
      'tafsir'         : 'Tafsir',
      'nuzul'          : 'Asbabun Nuzul',
    };
    final activeLabel = tabLabels[_studyContentTab] ?? _studyContentTab;

    return PopupMenuButton<String>(
      tooltip: _currentLang == 'en' ? 'Study mode' : 'Mode kajian',
      color: AppTheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (tab) async {
        _onStudyPanelInteraction();
        setState(() => _studyContentTab = tab);
        await _loadPageTexts();
      },
      itemBuilder: (_) => tabLabels.entries.map((e) {
        final isActive = e.key == _studyContentTab;
        return PopupMenuItem<String>(
          value: e.key,
          child: Row(
            children: [
              Icon(
                isActive ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 16,
                color: isActive ? AppTheme.primary : AppTheme.outline,
              ),
              const SizedBox(width: 8),
              Text(
                e.value,
                style: TextStyle(
                  color: isActive ? AppTheme.primary : AppTheme.onSurface,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        );
      }).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              activeLabel,
              style: TextStyle(
                color: AppTheme.primary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 18, color: AppTheme.primary),
          ],
        ),
      ),
    );
  }

  void _showSourcePicker() {

    Map<String, QuranSource> allOpts = {};

    String currentSrc = '';

    String title = '';

    if (_studyContentTab == 'transliteration') {

      allOpts = {

        'id.kemenag_translit': const QuranSource(id: 'id.kemenag_translit', name: 'Kemenag RI (ID)', language: 'ID'),

        'en.transliteration': const QuranSource(id: 'en.transliteration', name: 'International (EN)', language: 'EN'),

      };

      currentSrc = _translitSource;

      title = _currentLang == 'en' ? 'Select Transliteration' : 'Pilih Transliterasi';

    } else if (_studyContentTab == 'translation') {

      allOpts = QuranSources.translations;

      currentSrc = _selectedSource;

      title = _currentLang == 'en' ? 'Select Translation' : 'Pilih Terjemahan';

    } else if (_studyContentTab == 'tafsir') {

      allOpts = QuranSources.tafsirs;

      currentSrc = _tafsirSource;

      title = _currentLang == 'en' ? 'Select Tafsir' : 'Pilih Tafsir';

    } else if (_studyContentTab == 'nuzul') {

      allOpts = QuranSources.asbabunNuzul;

      currentSrc = _nuzulSource;

      title = _currentLang == 'en' ? 'Select Asbabun Nuzul' : 'Pilih Asbabun Nuzul';

    }

    if (allOpts.isEmpty) return;

    showModalBottomSheet(

      context: context,

      backgroundColor: AppTheme.surfaceContainerHigh,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),

      ),

      isScrollControlled: true,

      builder: (context) {

        return SourcePickerSheet(

          title: title,

          sources: allOpts,

          currentSource: currentSrc,

          onSelected: (newSrc) async {

            setState(() {

              if (_studyContentTab == 'transliteration') {

                _translitSource = newSrc;

              } else if (_studyContentTab == 'translation') {

                _selectedSource = newSrc;

              } else if (_studyContentTab == 'tafsir') {

                _tafsirSource = newSrc;

              } else if (_studyContentTab == 'nuzul') {

                _nuzulSource = newSrc;

              }

            });

            await _loadPageTexts();

          },

        );

      },

    );

  }

  void _showReciterPicker() {

    final settings = ref.read(settingsProvider);

    showModalBottomSheet(

      context: context,

      backgroundColor: AppTheme.surfaceContainerHigh,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),

      ),

      isScrollControlled: true,

      builder: (ctx) {

        return ReciterPickerSheet(

          currentReciter: settings.selectedReciter,

          currentLang: settings.appLanguage,

          onSelected: (newReciter) async {

            final wasPlaying = _isPlaying;

            if (wasPlaying) _audioPlayer.stop();

            await ref.read(settingsProvider.notifier).setSelectedReciter(newReciter);

            if (mounted) {

              setState(() {

                if (wasPlaying) _isPlaying = false;

                _playingVerseId = null;

              });

            }

            if (wasPlaying && _selectedVerseId != null) {

              final verse = _pageVerses.firstWhere(

                (v) => v['id'] == _selectedVerseId,

                orElse: () => {},

              );

              if (verse.isNotEmpty) await _playAudioForVerse(verse);

            }

          },

        );

      },

    );

  }

}

class PositionChangedArrowButton extends StatelessWidget {

  final Alignment alignment;

  final IconData icon;

  final VoidCallback onTap;

  final bool visible;

  const PositionChangedArrowButton({

    super.key,

    required this.alignment,

    required this.icon,

    required this.onTap,

    required this.visible,

  });

  @override

  Widget build(BuildContext context) {

    if (!visible) return const SizedBox.shrink();

    return Align(

      alignment: alignment,

      child: Padding(

        padding: const EdgeInsets.symmetric(horizontal: 8),

        child: CircleAvatar(

          radius: 22,

          backgroundColor: AppTheme.surfaceContainer.withValues(alpha: 0.8),

          child: IconButton(

            icon: Icon(icon, color: AppTheme.primary, size: 24),

            onPressed: onTap,

          ),

        ),

      ),

    );

  }

}

class MouseDragScrollBehavior extends MaterialScrollBehavior {

  @override

  Set<PointerDeviceKind> get dragDevices => {

        PointerDeviceKind.touch,

        PointerDeviceKind.mouse,

        PointerDeviceKind.trackpad,

      };

}

// ── Mushaf floating action pill ──────────────────────────────────────────────
class _MushafPill extends StatefulWidget {
  final double left;
  final double top;
  final String verseKey;
  final bool isBookmarked;
  final bool studyPanelOpen;
  final bool isPlaying;
  final VoidCallback onDismiss;
  final VoidCallback onPlayPause;
  final VoidCallback onTafsir;
  final Future<void> Function() onBookmark;
  final VoidCallback onShare;
  final VoidCallback onMenu;

  const _MushafPill({
    required this.left,
    required this.top,
    required this.verseKey,
    required this.isBookmarked,
    required this.studyPanelOpen,
    required this.isPlaying,
    required this.onDismiss,
    required this.onPlayPause,
    required this.onTafsir,
    required this.onBookmark,
    required this.onShare,
    required this.onMenu,
  });

  @override
  State<_MushafPill> createState() => _MushafPillState();
}

class _MushafPillState extends State<_MushafPill>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _opacity;
  late Animation<Offset> _slide;
  late bool _bookmarked;
  Timer? _autoDismiss;

  @override
  void initState() {
    super.initState();
    _bookmarked = widget.isBookmarked;
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 180));
    _opacity = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide   = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _ctrl.forward();
    // auto-dismiss after 4 s of no interaction
    _autoDismiss = Timer(const Duration(seconds: 3), widget.onDismiss);
  }

  void _cancelAutoDismiss() {
    _autoDismiss?.cancel();
    _autoDismiss = null;
  }

  @override
  void dispose() {
    _autoDismiss?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top:  widget.top,
      child: FadeTransition(
        opacity: _opacity,
        child: SlideTransition(
          position: _slide,
          child: GestureDetector(
            // any interaction cancels the auto-dismiss timer
            onTapDown: (_) => _cancelAutoDismiss(),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.60),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black45,
                          blurRadius: 12,
                          offset: Offset(0, 4)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _PillIcon(
                        icon: widget.isPlaying ? Icons.pause : Icons.play_arrow,
                        tooltip: widget.isPlaying ? 'Pause' : 'Play',
                        onTap: () { _cancelAutoDismiss(); widget.onPlayPause(); },
                      ),
                      _PillSep(),
                      _PillIcon(
                        icon: widget.studyPanelOpen
                            ? Icons.chrome_reader_mode
                            : Icons.chrome_reader_mode_outlined,
                        active: widget.studyPanelOpen,
                        activeColor: AppTheme.primary,
                        tooltip: widget.studyPanelOpen ? 'Close panel' : 'Open study panel',
                        onTap: () { _cancelAutoDismiss(); widget.onTafsir(); },
                      ),
                      _PillSep(),
                      _PillIcon(
                        icon: _bookmarked ? Icons.bookmark : Icons.bookmark_border,
                        active: _bookmarked,
                        activeColor: Colors.amber,
                        tooltip: _bookmarked ? 'Remove bookmark' : 'Bookmark',
                        onTap: () {
                          _cancelAutoDismiss();
                          setState(() => _bookmarked = !_bookmarked);
                          widget.onBookmark();
                        },
                      ),
                      _PillSep(),
                      _PillIcon(
                        icon: Icons.share,
                        tooltip: 'Share',
                        onTap: () { _cancelAutoDismiss(); widget.onShare(); },
                      ),
                      _PillSep(),
                      _PillIcon(
                        icon: Icons.more_vert,
                        tooltip: 'Menu',
                        onTap: () { _cancelAutoDismiss(); widget.onMenu(); },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PillIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color activeColor;

  const _PillIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.activeColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Icon(
            icon,
            size: 22,
            color: active ? activeColor : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _PillSep extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 20, color: Colors.white24);
}
// ─────────────────────────────────────────────────────────────────────────────



