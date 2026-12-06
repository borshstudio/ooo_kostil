import 'voice_task.dart';

enum VoiceAssistantIntent { form, draft, cell, stock }

final _stockQuestion = RegExp(
  r'(?<![а-яa-z0-9])(?:сколько|количество|остат[а-я]*)(?![а-я])',
);
final _openForm = RegExp(
  r'(?:созда[а-я]*|откр[а-я]*|нов[а-я]*)\s+(?:(?:нов[а-я]*|мне)\s+)*(?:форм[а-я]*|задани[а-я]*|заказ[а-я]*)',
);

VoiceAssistantIntent voiceAssistantIntent(String text) {
  final phrase = text.toLowerCase().replaceAll('ё', 'е');
  final opensForm = _openForm.hasMatch(phrase);
  final stockQuestion = _stockQuestion.hasMatch(phrase);
  if ((opensForm || !stockQuestion) && hasVoiceTaskOperation(text)) {
    return VoiceAssistantIntent.draft;
  }
  if (opensForm) return VoiceAssistantIntent.form;
  if (!stockQuestion && voiceLookupCell(text) != null) {
    return VoiceAssistantIntent.cell;
  }
  return VoiceAssistantIntent.stock;
}

// The same compact and spoken address forms as in the Android voice panel.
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
  'четвертый': 4,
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
final _cell = RegExp(
  r'(?<![а-яa-z0-9])(а|a|эй|бэ|бе|вэ|б|в|b)'
  r'(?:\s*[-–—,.]\s*|\s+|\s*(?:тире|дефис)\s*|(?=\d))'
  '(?:$_number'
  r'(?:\s*[-–—,.]\s*|\s*(?:тире|дефис)\s*|\s+)'
  '$_number'
  r'|([1-9])([1-9]))(?![а-яa-z0-9])',
);

String? voiceLookupCell(String text) {
  final match = _cell.firstMatch(text.toLowerCase().replaceAll('ё', 'е'));
  if (match == null) return null;
  final zone = const {'а', 'a', 'эй'}.contains(match[1]) ? 'A' : 'B';
  final rowWord = match[2] ?? match[4]!;
  final columnWord = match[3] ?? match[5]!;
  final row = int.tryParse(rowWord) ?? _numbers[rowWord];
  final column = int.tryParse(columnWord) ?? _numbers[columnWord];
  if (row == null || column == null || row < 1 || column < 1) return null;
  return '$zone-$row-$column';
}

String stripVoiceLookupCell(String text) =>
    text.toLowerCase().replaceAll('ё', 'е').replaceAll(_cell, ' ');
