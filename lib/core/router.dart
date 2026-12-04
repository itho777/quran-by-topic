import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/home/home_screen.dart';
import '../features/search/search_screen.dart';
import '../features/surah_list/surah_list_screen.dart';
import '../features/surah_detail/surah_detail_screen.dart';
import '../features/ayah_detail/ayah_detail_screen.dart';
import '../features/mushaf/mushaf_screen.dart';
import '../features/topic/topic_screen.dart';
import '../features/topic/topic_detail_screen.dart';
import '../features/bookmarks/bookmarks_screen.dart';
import '../features/more/more_screen.dart';
import '../features/razi/razi_screen.dart';
import '../features/auth/auth_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/library/library_screen.dart';
import '../features/admin/admin_dashboard_screen.dart';
import '../features/admin/admin_verses_screen.dart';
import '../features/admin/admin_screens.dart';
import '../features/admin/admin_cms_screen.dart';
import '../features/admin/admin_login_screen.dart';
import '../features/qibla/qibla_screen.dart';
import '../features/qibla/qibla_ar_screen.dart';
import '../features/qibla/prayer_settings_screen.dart';
import '../features/murajaah/murajaah_screen.dart';
import 'auth_provider.dart';
import 'theme.dart';
import 'shell_scaffold.dart';

// Re-build the router whenever auth state changes
final _routerRefreshStream = StreamProvider<void>((ref) {
  return Supabase.instance.client.auth.onAuthStateChange.map((_) {});
});

