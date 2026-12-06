import 'warehouse.dart';

const _numbers = {
  'ноль': 0,
  'один': 1,
  'одна': 1,
  'одну': 1,
  'одно': 1,
  'одного': 1,
  'два': 2,
  'две': 2,
  'двух': 2,
  'три': 3,
  'трех': 3,
  'четыре': 4,
  'четырех': 4,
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
  const irregular = {
    'батареек': 'батарейк',
    'коробок': 'коробк',
    'упаковок': 'упаковк',
    'этикеток': 'этикетк',
    'крышек': 'крышк',
    'горошка': 'горошек',
    'горошку': 'горошек',
    'горошке': 'горошек',
    'горошком': 'горошек',
  };
  if (irregular[word] case final stem?) return stem;
  // Common case endings in catalog names, plus «клавиатур» and «мышей».
  final stem = word.replaceFirst(
    RegExp(
      r'(ыми|ими|ами|ями|ого|его|ому|ему|ые|ие|ый|ий|ая|яя|ое|ее|ую|юю|ей|ой|ов|ев|ам|ям|ах|ях|ых|их|ым|им|[аяуюыиеоь])$',
    ),
    '',
  );
  return stem.length >= 3 ? stem : word;
}

class VoiceTask {
  const VoiceTask(this.type, this.productId, this.quantity, this.from, this.to);
  final OperationType type;
  final String productId;
  final int? quantity;
  final String? from, to;
}

typedef VoiceTaskMatch = ({Product product, VoiceTask task});

VoiceTask parseVoiceTask(
  String speech,
  List<Product> products,
  List<WarehouseCell> cells,
) {
  final matches = matchVoiceTask(speech, products, cells);
  if (matches.length != 1) {
    throw const FormatException(
      'Подходит несколько товаров. Выберите нужный из списка.',
    );
  }
  return matches.single.task;
}

final _actionVerbs = {
  OperationType.putaway: RegExp(
    r'^(?:размест[а-я]*|размеща[а-я]*|разлож[а-я]*|полож[а-я]*|постав(?:ить|ь|ьте|им|или?)|принять|прими(?:те)?)$',
  ),
  OperationType.move: RegExp(
    r'^(?:перемест[а-я]*|перемеща[а-я]*|перенес[а-я]*|перенести|перелож[а-я]*|перестав(?:ить|ь|ьте|им|или?))$',
  ),
  OperationType.pick: RegExp(
    r'^(?:отобра[а-я]*|отбер[а-я]*|отбира[а-я]*|собра[а-я]*|собер[а-я]*|забра[а-я]*|забер[а-я]*|выдать|выдай(?:те)?)$',
  ),
};
final _actionNouns = {
  OperationType.putaway: RegExp(r'^(?:размещени|приемк)[а-я]*$'),
  OperationType.move: RegExp(r'^(?:перемещени|перенос)[а-я]*$'),
  OperationType.pick: RegExp(r'^отбор[а-я]*$'),
};

bool hasVoiceTaskOperation(String text) => _words(text).any(
  (word) =>
      _actionVerbs.values.any((pattern) => pattern.hasMatch(word)) ||
      _actionNouns.values.any((pattern) => pattern.hasMatch(word)),
);

List<Product> matchVoiceStockProducts(String text, List<Product> products) {
  final normalized = _normalize(text);
  final sku = _skuPattern.firstMatch(normalized)?[1];
  if (sku != null) {
    return products
        .where(
          (product) =>
              _skuPattern.firstMatch(_normalize(product.name))?[1] == sku,
        )
        .toList();
  }
  final requestWords = _voiceStockWords(normalized);
  const aliases = {'горох': 'горошек', 'горошек': 'горох'};
  var best = 0;
  var bestExact = 0;
  final matches = <Product>[];
  for (final product in products) {
    final name = _words(
      _normalize(product.name).replaceAll(_skuPattern, ' '),
    ).map(_stem).toSet();
    final exact = name.intersection(requestWords).length;
    final score = requestWords
        .where((word) => name.contains(word) || name.contains(aliases[word]))
        .length;
    if (score == 0 || score < best || (score == best && exact < bestExact)) {
      continue;
    }
    if (score > best || exact > bestExact) matches.clear();
    best = score;
    bestExact = exact;
    matches.add(product);
  }
  return matches;
}

