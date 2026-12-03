import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'theme.dart';
import 'settings_manager.dart';
import 'auth_provider.dart';
import 'bookmarks_manager.dart';

final navigationHistoryProvider = StateNotifierProvider<NavigationHistoryNotifier, List<String>>((ref) {
  return NavigationHistoryNotifier();
});

class NavigationHistoryNotifier extends StateNotifier<List<String>> {
  NavigationHistoryNotifier() : super(['/']);

  void push(String path) {
    if (state.isNotEmpty && state.last == path) return;
    if (path.startsWith('/login') || path.startsWith('/admin')) return;
    
    final list = List<String>.from(state)..remove(path)..add(path);
    if (list.length > 20) {
      list.removeAt(0);
    }
    state = list;
  }

  String? pop() {
    if (state.length <= 1) return null;
    final list = List<String>.from(state);
    list.removeLast(); // Remove current location
    state = list;
    return list.last; // Return previous location
  }
}

class ShellScaffold extends ConsumerStatefulWidget {
  final Widget child;
  const ShellScaffold({super.key, required this.child});

  @override
  ConsumerState<ShellScaffold> createState() => _ShellScaffoldState();
}

class _ShellScaffoldState extends ConsumerState<ShellScaffold> {
  DateTime? _lastPressed;

  int _currentIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    if (location.startsWith('/surahs')) return 1;
    if (location.startsWith('/mushaf')) return 2;
    if (location.startsWith('/topics')) return 3;
    if (location.startsWith('/qibla')) return 4;
    return 0;
  }

  void _onTap(int index) {
    switch (index) {
      case 0: context.go('/'); break;
      case 1: context.go('/surahs'); break;
      case 2:
        BookmarksManager.getLastRead().then((lr) {
          if (!mounted) return;
          if (lr != null) {
            context.go('/mushaf?verse_key=${lr['surahId']}:${lr['ayahNumber']}');
          } else {
            context.go('/mushaf');
          }
        });
        break;
      case 3: context.go('/topics'); break;
      case 4: context.go('/qibla'); break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = _currentIndex(context);
    final hideNavBar = ref.watch(hideNavBarProvider);
    final location = GoRouterState.of(context).uri.toString();

    // Track navigation history safely outside the build phase
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(navigationHistoryProvider.notifier).push(location);
        // Fix #7: Always ensure nav bar is visible when NOT on the Mushaf screen.
        // Mushaf manages its own hide/show; other pages should always show the nav bar.
        if (!location.startsWith('/mushaf')) {
          final isHidden = ref.read(hideNavBarProvider);
          if (isHidden) {
            ref.read(hideNavBarProvider.notifier).state = false;
          }
        }
      }
    });


    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        // 1. A sub-page (Razi chat, auth, settings …) was pushed on top of the
        //    shell: back means TRUE back — pop the real stack and return to
        //    wherever the user came from (e.g. the Razi conversation).
        if (context.canPop()) {
          context.pop();
          return;
        }

        // 2. If at Home page (/), back is "exit" with confirmation
        if (location == '/' || location.startsWith('/?')) {
          final now = DateTime.now();
          if (_lastPressed == null || now.difference(_lastPressed!) > const Duration(seconds: 2)) {
            _lastPressed = now;
            final isEn = ref.read(settingsProvider).appLanguage == 'en';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(isEn ? 'Press back again to exit' : 'Tekan back sekali lagi untuk keluar'),
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          } else {
            SystemNavigator.pop();
          }
          return;
        }

        // 3. In-tab navigation (search → ayah detail → …): go back through the
        //    recorded history, one step per back press, until home. Home then
        //    becomes "exit".
        final prev = ref.read(navigationHistoryProvider.notifier).pop();
        if (prev != null && prev != location) {
          context.go(prev);
        } else {
          // History exhausted — walk up to home so back never dies mid-stack.
          context.go('/');
        }
      },
      child: Scaffold(
        body: widget.child,
        bottomNavigationBar: hideNavBar
            ? null
            : Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: AppTheme.outlineVariant, width: 0.5)),
                ),
                child: BottomNavigationBar(
                  currentIndex: index,
                  onTap: _onTap,
                  type: BottomNavigationBarType.fixed,
                  items: [
                    const BottomNavigationBarItem(
                      icon: Icon(Icons.home_outlined),
                      activeIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    const BottomNavigationBarItem(
                      icon: Icon(Icons.list_alt),
                      activeIcon: Icon(Icons.list_alt_sharp),
                      label: 'Surahs',
                    ),
                    BottomNavigationBarItem(
                      icon: AppTheme.getMushafIcon(),
                      activeIcon: AppTheme.getMushafIcon(),
                      label: 'Mushaf',
                    ),
                    const BottomNavigationBarItem(
                      icon: Icon(Icons.category_outlined),
                      activeIcon: Icon(Icons.category),
                      label: 'Topics',
                    ),
                    const BottomNavigationBarItem(
                      icon: Text('🕋', style: TextStyle(fontSize: 20)),
                      activeIcon: Text('🕋', style: TextStyle(fontSize: 20)),
                      label: 'Qibla',
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
