import 'cell_address.dart';
import 'warehouse.dart';

sealed class VoiceTarget {
  const VoiceTarget();
  String get title;
}

class VoiceCell extends VoiceTarget {
  const VoiceCell(this.address);
  final String address;
  @override
  String get title => 'Ячейка $address';
}

class VoiceProduct extends VoiceTarget {
  const VoiceProduct(this.product);
  final Product product;
  @override
  String get title => product.name;
}

final _word = RegExp(r'[a-zа-яё0-9]+');
final _letters = RegExp(r'[a-zа-я]');
final _russian = RegExp(r'^[а-я]+$');
final _ending = RegExp(
  r'(иями|ами|ями|ыми|ими|ого|ему|ому|ых|их|ая|яя|ое|ее|ый|ий|ые|ие|ов|ев|ам|ям|ом|ем|ой|ей|[аеиоуыюяь])$',
);

String _normalized(String value) => value.toLowerCase().replaceAll('ё', 'е');

String _wordRoot(String word) {
  if (word == 'а') return 'a';
  if (const {'в', 'б', 'бэ'}.contains(word)) return 'b';
  if (!_russian.hasMatch(word)) return word;
  final ending = _ending.firstMatch(word);
  return ending != null && ending.start >= 3
      ? word.substring(0, ending.start)
      : word;
}

List<VoiceTarget> matchVoiceQuery(String phrase, List<Product> products) {
  final cell = firstCellMention(phrase);
  final mentions = _word.allMatches(_normalized(phrase)).toList();
  final words = [for (final mention in mentions) _wordRoot(mention[0]!)];
  final catalog = [
    for (final product in products)
      (
        product,
        [
          for (final word in _word.allMatches(_normalized(product.name)))
            _wordRoot(word[0]!),
        ],
      ),
  ];
  for (var index = 0; index < words.length; index++) {
    if (cell != null && mentions[index].start >= cell.start) break;
    var longest = 0;
    final matches = <VoiceTarget>[];
    for (final (product, name) in catalog) {
      var length = 0;
      while (length < name.length &&
          index + length < words.length &&
          name[length] == words[index + length]) {
        length++;
      }
      if (length == 0 || length < longest) continue;
      if (length < name.length) {
        // A short product name can be spoken without its variant.
        if (words[index].length < 3 || !_letters.hasMatch(words[index])) {
          continue;
        }
        final next = index + length;
        if (next < words.length &&
            int.tryParse(words[next]) != null &&
            (cell == null || mentions[next].start < cell.start)) {
          continue;
        }
      }
      if (length > longest) matches.clear();
      longest = length;
      matches.add(VoiceProduct(product));
    }
    if (matches.isNotEmpty) return matches;
  }
  return [if (cell != null) VoiceCell(cell.address)];
}
