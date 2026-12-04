import 'dart:convert';
import 'dart:math';

class PreparedAnswer {
  const PreparedAnswer({
    required this.lang,
    required this.question,
    required this.reply,
  });

  final String lang;
  final String question;
  final String reply;

  factory PreparedAnswer.fromJson(Map<String, dynamic> json) {
    final lang = json['lang'];
    final question = json['question'];
    final reply = json['reply'];
    if (lang is! String || question is! String || reply is! String || reply.isEmpty) {
      throw const FormatException('Prepared answer requires lang, question and non-empty reply strings.');
    }
    return PreparedAnswer(lang: lang, question: question, reply: reply);
  }
}

/// Loads exact language/question keys, preserving answer text and citations.
Future<Map<String, PreparedAnswer>> loadPreparedAnswers(Future<String> asset) async {
  final decoded = jsonDecode(await asset);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Prepared answers asset must be a JSON object.');
  }
  final answers = <String, PreparedAnswer>{};
  for (final entry in decoded.entries) {
    if (entry.value is! Map<String, dynamic>) {
      throw FormatException('Prepared answer "${entry.key}" must be an object.');
    }
    final answer = PreparedAnswer.fromJson(entry.value as Map<String, dynamic>);
    if (entry.key != '${answer.lang}|${answer.question}') {
      throw FormatException('Prepared answer key does not match its lang and question: ${entry.key}');
    }
    answers[entry.key] = answer;
  }
  return Map.unmodifiable(answers);
}

/// Selects a new random window of [count] distinct prompts, avoiding the
/// previous window when there are enough prompts to do so.
List<String> rotatePreparedQuestions(
  List<String> questions, {
  required int count,
  List<String> previous = const [],
  Random? random,
}) {
  if (count < 1 || questions.isEmpty) return const [];
  final rng = random ?? Random();
  final candidates = questions.length > count && previous.isNotEmpty
      ? questions.where((question) => !previous.contains(question)).toList()
      : List<String>.of(questions);
  final pool = List<String>.of(candidates);
  for (var i = pool.length - 1; i > 0; i--) {
    final j = rng.nextInt(i + 1);
    final value = pool[i];
    pool[i] = pool[j];
    pool[j] = value;
  }
  return pool.take(min(count, pool.length)).toList(growable: false);
}
