import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/remote_rates.dart';

void main() {
  test(
    'fetches all rates via POST, rounds precisely, returns source update time',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        final from = r.bodyFields['from'];
        return http.Response(
          jsonEncode({
            'code': 200,
            'from': from,
            'to': 'CNY',
            'money': '1',
            'rate': from == 'HKD' ? '0.8521426568435' : '7.1234567',
            'uptime': '2026-11-05 08:00:01',
          }),
          200,
        );
      });
      final result = await RemoteRateClient(client)
          .fetch('12345678', 'private-key');
      expect(result.rates['HKD'], 852143);
      expect(result.rates['USD'], 7123457);
      expect(result.providerTime, '2026-11-05 08:00:01');
      expect(requests, hasLength(4));
      for (final r in requests) {
        expect(r.method, 'POST');
        expect(r.url.query, isEmpty);
        expect(r.bodyFields['money'], '1');
      }
    },
  );
  test('rejects service errors and mismatched currencies', () async {
    final client = MockClient(
      (r) async => http.Response(
        jsonEncode({
          'code': 200,
          'from': 'BAD',
          'to': 'CNY',
          'rate': '1',
          'uptime': '2026-11-05 08:00:01',
        }),
        200,
      ),
    );
    await expectLater(
      RemoteRateClient(client).fetch('12345678', 'key'),
      throwsFormatException,
    );
  });

  test('fetchFromServer parses compact daily server rates JSON', () async {
    final client = MockClient((r) async {
      expect(r.method, 'GET');
      expect(r.url.path, '/api/v1/rates');
      return http.Response(
        jsonEncode({
          'ok': true,
          'base': 'CNY',
          'rates': {
            'HKD': 923456,
            'USD': 7250123,
            'EUR': 7850456,
            'GBP': 9180789,
          },
          'provider_time': '2026-12-25 08:00:00',
          'source': 'open_er_api',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final res = await RemoteRateClient(
      client,
    ).fetchFromServer('http://example.invalid:4433/');
    expect(res.rates['HKD'], 923456);
    expect(res.rates['USD'], 7250123);
    expect(res.providerTime, '2026-12-25 08:00:00');
  });

  test('Ledger saves and restores server exchange rates cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.setManualRates(
      {'USD': 7250123, 'HKD': 923456},
      source: 'server',
      providerTime: '2026-12-29 08:00:00',
    );
    expect(ledger.rateSource, 'server');
    expect(ledger.rateProviderTime, '2026-12-29 08:00:00');
    expect(ledger.manualRates['USD'], 7250123);

    final backup = ledger.exportBackup();
    await ledger.restoreBackup(backup);
    expect(ledger.rateSource, 'server');
    expect(ledger.rateProviderTime, '2026-12-29 08:00:00');
    expect(ledger.manualRates['HKD'], 923456);
  });
}
