// Route-tree reproduction for the build-127 device symptoms. Every in-app
// navigation died while external url_launcher links still worked, which is the
// signature of an invalid go_router tree (assert stripped in release builds).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:tafseer_id/core/router.dart';
import 'package:tafseer_id/features/razi/razi_screen.dart';
import 'package:tafseer_id/features/surah_list/surah_list_screen.dart';
import 'package:tafseer_id/features/topic/topic_screen.dart';

/// Render AyahDetailScreen/TopicDetailScreen without hitting live Supabase:
/// the destination widget is injected, so the test proves ROUTING (which
/// navigator, which builder), not data loading.
class _FixtureDestination extends StatelessWidget {
  const _FixtureDestination({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(label),
          leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        ),
        body: child,
      );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://zgeygoclduqotqveperx.supabase.co',
      publishableKey: 'sb_publishable_kyxOvxsj6WxjTCadR_tpoA_Xb7sQ6Ik',
    );
  });

  test('the production router tree builds without an invalid child key', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Debug builds assert on a ShellRoute child whose parentNavigatorKey is
    // neither null nor the shell's own navigator; release builds ship the
    // broken tree silently, which is what build 127 did.
    expect(() => container.read(routerProvider), returnsNormally);
  });

  testWidgets('bottom-nav Surahs tab opens the surah list', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(routerConfig: container.read(routerProvider)),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Surahs'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SurahListScreen), findsOneWidget);
  });

  testWidgets('bottom-nav Topics tab opens the topic list', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(routerConfig: container.read(routerProvider)),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Topics'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TopicScreen), findsOneWidget);
  });

  testWidgets('Razi ayah and topic links push their detail screens above chat',
      (tester) async {
    final testContainer = ProviderContainer();
    addTearDown(testContainer.dispose);
    final testRouter = testContainer.read(routerProvider);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(routerConfig: testRouter),
    ));
    await tester.pumpAndSettle();
    testRouter.push('/razi');
    await tester.pumpAndSettle();
    SurahDetailRoute.debugBuilder = (route, child) => _FixtureDestination(
          label: route.contains('/ayahs/') ? 'Ayah detail fixture' : 'Topic detail fixture',
          child: child,
        );
    addTearDown(() => SurahDetailRoute.debugBuilder = null);

    final state = tester.state(find.byType(RaziScreen)) as dynamic;
    await state.openLink('https://tafseer.id/#sura/18/verse/10');
    // Fixed pumps, not pumpAndSettle: the injected fixture wraps the real
    // detail screen, whose loading spinner never settles in a widget test.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ayah detail fixture'), findsOneWidget);
    expect(find.byType(RaziScreen), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ayah detail fixture'), findsNothing);
    expect(find.byType(RaziScreen), findsOneWidget);

    await state.openLink('https://tafseer.id/#topic/akhlak-akhlak-mulia-sabar');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Topic detail fixture'), findsOneWidget);
  });
}
