import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:free_my_finance/card_catalog.dart';

void main() {
  test('server card catalog has 782 valid records and all five fields', () {
    final file = File('server/card_catalog.json');
    expect(file.existsSync(), isTrue);
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final catalog = CardCatalog.fromObjects(data['cards'] as List);
    expect(catalog.cards, hasLength(782));
    expect(catalog.cards.map((e) => e.id).toSet(), hasLength(782));
    for (final field in CardField.values) {
      expect(catalog.options(field, {}), isNotEmpty);
    }
    expect(
      catalog.cards.every((e) => Uri.parse(e.imageUrl).scheme == 'https'),
      isTrue,
    );
  });
}
