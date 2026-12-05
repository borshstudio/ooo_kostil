import 'warehouse.dart';

const _numbers = {
  'ноль': 0,
  'один': 1,
  'одна': 1,
  'одну': 1,
  'одно': 1,
  'два': 2,
  'две': 2,
  'три': 3,
  'четыре': 4,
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
  'тридцать': 30,
  'сорок': 40,
  'пятьдесят': 50,
  'шестьдесят': 60,
  'семьдесят': 70,
  'восемьдесят': 80,
  'девяносто': 90,
  'сто': 100,
  'двести': 200,
  'триста': 300,
  'четыреста': 400,
  'пятьсот': 500,
  'шестьсот': 600,
  'семьсот': 700,
  'восемьсот': 800,
  'девятьсот': 900,
};
final _word = RegExp(r'[а-яa-z0-9]+');
String _normalize(String value) => value.toLowerCase().replaceAll('ё', 'е');
List<String> _words(String value) =>
    _word.allMatches(_normalize(value)).map((m) => m[0]!).toList();

String _stem(String word) {
  const genitivePlural = {
    'коробок': 'коробк',
    'упаковок': 'упаковк',
    'этикеток': 'этикетк',
    'крышек': 'крышк',
  };
  if (genitivePlural[word] case final stem?) return stem;
  // Common case endings in catalog names, plus «клавиатур» and «мышей».
  final stem = word.replaceFirst(
    RegExp(
      r'(ыми|ими|ами|ями|ого|его|ому|ему|ые|ие|ый|ий|ая|яя|ое|ее|ую|юю|ей|ов|ев|ам|ям|ах|ях|ых|их|ым|им|[аяуюыиеоь])$',
    ),
    '',
  );
  return stem.length >= 3 ? stem : word;
}

class VoiceTask {
  const VoiceTask(this.type, this.productId, this.quantity, this.from, this.to);
  final OperationType type;
  final String productId;
  final int quantity;
  final String? from, to;
}

