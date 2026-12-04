final _address = RegExp(
  r'(?:^|[^a-zа-яё0-9])'
  r'(а|a|б|в|b|бэ|бе)\s*[-–—,.]?\s*'
  r'(\d+|один|одна|первый|первая|два|две|второй|вторая|три|третий|третья|четыре|четвёртый|четвертый|четвёртая|четвертая)(?:\s*[-–—,.]\s*|\s+)'
  r'(\d+|один|одна|первый|первая|два|две|второй|вторая|три|третий|третья|четыре|четвёртый|четвертый|четвёртая|четвертая)'
  r'(?![a-zа-яё0-9])',
);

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
};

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
