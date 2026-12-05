const _numbers = {
  'один': 1,
  'одна': 1,
  'первый': 1,
  'первая': 1,
  'два': 2,
  'две': 2,
  'второй': 2,
  'вторая': 2,
  'три': 3,
  'третий': 3,
  'третья': 3,
  'четыре': 4,
  'четвёртый': 4,
  'четвертый': 4,
  'четвёртая': 4,
  'четвертая': 4,
  'пять': 5,
  'шесть': 6,
  'семь': 7,
  'восемь': 8,
  'девять': 9,
  'десять': 10,
  'одиннадцать': 11,
  'двенадцать': 12,
  'тринадцать': 13,
  'четырнадцать': 14,
  'пятнадцать': 15,
  'шестнадцать': 16,
  'семнадцать': 17,
  'восемнадцать': 18,
  'девятнадцать': 19,
  'двадцать': 20,
};

final _number = '(\\d+|${_numbers.keys.join('|')})';
final _address = RegExp(
  r'(?:^|[^a-zа-яё0-9])(а|a|б|в|b|бэ|бе)\s*[-–—,.]?\s*' +
      _number +
      r'(?:\s*[-–—,.]\s*|\s+)' +
      _number +
      r'(?![a-zа-яё0-9])',
);

String? recognizeCellAddress(String phrase) {
  final text = phrase.toLowerCase();
  // Recognizers sometimes merge the two spoken digits (e.g. «А 11»).
  final match =
      _address.firstMatch(text) ??
      _address.firstMatch(
        text.replaceAllMapped(
          RegExp(
            r'(^|[^a-zа-яё0-9])(а|a|б|в|b|бэ|бе)\s*-?\s*([1-9])([1-9])(?!\d)',
          ),
          (match) => '${match[1]}${match[2]}-${match[3]}-${match[4]}',
        ),
      );
  if (match == null) return null;
  final zone = const {'а', 'a'}.contains(match[1]) ? 'A' : 'B';
  final row = int.tryParse(match[2]!) ?? _numbers[match[2]];
  final column = int.tryParse(match[3]!) ?? _numbers[match[3]];
  if (row == null || column == null || row < 1 || column < 1) return null;
  return '$zone-$row-$column';
}