/// Root navigator. Razi's chat is a full-screen route OUTSIDE the tab shell, so
/// an in-app citation tap must push the detail page with `Navigator.push`
/// (the pattern the device-proven hadeeth.id app uses) — not `context.push`,
/// which targets the shell navigator and renders a second, blank shell.
///
/// Do NOT "fix" a blank detail page by giving ShellRoute children
/// `parentNavigatorKey: _rootNavigatorKey`: go_router asserts a child's key must
/// be null or the shell's own navigator, and release builds strip that assert.
/// Build 127 shipped exactly that invalid tree — every `go()`/`push()` inside
/// the shell (Surahs tab, surah card, Razi citation) died silently while
/// external url_launcher links kept working.
final _rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  // Rebuild router on auth state changes
  final refreshListenable = _RouterRefreshNotifier(ref);

  return GoRouter(
    initialLocation: '/',
    navigatorKey: _rootNavigatorKey,
    refreshListenable: refreshListenable,
    // An unmatched route must never render as a blank page under the shell —
    // deep-linked citation URLs from Razi depend on this staying visible.
    errorPageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: _RouteErrorScreen(location: state.uri.toString()),
    ),
    redirect: (context, state) {
      // ── Widget deeplink: intercept tafseer://verse/:surahNo/:ayahNo ────────
      // GoRouter may receive the full URI string (not just path) when Android
      // launches the app via a custom-scheme intent (tafseer://...).
      final location = state.uri.toString();
      if (location.startsWith('tafseer://')) {
        final uri = Uri.tryParse(location);
        if (uri != null) {
          // For tafseer://verse/18/10: host is 'verse', path is '/18/10'
          // pathSegments are ['18', '10']. Filter out any empty or 'verse' segment.
          final parts = uri.pathSegments.where((s) => s.isNotEmpty && s != 'verse').toList();
          if (parts.length >= 2) {
            return '/surahs/${parts[0]}/ayahs/${parts[1]}';
          } else if (parts.length == 1) {
            return '/surahs/${parts[0]}';
          }
        }
      }

      final user = Supabase.instance.client.auth.currentUser;
      final path = state.uri.path;

      // Admin guard — must be signed in AND have admin role
      if (path.startsWith('/admin') && !path.startsWith('/admin-login')) {
        if (user == null) return '/admin-login';
        // Role check — isAdminProvider reads from profile cache
        final isAdmin = ref.read(isAdminProvider);
        if (!isAdmin) return '/admin-login';
      }

      // If already logged in and visiting /login, let auth_screen.dart handle it
      // (it shows logged-in state instead of redirecting here)

      return null;
    },
    routes: [
      // ── Widget deeplink: tafseer://verse/:surahNo/:ayahNo ─────────────────
      GoRoute(
        path: '/verse/:surahNo/:ayahNo',
        redirect: (context, state) {
          final surahNo = state.pathParameters['surahNo'] ?? '1';
          final ayahNo = state.pathParameters['ayahNo'] ?? '1';
          return '/surahs/$surahNo/ayahs/$ayahNo';
        },
      ),
      // ── Razi: full-screen chat, outside the tab shell ─────────────────────
      GoRoute(
        path: '/razi',
        builder: (context, state) => const RaziScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => ShellScaffold(child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: HomeScreen()),
          ),
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) {
              final query = state.uri.queryParameters['q'] ?? '';
              return NoTransitionPage(child: SearchScreen(initialQuery: query));
            },
          ),
          GoRoute(
            path: '/surahs',
            name: 'surahs',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: SurahListScreen()),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) {
                  final id = int.parse(state.pathParameters['id']!);
                  final autoplay = state.uri.queryParameters['autoplay'] == '1';
                  final ayahStr = state.uri.queryParameters['ayah'];
                  final initialAyah = ayahStr != null ? int.tryParse(ayahStr) : null;
                  return SurahDetailScreen(
                    surahId: id,
                    autoplay: autoplay,
                    initialAyah: initialAyah,
                  );
                },
                routes: [
                  GoRoute(
                    path: 'ayahs/:ayahNum',
                    builder: (context, state) {
                      final id = int.parse(state.pathParameters['id']!);
                      final ayahNum = int.parse(state.pathParameters['ayahNum']!);
                      final tafsir = state.uri.queryParameters['tafsir'];
                      final tabStr = state.uri.queryParameters['tab'];
                      final tab = tabStr != null ? int.tryParse(tabStr) : null;
                      return AyahDetailScreen(
                        surahId: id,
                        ayahNumber: ayahNum,
                        initialTafsir: tafsir,
                        initialTab: tab,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/mushaf',
            pageBuilder: (context, state) {
              final pageStr = state.uri.queryParameters['page'];
              final verseKey = state.uri.queryParameters['verse_key'];
              final page = pageStr != null ? int.tryParse(pageStr) : null;
              return NoTransitionPage(
                child: MushafScreen(
                  initialPage: page,
                  initialVerseKey: verseKey,
                ),
              );
            },
          ),
          GoRoute(
            path: '/topics',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: TopicScreen()),
            routes: [
              GoRoute(
                path: ':tagId',
                builder: (context, state) {
                  final tagId = state.pathParameters['tagId']!;
                  return TopicDetailScreen(tagId: tagId);
                },
              ),
            ],
          ),
          GoRoute(
            path: '/bookmarks',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: BookmarksScreen()),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: LibraryScreen()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: MoreScreen()),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: ProfileScreen()),
          ),
          GoRoute(
            path: '/murajaah',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: MurajaahScreen()),
          ),
          GoRoute(
            path: '/qibla',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: QiblaScreen()),
            routes: [
              GoRoute(
                path: 'settings',
                builder: (context, state) => const PrayerSettingsScreen(),
              ),
            ],
          ),
        ],
      ),

      // ── AR Ka'bah Qibla View (full screen) ─────────────────────────────────
      GoRoute(
        path: '/qibla/ar',
        builder: (context, state) => const QiblaArScreen(),
      ),
 
      // ── Auth (no bottom nav) ───────────────────────────────────────────────
      GoRoute(
        path: '/login',
        builder: (context, state) => const AuthScreen(),
      ),

      // ── Admin Login (standalone — separate from user /login) ───────────────
      GoRoute(
        path: '/admin-login',
        builder: (context, state) => const AdminLoginScreen(),
      ),

      // ── Admin section (no bottom nav shell) ───────────────────────────────
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminDashboardScreen(),
        routes: [
          GoRoute(
            path: 'verses',
            builder: (context, state) => const AdminVersesScreen(),
          ),
          GoRoute(
            path: 'tags',
            builder: (context, state) => const AdminTagsScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (context, state) => const AdminTagsScreen(),
              ),
            ],
          ),
          GoRoute(
            path: 'translations',
            builder: (context, state) => const AdminTranslationsScreen(),
          ),
          GoRoute(
            path: 'tafsirs',
            builder: (context, state) => const AdminTafsirsScreen(),
          ),
          GoRoute(
            path: 'nuzul',
            builder: (context, state) => const AdminNuzulScreen(),
          ),
          GoRoute(
            path: 'cms',
            builder: (context, state) => const AdminCmsScreen(),
          ),
        ],
      ),
    ],
  );
});

// Listens to auth state stream and notifies the router to re-evaluate redirects
class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    ref.listen<AsyncValue<void>>(
      _routerRefreshStream,
      (_, __) => notifyListeners(),
    );
  }
}

/// Shown instead of go_router's blank default when a location matches no
/// route. Offers the user a way back into the app rather than a dead screen.
class _RouteErrorScreen extends StatelessWidget {
  const _RouteErrorScreen({required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surfaceContainer,
        title: const Text('Page not found'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'This link does not resolve in the app:\n$location',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.outline, fontSize: 13),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('Go to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