bool namesVoiceStockProduct(String text) =>
    _skuPattern.hasMatch(text) || _voiceStockWords(text).isNotEmpty;

Set<String> _voiceStockWords(String text) => _words(text)
    .where((word) => _isProductWord(word) && !_stockRequestWords.contains(word))
    .map(_stem)
    .toSet();

const _stockRequestWords = {
  'сколько',
  'количество',
  'остатки',
  'остаток',
  'остатков',
  'товаров',
  'товары',
  'товара',
  'товар',
  'покажи',
  'покажите',
  'скажи',
  'скажите',
  'найди',
  'есть',
  'складе',
  'склад',
  'всего',
  'лежит',
  'посмотри',
  'по',
  'какое',
  'какой',
  'сейчас',
  'находится',
  'находятся',
  'единиц',
};

OperationType _operation(List<String> words) {
  final verbs = _actionVerbs.entries.where(
    (entry) => words.any(entry.value.hasMatch),
  );
  final operations = verbs.isNotEmpty
      ? verbs
      : _actionNouns.entries.where((entry) => words.any(entry.value.hasMatch));
  if (operations.length != 1) {
    throw const FormatException(
      'Укажите одну операцию: разместить, переместить или отобрать.',
    );
  }
  return operations.single.key;
}

List<VoiceTaskMatch> matchVoiceTask(
  String speech,
  List<Product> products,
  List<WarehouseCell> cells,
) => _matchTaskProducts(_readVoiceTask(speech, cells), products);

typedef _VoiceTaskCommand = ({
  OperationType type,
  String remainder,
  String? from,
  String? to,
});

Future<List<VoiceTaskMatch>> resolveVoiceTask(
  String speech,
  List<Product> products,
  List<WarehouseCell> cells, {
  required Future<List<CellItem>> Function(String) readCell,
  String? defaultSource,
}) async {
  final command = _readVoiceTask(speech, cells);
  final source =
      command.from ?? (command.type.requiresFrom ? defaultSource : null);
  if (source == null || source.isEmpty) {
    return _matchTaskProducts(command, products);
  }
  if (source == command.to) {
    throw const FormatException(
      'Укажите разные ячейки источника и назначения.',
    );
  }
  final inventory = await readCell(source);
  final available = {
    for (final item in inventory)
      if (item.quantity > 0) item.productId,
  };
  if (available.isEmpty) throw FormatException('В ячейке $source нет товаров.');
  return _matchTaskProducts((
    type: command.type,
    remainder: command.remainder,
    from: source,
    to: command.to,
  ), products.where((product) => available.contains(product.id)));
}

