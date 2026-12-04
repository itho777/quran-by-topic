import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafseer_id/data/prepared_answers.dart';
import 'package:tafseer_id/data/razi_starter_questions.dart';
import 'package:tafseer_id/features/razi/razi_screen.dart';

void main() {
  test('randomly selects distinct prompts and avoids the prior window', () {
    const questions = ['a', 'b', 'c', 'd', 'e', 'f'];
    final first = rotatePreparedQuestions(questions, count: 3, random: Random(4));
    final next = rotatePreparedQuestions(
      questions,
      count: 3,
      previous: first,
      random: Random(7),
    );
    expect(first, hasLength(3));
    expect(first.toSet(), hasLength(3));
    expect(next, hasLength(3));
    expect(next.toSet(), hasLength(3));
    expect(next.toSet().intersection(first.toSet()), isEmpty);
  });

  testWidgets('starter cards show three unique randomly rotated questions', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: RaziScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    final questionSet = {
      ...raziStarterQuestionsId,
      ...raziStarterQuestionsEn,
    };
    Set<String> visibleQuestions() => tester.widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data)
        .whereType<String>()
        .where(questionSet.contains)
        .toSet();

    final first = visibleQuestions();
    expect(first, hasLength(3));
    final moreButton = find.text('More questions').evaluate().isNotEmpty
        ? find.text('More questions')
        : find.text('Pertanyaan lain');
    await tester.tap(moreButton);
    await tester.pumpAndSettle();
    final next = visibleQuestions();
    expect(next, hasLength(3));
    expect(next.intersection(first), isEmpty);
  });

  test('loads exact language-question keys and preserves linked replies', () async {
    const source = '{"en|Exact question?":{"lang":"en","question":"Exact question?","reply":"See [ayah](https://tafseer.id/#sura/18/verse/10)."}}';
    final answers = await loadPreparedAnswers(Future.value(source));
    expect(answers.keys, ['en|Exact question?']);
    expect(answers['en|Exact question?']?.reply, contains('https://tafseer.id/#sura/18/verse/10'));
    expect(() => answers.clear(), throwsUnsupportedError);
  });

  test('fixed prompt corpus has ten exact questions in each language', () async {
    final answers = await loadPreparedAnswers(
      File('assets/data/razi_seeds.json').readAsString(),
    );
    expect(answers.values.where((answer) => answer.lang == 'id'), hasLength(10));
    expect(answers.values.where((answer) => answer.lang == 'en'), hasLength(10));
    expect(answers.values.map((answer) => answer.question).toSet(), hasLength(20));
    expect(answers.keys, containsAll(raziStarterQuestionsId.map((q) => 'id|$q')));
    expect(answers.keys, containsAll(raziStarterQuestionsEn.map((q) => 'en|$q')));
  });

  test('accepts valid question keys and rejects mismatched metadata', () async {
    const source = '{"en|Exact question?":{"lang":"en","question":"Other question?","reply":"Valid reply."}}';
    await expectLater(loadPreparedAnswers(Future.value(source)), throwsFormatException);
  });

  test('rejects malformed entries rather than silently making cache misses', () async {
    const source = '{"id|Question":{"lang":"id","question":"Question","reply":""}}';
    await expectLater(loadPreparedAnswers(Future.value(source)), throwsFormatException);
  });

  test('rejects a non-object JSON root', () async {
    await expectLater(loadPreparedAnswers(Future.value(jsonEncode([]))), throwsFormatException);
  });
}
