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
  r'(?<![a-zа-яё0-9])(а|a|эй|бэ|бе|б|в|b)\s*[-–—,.]?\s*'
  '(?:$_number'
  r'(?:\s*[-–—,.]\s*|\s+)'
  '$_number'
  r'|([1-9])([1-9]))(?![a-zа-яё0-9])',
);

String? recognizeCellAddress(String phrase) =>
    firstCellMention(phrase)?.address;

({String address, int start})? firstCellMention(String phrase) {
  for (final match in _address.allMatches(phrase.toLowerCase())) {
    final zone = const {'а', 'a', 'эй'}.contains(match[1]) ? 'A' : 'B';
    // The recognizer can merge two digits, as in «А 11».
    final rowWord = match[2] ?? match[4]!;
    final columnWord = match[3] ?? match[5]!;
    final row = int.tryParse(rowWord) ?? _numbers[rowWord];
    final column = int.tryParse(columnWord) ?? _numbers[columnWord];
    if (row != null && column != null && row > 0 && column > 0) {
      return (address: '$zone-$row-$column', start: match.start);
    }
  }
  return null;
}
