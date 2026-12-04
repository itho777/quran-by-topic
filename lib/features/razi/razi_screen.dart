import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/razi_service.dart';
import '../../core/settings_manager.dart';
import '../../core/theme.dart';
import '../../features/ayah_detail/ayah_detail_screen.dart';
import '../../features/topic/topic_detail_screen.dart';
import '../../data/prepared_answers.dart';
import '../../data/razi_starter_questions.dart';
import 'razi_link_target.dart';

/// Razi in the tafseer.id app — the same widget the website embeds
/// (`razi-chat.js` → `https://razi.hadeeth.id/api/chat`), rebuilt in this app's
/// theme. Copied from the hadeeth.id mobile chat page: one session per screen,
/// a retry on a dropped connection, and an error bubble that says what happened
/// instead of leaving a spinner.
class RaziScreen extends ConsumerStatefulWidget {
  const RaziScreen({super.key});

  @override
  ConsumerState<RaziScreen> createState() => _RaziScreenState();
}

/// Resolve in-app citation targets on the Razi ROOT navigator. The typed route
/// is translated to its production detail widget before displaying above chat.
class _RaziRoutedPage extends ConsumerWidget {
  const _RaziRoutedPage({required this.route});

  final String route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = Uri.parse(route);
    final segments = uri.pathSegments;
    if (segments.length == 4 && segments[0] == 'surahs' && segments[2] == 'ayahs') {
      final surah = int.parse(segments[1]);
      final ayah = int.parse(segments[3]);
      final page = AyahDetailScreen(surahId: surah, ayahNumber: ayah);
      final override = SurahDetailRoute.debugBuilder;
      if (override != null) return override(route, page);
      return page;
    }
    if (segments.length == 2 && segments[0] == 'topics') {
      final page = TopicDetailScreen(tagId: segments[1]);
      final override = SurahDetailRoute.debugBuilder;
      if (override != null) return override(route, page);
      return page;
    }
    return const Scaffold(body: Center(child: Text('Razi link route is unsupported.')));
  }
}

/// Test hook for substituting network-bound detail screens during route tests.
class SurahDetailRoute {
  static Widget Function(String route, Widget page)? debugBuilder;
}

class _RaziMessage {
  _RaziMessage({required this.text, required this.fromUser});

  final String text;
  final bool fromUser;
}

class _RaziScreenState extends ConsumerState<RaziScreen> {
  final List<_RaziMessage> _messages = [];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final RaziService _razi = RaziService();
  bool _sending = false;

  /// Seconds spent waiting on the backend. razi.hadeeth.id answers in 25-40 s
  /// (measured), so a silent spinner reads as "stuck"; the counter and the slow
  /// note below make the wait legible.
  int _elapsed = 0;
  Timer? _ticker;

  void _startTicker() {
    _ticker?.cancel();
    _elapsed = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _elapsed++);
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  Map<String, PreparedAnswer> _preparedAnswers = const {};
  List<String> _visibleStarters = const [];
  final Random _starterRandom = Random();
  static const int _starterCount = kRaziStarterWindow;

  static const _startersId = raziStarterQuestionsId;

  static const _startersEn = raziStarterQuestionsEn;

  @override
  void initState() {
    super.initState();
    _loadPreparedAnswers();
  }

  Future<void> _loadPreparedAnswers() async {
    try {
      final loaded = await loadPreparedAnswers(
        rootBundle.loadString('assets/data/razi_seeds.json'),
      );
      if (mounted) setState(() => _preparedAnswers = loaded);
    } catch (e, st) {
      debugPrint('[RaziSeeds] failed to load prepared answers: $e\n$st');
    }
  }

