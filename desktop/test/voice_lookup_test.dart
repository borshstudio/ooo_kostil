import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/voice_lookup.dart';
import 'package:smart_warehouse_desktop/voice_task.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';

void main() {
  test('Recognizes spoken addresses and distinguishes warehouse commands', () {
    expect(
      voiceLookupCell('Товары в ячейке Бэ тире один тире двадцать'),
      'B-1-20',
    );
    expect(voiceLookupCell('Что в ячейке А 13?'), 'A-1-3');
    expect(voiceLookupCell('Ячейка B-1-2'), 'B-1-2');
    expect(
      voiceAssistantIntent('Что в ячейке А-1-3?'),
      VoiceAssistantIntent.cell,
    );
    expect(
      voiceAssistantIntent('Сколько клавиатур в Бэ один два?'),
      VoiceAssistantIntent.stock,
    );
    expect(
      voiceAssistantIntent('Сколько было отборов?'),
      VoiceAssistantIntent.stock,
    );
    expect(voiceAssistantIntent('Открой форму'), VoiceAssistantIntent.form);
    expect(
      voiceAssistantIntent('Создай новое задание'),
      VoiceAssistantIntent.form,
    );
    expect(
      voiceAssistantIntent('Пять клавиатур из А-1-3 в Б-1-2 перенеси'),
      VoiceAssistantIntent.draft,
    );
  });

  test('Returns stock candidates by name and resolves a specified SKU', () {
    const products = [
      Product('a', 'Клавиатура механическая (SKU-001)'),
      Product('b', 'Клавиатура мембранная (SKU-002)'),
      Product('c', 'Мышь'),
    ];
    final text = stripVoiceLookupCell(
      'Сколько клавиатур в ячейке Бэ один два?',
    );
    expect(
      matchVoiceStockProducts(text, products).map((product) => product.id),
      ['a', 'b'],
    );
    expect(
      matchVoiceStockProducts(
        'Остаток механических клавиатур',
        products,
      ).single.id,
      'a',
    );
    expect(matchVoiceStockProducts('Сколько SKU-002', products).single.id, 'b');
  });

  test('Distinguishes a missing SKU from a request about the whole cell', () {
    expect(
      namesVoiceStockProduct(stripVoiceLookupCell('Сколько товаров в А-1-3?')),
      isFalse,
    );
    expect(
      namesVoiceStockProduct(
        stripVoiceLookupCell('Сколько клавиатур в А-1-3?'),
      ),
      isTrue,
    );
    expect(
      matchVoiceStockProducts('Сколько клавиатур?', const [
        Product('water', 'Вода питьевая'),
      ]),
      isEmpty,
    );
  });

  test('Finds the catalog variants of green peas from an everyday name', () {
    const products = [
      Product('p11', 'Горошек зелёный 500 г (SKU-0011)'),
      Product('p43', 'Горошек зелёный (SKU-0043)'),
      Product('p75', 'Горошек зелёный эконом (SKU-0075)'),
      Product('tea', 'Чай зелёный'),
    ];
    for (final text in [
      'Сколько гороха?',
      'Сколько горошка?',
      'Остаток зелёного гороха',
    ]) {
      expect(
        matchVoiceStockProducts(text, products).map((product) => product.id),
        ['p11', 'p43', 'p75'],
      );
    }
    expect(
      matchVoiceStockProducts('Сколько гороха?', const [
        ...products,
        Product('dried', 'Горох колотый'),
      ]).single.id,
      'dried',
    );
  });
}