VoiceTask parseVoiceTask(
  String speech,
  List<Product> products,
  List<WarehouseCell> cells,
) {
  final text = _normalize(speech);
  final actions = {
    OperationType.putaway: RegExp(
      r'размест[а-я]*|размещ[а-я]*|полож[а-я]*|постав[а-я]*|принять|приемка',
    ),
    OperationType.move: RegExp(
      r'перемест[а-я]*|перемещ[а-я]*|перенес[а-я]*|перенести|перелож[а-я]*',
    ),
    OperationType.pick: RegExp(r'отобрать|отбор|забрать|собрать|выдать'),
  };
  final words = _words(text);
  final operations = actions.entries
      .where((e) => words.any((w) => e.value.stringMatch(w) == w))
      .map((e) => e.key)
      .toList();
  if (operations.length != 1) {
    throw const FormatException(
      'Укажите одну операцию: разместить, переместить или отобрать.',
    );
  }
  final type = operations.single;
  final known = {
    for (final cell in cells) cell.address.toUpperCase(): cell.address,
  };
  const zones = {
    'а': 'A',
    'a': 'A',
    'б': 'B',
    'бэ': 'B',
    'в': 'B',
    'вэ': 'B',
    'b': 'B',
  };
  final addresses = <String>[];
  final roles = <String?>[];
  final addressPart = r'(?:-|–|—|тире|дефис|\s)+';
  final number = '(\\d+|${_numbers.keys.join('|')})';
  final addressPattern = RegExp(
    '(^|[^а-яa-z0-9])([абвab]|бэ|вэ)$addressPart$number$addressPart$number(?=\$|[^а-яa-z0-9])',
  );
  var remainder = text.replaceAllMapped(addressPattern, (m) {
    final address =
        '${zones[m[2]]}-${int.tryParse(m[3]!) ?? _numbers[m[3]]}-${int.tryParse(m[4]!) ?? _numbers[m[4]]}';
    final match = known[address];
    if (match == null) {
      throw FormatException('Ячейка $address отсутствует на карте.');
    }
    final prefix = text.substring(0, m.start).trimRight();
    final preposition = RegExp(
      r'(?:^|\s)(из|с|в|во|на|до)(?:\s+ячейк[ауеи])?$',
    ).firstMatch(prefix)?[1];
    roles.add(switch (preposition) {
      'из' || 'с' => 'from',
      'в' || 'во' || 'на' || 'до' => 'to',
      _ => null,
    });
    addresses.add(match);
    return m[1]!;
  });
  final limit = type == OperationType.move ? 2 : 1;
  if (addresses.length > limit ||
      addresses.toSet().length != addresses.length) {
    throw const FormatException(
      'Проверьте адреса. Для перемещения назовите сначала источник, затем назначение.',
    );
  }
  final commandWords = _words(remainder).map(_stem).toList();
  final skuPattern = RegExp(r'sku[\s-]*(\d+)');
  final sku = skuPattern.firstMatch(remainder)?[1];
  final exact = products
      .where((p) => skuPattern.firstMatch(_normalize(p.name))?[1] == sku)
      .toList();
  var best = 0;
  final matches = <Product>[];
  for (final product in products) {
    final tokens = _words(
      product.name.replaceAll(
        RegExp(r'\s*\(SKU[^)]*\)', caseSensitive: false),
        '',
      ),
    ).map(_stem).toList();
    if (tokens.isEmpty || !tokens.every(commandWords.contains)) continue;
    if (tokens.length < best) continue;
    if (tokens.length > best) matches.clear();
    best = tokens.length;
    matches.add(product);
  }
  final candidates = sku == null ? matches : exact;
  if (candidates.length != 1) {
    throw FormatException(
      candidates.isEmpty
          ? 'Товар не найден. Назовите его как в каталоге.'
          : 'Подходит несколько товаров. Уточните полное название или SKU.',
    );
  }
  final product = candidates.single;
  remainder = remainder.replaceAll(RegExp(r'sku[\s-]*\d+'), ' ');
  for (final token in _words(
    product.name,
  ).where((w) => RegExp(r'^\d').hasMatch(w))) {
    remainder = remainder.replaceFirst(
      RegExp('(?<![а-яa-z0-9])${RegExp.escape(token)}(?![а-яa-z0-9])'),
      ' ',
    );
  }
  if (RegExp(r'(?:^|\s)(?:минус\s+|[-−]\s*)\d').hasMatch(remainder) ||
      _words(remainder).contains('минус')) {
    throw const FormatException('Укажите положительное количество.');
  }
  final quantities = <int>[];
  int? spoken;
  var previous = 1000;
  for (final word in [..._words(remainder), 'конец']) {
    final named = _numbers[word];
    if (named != null) {
      if (spoken != null && (named >= previous || previous < 20)) {
        quantities.add(spoken);
        spoken = null;
      }
      spoken = (spoken ?? 0) + named;
      previous = named;
    } else {
      if (spoken != null) quantities.add(spoken);
      spoken = null;
      previous = 1000;
      final digit = int.tryParse(word);
      if (digit != null) quantities.add(digit);
    }
  }
  if (quantities.length != 1 ||
      quantities.single < 1 ||
      quantities.single > maxPlannedQuantity) {
    throw const FormatException(
      'Укажите одно целое количество. Адрес произнесите полностью, например A-1-3.',
    );
  }
  String? from;
  String? to;
  if (addresses.isNotEmpty) {
    if (type == OperationType.move) {
      if (addresses.length == 2 &&
          roles.first != null &&
          roles.first == roles.last) {
        throw const FormatException(
          'Укажите источник через «из», а назначение через «в».',
        );
      }
      if (roles.first == 'to' || (roles.length == 2 && roles.last == 'from')) {
        to = addresses.first;
        from = addresses.length == 2 ? addresses.last : null;
      } else {
        from = addresses.first;
        to = addresses.length == 2 ? addresses.last : null;
      }
    } else if (type == OperationType.putaway && roles.first != 'from') {
      to = addresses.first;
    } else if (type == OperationType.pick && roles.first != 'to') {
      from = addresses.first;
    } else {
      throw const FormatException(
        'Проверьте направление: размещение в ячейку, отбор из ячейки.',
      );
    }
  }
  return VoiceTask(type, product.id, quantities.single, from, to);
}