  @override
  void dispose() {
    _stopTicker();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _lang => ref.read(settingsProvider).appLanguage == 'en' ? 'en' : 'id';

  bool get _isEn => _lang == 'en';

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _sending) return;
    final lang = _lang;
    final prepared = preset == null ? null : _preparedAnswers['$lang|$text'];
    if (prepared != null) {
      setState(() {
        _messages.add(_RaziMessage(text: text, fromUser: true));
        _messages.add(_RaziMessage(text: prepared.reply, fromUser: false));
      });
      _input.clear();
      _scrollToEnd();
      return;
    }
    setState(() {
      _messages.add(_RaziMessage(text: text, fromUser: true));
      _sending = true;
    });
    _startTicker();
    _input.clear();
    _scrollToEnd();
    try {
      final reply = await _razi.ask(text, lang: lang);
      if (!mounted) return;
      setState(() {
        _messages.add(_RaziMessage(text: reply, fromUser: false));
        _sending = false;
      });
    } catch (e) {
      if (!mounted) return;
      final detail = e is RaziException ? e.detail : e.toString();
      final headline = lang == 'id'
          ? 'Maaf, Razi tidak dapat dihubungi sekarang.'
          : 'Razi could not be reached right now.';
      setState(() {
        _messages.add(_RaziMessage(
          text: '$headline\n\n$detail',
          fromUser: false,
        ));
        _sending = false;
      });
    }
    _stopTicker();
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  void _newChat() {
    _razi.reset();
    setState(() => _messages.clear());
  }