_VoiceTaskCommand _readVoiceTask(String speech, List<WarehouseCell> cells) {
  final addressPart = r'(?:-|–|—|тире|дефис|\s)+';
  final number = '(\\d+|${_numbers.keys.join('|')})';
  final zone = r'([абвab]|бэ|вэ|эй)';
  final text = _normalize(speech).replaceAllMapped(
    RegExp(
      '(?<![а-яa-z0-9])$zone\\s+((?:из|с|в|во|на|до)\\s+ячейк[ауеи])\\s+(?=$number$addressPart$number(?![а-яa-z0-9]))',
    ),
    (match) => '${match[2]} ${match[1]} ',
  );
  final type = _operation(_words(text));
  final known = {
    for (final cell in cells) cell.address.toUpperCase(): cell.address,
  };
  const zones = {
    'а': 'A',
    'a': 'A',
    'эй': 'A',
    'б': 'B',
    'бэ': 'B',
    'в': 'B',
    'вэ': 'B',
    'b': 'B',
  };
  final addresses = <String>[];
  final roles = <String?>[];
  final addressPattern = RegExp(
    '(^|[^а-яa-z0-9])$zone(?:$addressPart|(?=\\d))$number$addressPart$number(?=\$|[^а-яa-z0-9])',
  );
  final remainder = text.replaceAllMapped(addressPattern, (m) {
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
  return (type: type, remainder: remainder, from: from, to: to);
}

List<VoiceTaskMatch> _matchTaskProducts(
  _VoiceTaskCommand input,
  Iterable<Product> products,
) {
  final (:type, :remainder, :from, :to) = input;
  final sku = _skuPattern.firstMatch(remainder)?[1];
  final command = remainder.replaceAll(_skuPattern, ' ');
  if (RegExp(r'(?:^|[\s,])(?:минус\s+|[-−]\s*)\d').hasMatch(command) ||
      _words(command).contains('минус')) {
    throw const FormatException('Укажите положительное количество.');
  }
  final tokens = _word.allMatches(command).toList();
  final stems = tokens.map((token) => _stem(token[0]!)).toList();
  final spokenProduct = tokens
      .map((token) => token[0]!)
      .where(_isProductWord)
      .map(_stem)
      .toSet();
  final quantity = _quantity(command);
  var productFound = false;
  var bestScore = 0;
  final matches = <VoiceTaskMatch>[];
  for (final product in products) {
    final name = _normalize(product.name);
    if (sku != null && _skuPattern.firstMatch(name)?[1] != sku) continue;
    final nameWords = _words(
      name.replaceAll(_skuPattern, ' '),
    ).map(_stem).toList();
    var score = sku != null
        ? 1
        : nameWords.toSet().intersection(spokenProduct).length;
    if (score == 0) continue;
    productFound = true;
    var amount = quantity;
    for (
      var start = 0;
      start + nameWords.length <= stems.length && nameWords.isNotEmpty;
      start++
    ) {
      if (!nameWords.asMap().entries.every(
        (entry) => stems[start + entry.key] == entry.value,
      )) {
        continue;
      }
      final withoutName = command.replaceRange(
        tokens[start].start,
        tokens[start + nameWords.length - 1].end,
        ' ',
      );
      final parsed = _quantity(withoutName);
      if (parsed.valid) {
        amount = parsed;
        if (sku == null) score = nameWords.toSet().length;
        break;
      }
    }
    if (!amount.valid || score < bestScore) continue;
    if (score > bestScore) matches.clear();
    bestScore = score;
    matches.add((
      product: product,
      task: VoiceTask(type, product.id, amount.value, from, to),
    ));
  }
  if (matches.isEmpty) {
    throw FormatException(
      productFound
          ? 'Укажите одно целое количество. Адрес произнесите полностью, например A-1-3.'
          : from != null
          ? 'В ячейке $from не найден товар по названию или SKU.'
          : 'Товар не найден. Назовите его как в каталоге или укажите SKU.',
    );
  }
  return matches;
}

final _skuPattern = RegExp(r'(?:sku|ску)[\s-]*(\d+)');
const _fillerWords = {
  'нужно',
  'надо',
  'пожалуйста',
  'давай',
  'давайте',
  'хочу',
  'можно',
  'шт',
  'штук',
  'штука',
  'штуки',
  'из',
  'для',
  'на',
  'до',
  'во',
  'вот',
  'мне',
};

bool _isProductWord(String word) =>
    word.length > 1 &&
    int.tryParse(word) == null &&
    !_numbers.containsKey(word) &&
    !_fillerWords.contains(word) &&
    !word.startsWith('ячейк') &&
    !_actionVerbs.values.any((pattern) => pattern.hasMatch(word)) &&
    !_actionNouns.values.any((pattern) => pattern.hasMatch(word));

({int? value, bool valid}) _quantity(String text) {
  final quantities = <int>[];
  int? spoken;
  var previous = 1000;
  for (final word in [..._words(text), 'конец']) {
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
  if (quantities.isEmpty) return (value: null, valid: true);
  if (quantities.length != 1 ||
      quantities.single < 1 ||
      quantities.single > maxPlannedQuantity) {
    return (value: null, valid: false);
  }
  return (value: quantities.single, valid: true);
}
