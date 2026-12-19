import 'dart:math';

const topics = ['Aptitude', 'Reasoning', 'Programming'];

class Question {
  final String topic, prompt, explanation;
  final int answer;
  final List<int> options;
  final List<String>? labels;
  String label(int value) => labels?[value] ?? '$value';
  Question.fromMap(Map q, this.topic)
    : prompt = q['prompt'],
      explanation = q['explanation'] ?? '',
      answer = q['correct'] ?? -1,
      options = const [0, 1, 2, 3],
      labels = List<String>.from(q['options']);
  Map<String, dynamic> toMap() => {
    'prompt': prompt,
    'options': options.map(label).toList(),
    'correct': options.indexOf(answer),
    'explanation': explanation,
  };
  Question(
    this.topic,
    this.prompt,
    this.answer,
    this.explanation,
    Random random,
  ) : labels = null,
      options = _choices(answer, random);

  static List<int> _choices(int answer, Random random) {
    final offsets = [
      -10,
      -5,
      -3,
      -2,
      -1,
      1,
      2,
      3,
      5,
      10,
    ].where((n) => answer + n >= 0).toList()..shuffle(random);
    return [answer, ...offsets.take(3).map((n) => answer + n)]..shuffle(random);
  }
}

List<Question> generateQuiz(int count, String? topic, Random random) {
  final result = <Question>[];
  final seen = <String>{};
  if ((topic != null && !topics.contains(topic)) || count < 1 || count > 30) {
    throw ArgumentError('Invalid quiz settings');
  }
  while (result.length < count) {
    final groups = [
      for (final (i, name) in topics.indexed)
        if (topic == null || name == topic)
          List.generate(4, (j) => i * 4 + j)..shuffle(random),
    ]..shuffle(random);
    final types = [
      for (var j = 0; j < 4; j++)
        for (final group in groups) group[j],
    ];
    for (final type in types) {
      if (result.length == count) break;
      Question q;
      do {
        q = _make(type, random);
      } while (!seen.add(q.prompt));
      result.add(q);
    }
  }
  return result;
}

Question _make(int type, Random r) {
  final a = 3 + r.nextInt(47), b = 2 + r.nextInt(11), c = 1 + r.nextInt(9);
  final price = a * 100, rate = b * 5;
  Question q(String prompt, int answer, String why) =>
      Question(topics[type ~/ 4], prompt, answer, why, r);
  return switch (type) {
    0 => q(
      'What is $rate% of $price?',
      rate * a,
      'Multiply $price by $rate and divide by 100.',
    ),
    1 => q(
      'A train covers ${a * b} km in $b hours. What is its average speed in km/h?',
      a,
      'Divide the distance by the time. ${a * b} ÷ $b = $a.',
    ),
    2 => q(
      'Find the mean of $a, ${a + b} and ${a + 2 * b}.',
      a + b,
      'The three values are equally spaced, so their mean is the middle value.',
    ),
    3 => q(
      'An item costs ₹$price before a $rate% discount. How many rupees do you pay?',
      price - a * rate,
      'Subtract the discount of ₹${a * rate} from ₹$price.',
    ),
    4 => q(
      'Continue the constant step pattern. $a, ${a + b}, ${a + 2 * b}, ${a + 3 * b}, …',
      a + 4 * b,
      'Add $b each time.',
    ),
    5 => q(
      'Continue the doubling pattern. $a, ${2 * a}, ${4 * a}, …',
      8 * a,
      'Multiply ${4 * a} by 2.',
    ),
    6 => q(
      'In a queue, you are number $a from the front and number $b from the back. How many people are there?',
      a + b - 1,
      'Add the ranks and subtract one because both ranks include you.',
    ),
    7 => q(
      'You walk ${a + c} m east, $b m north and $c m west. How far east of the start are you in metres?',
      a,
      'Northward travel does not affect eastward distance. Subtract $c from ${a + c}.',
    ),
    8 => q(
      'What is the remainder of ${a * b + c % b} % $b in integer arithmetic?',
      c % b,
      'The largest multiple of $b within the dividend is ${a * b}. Subtract it to get the remainder.',
    ),
    9 => q(
      'A zero-based array has $a elements. What is its last valid index?',
      a - 1,
      'Counting starts at 0, so the final index is length minus one.',
    ),
    10 => q(
      'An outer loop runs $a times. Each iteration runs an inner loop $b times. How many times does the inner body execute?',
      a * b,
      'Multiply the iteration counts. $a × $b = ${a * b}.',
    ),
    _ => q(
      'What value does this pseudocode print?\n\nx = $a\nrepeat $b times: x = x + $c\nprint(x)',
      a + b * c,
      'Start at $a and add $c a total of $b times.',
    ),
  };
}