  @override
  Widget build(BuildContext context) {
    final isEn = _isEn;
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(isEn),
            Expanded(
              child: _messages.isEmpty
                  ? _intro(isEn)
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i >= _messages.length) return _typingBubble(isEn);
                        return _bubble(_messages[i]);
                      },
                    ),
            ),
            _composer(isEn),
          ],
        ),
      ),
    );
  }

  Widget _header(bool isEn) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainer,
        border: Border(
          bottom: BorderSide(color: AppTheme.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back, color: AppTheme.onSurface),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/');
              }
            },
          ),
          const CircleAvatar(
            radius: 18,
            backgroundImage: AssetImage('assets/images/razi_avatar.jpg'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Razi',
                  style: TextStyle(
                    color: AppTheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isEn ? 'AI Assistant for Qur\'an Study' : 'Asisten AI untuk Studi Al-Qur\'an',
                  style: TextStyle(color: AppTheme.outline, fontSize: 10.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isEn ? 'New chat' : 'Obrolan baru',
            icon: Icon(Icons.restart_alt, color: AppTheme.outline),
            onPressed: _messages.isEmpty ? null : _newChat,
          ),
        ],
      ),
    );
  }

  Widget _intro(bool isEn) {
    final allStarters = isEn ? _startersEn : _startersId;
    final starters = _visibleStarters.isNotEmpty
        ? _visibleStarters
        : rotatePreparedQuestions(allStarters, count: _starterCount, random: _starterRandom);
    if (_visibleStarters.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _visibleStarters.isEmpty) {
          setState(() => _visibleStarters = starters);
        }
      });
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      children: [
        Center(
          child: Column(
            children: [
              const CircleAvatar(
                radius: 34,
                backgroundImage: AssetImage('assets/images/razi_avatar.jpg'),
              ),
              const SizedBox(height: 14),
              Text(
                isEn ? 'Ask Razi' : 'Tanya Razi',
                style: TextStyle(
                  color: AppTheme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'Questions about the Qur\'an, its tafsir and its context.'
                    : 'Pertanyaan tentang Al-Qur\'an, tafsir, dan konteksnya.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.outline, fontSize: 12.5, height: 1.4),
              ),
            ],
          ),
        ),
        for (final q in starters)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: () => _send(q),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 14, color: AppTheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        q,
                        style: TextStyle(color: AppTheme.onSurface, fontSize: 13, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() {
              _visibleStarters = rotatePreparedQuestions(
                allStarters,
                count: _starterCount,
                previous: _visibleStarters,
                random: _starterRandom,
              );
            }),
            icon: Icon(Icons.refresh_rounded, size: 14, color: AppTheme.primary),
            label: Text(isEn ? 'More questions' : 'Pertanyaan lain',
                style: TextStyle(color: AppTheme.primary, fontSize: 12)),
          ),
        ),
      ],
    );
  }

  Widget _bubble(_RaziMessage m) {
    final fromUser = m.fromUser;
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: fromUser ? AppTheme.primaryContainer : AppTheme.surfaceContainerHigh,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(fromUser ? 14 : 4),
            bottomRight: Radius.circular(fromUser ? 4 : 14),
          ),
        ),
        child: fromUser
            ? SelectableText(
                m.text,
                style: TextStyle(
                  color: AppTheme.onPrimaryContainer,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              )
            : MarkdownBody(
                data: m.text,
                selectable: true,
                onTapLink: (text, href, title) {
                  if (href != null) openLink(href);
                },
                styleSheet: MarkdownStyleSheet(
                  p: TextStyle(color: AppTheme.onSurface, fontSize: 13.5, height: 1.5),
                  a: TextStyle(
                    color: AppTheme.primary,
                    fontSize: 13.5,
                    height: 1.5,
                    decoration: TextDecoration.underline,
                  ),
                  strong: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
      ),
    );
  }

  @visibleForTesting
  Future<void> openLink(String url) async {
    final target = parseRaziLink(url);
    if (target == null) {
      debugPrint('[RaziLink] invalid URL: $url');
      return;
    }

    switch (target) {
      case RaziAyahTarget(:final route):
        debugPrint('[RaziLink] ayah $url -> $route');
        if (!mounted) return;
        // Navigator.push, not GoRouter.push: Razi is on the ROOT navigator and
        // detail routes live under the shell, so GoRouter.push re-evaluates the
        // whole location and rendered a second blank shell on device. A plain
        // push lands the detail page above the chat; back returns to Razi.
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => _RaziRoutedPage(route: route)),
        );
      case RaziTopicTarget(:final route):
        debugPrint('[RaziLink] topic $url -> $route');
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => _RaziRoutedPage(route: route)),
        );
      case RaziExternalTarget(:final uri):
        debugPrint('[RaziLink] external hadith link: $url');
        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_isEn ? 'Could not open $url' : 'Tidak bisa membuka $url'),
          ));
        }
      case RaziUnsupportedTarget(:final reason):
        debugPrint('[RaziLink] unsupported link ($reason): $url');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_isEn
                ? 'Link not supported in the app yet: $url'
                : 'Tautan belum didukung di aplikasi: $url'),
            duration: const Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
          ));
        }
    }
  }

  Widget _typingBubble(bool isEn) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppTheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: AppTheme.primary),
                ),
                const SizedBox(width: 8),
                Text(
                  isEn
                      ? 'Razi is thinking... ${_elapsed}s'
                      : 'Razi sedang berpikir... ${_elapsed}s',
                  style: TextStyle(color: AppTheme.outline, fontSize: 12),
                ),
              ],
            ),
            if (_elapsed >= 8) ...[
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'Usually 25-40 s. Answers arrive all at once, not word by word.'
                    : 'Biasanya 25-40 detik. Jawaban datang sekaligus, bukan kata per kata.',
                style: TextStyle(color: AppTheme.outline.withValues(alpha: 0.8), fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer(bool isEn) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainer,
        border: Border(
          top: BorderSide(color: AppTheme.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    style: TextStyle(color: AppTheme.onSurface, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: isEn ? 'Ask about a verse or a topic...' : 'Tanya tentang ayat atau topik...',
                      hintStyle: TextStyle(color: AppTheme.outline, fontSize: 13),
                      filled: true,
                      fillColor: AppTheme.surfaceContainerHigh,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(),
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.onPrimary,
                    disabledBackgroundColor: AppTheme.surfaceContainerHigh,
                  ),
                  icon: const Icon(Icons.send, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isEn
                  ? 'Razi is an AI. Verify citations against the verses and tafsir.'
                  : 'Razi adalah AI. Periksa kutipan terhadap ayat dan tafsir.',
              style: TextStyle(color: AppTheme.outline, fontSize: 9.5),
            ),
          ],
        ),
      ),
    );
  }
}
