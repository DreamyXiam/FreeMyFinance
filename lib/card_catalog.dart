import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync.dart';

enum CardField { brand, country, issuer, type, level }

extension CardFieldName on CardField {
  String get label => switch (this) {
    CardField.brand => '卡组织',
    CardField.country => '国家代码',
    CardField.issuer => '发行方',
    CardField.type => '卡类型',
    CardField.level => '等级',
  };
}

String cardFieldDisplay(CardField field, String value) {
  if (field == CardField.type) {
    return switch (value) {
      'Debit' => '借记卡',
      'Credit' => '信用卡',
      'Prepaid' => '预付卡',
      'Charge' => '签账卡',
      _ => value,
    };
  }
  return value;
}

class CardArtwork {
  final String id,
      brand,
      country,
      issuer,
      type,
      level,
      name,
      imageUrl,
      previewUrl;
  const CardArtwork({
    required this.id,
    required this.brand,
    required this.country,
    required this.issuer,
    required this.type,
    required this.level,
    required this.name,
    required this.imageUrl,
    required this.previewUrl,
  });
  factory CardArtwork.fromJson(Map<String, dynamic> j) => CardArtwork(
    id: j['id'],
    brand: j['brand'],
    country: j['country'],
    issuer: j['issuer'],
    type: j['type'],
    level: j['level'],
    name: j['name'],
    imageUrl: j['imageUrl'],
    previewUrl: j['previewUrl'],
  );
  String field(CardField f) => switch (f) {
    CardField.brand => brand,
    CardField.country => country,
    CardField.issuer => issuer,
    CardField.type => type,
    CardField.level => level,
  };
}

class CardCatalog {
  final List<CardArtwork> cards;
  CardCatalog._(this.cards);
  factory CardCatalog.fromObjects(List<dynamic> values) => CardCatalog._(
    values
        .map((x) => CardArtwork.fromJson(Map<String, dynamic>.from(x as Map)))
        .toList(),
  );
  static const _remoteCacheKey = 'remote_card_catalog_v1';

  static Future<CardCatalog> load() async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/card_catalog.json'),
    ) as Map<String, dynamic>;
    return CardCatalog.fromObjects(data['cards'] as List);
  }

  static Future<CardCatalog> loadWithRemote({
    http.Client? client,
    String? serverUrl,
  }) async {
    final bundled = await load();
    List<CardArtwork> remote = const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      var base = (serverUrl ?? prefs.getString('cloud_sync_server_url_v1') ?? '')
          .trim();
      if (base.isEmpty) {
        base = defaultCloudSyncServerUrl;
      }
      while (base.endsWith('/')) {
        base = base.substring(0, base.length - 1);
      }
      final httpClient = client ?? http.Client();
      try {
        final resp = await httpClient
            .get(Uri.parse('$base/api/v1/cards'))
            .timeout(const Duration(seconds: 5));
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          if (decoded is Map<String, dynamic> && decoded['cards'] is List) {
            final validRaw = <Map<String, dynamic>>[];
            for (final item in decoded['cards'] as List) {
              if (item is Map) {
                final m = Map<String, dynamic>.from(item);
                final img = (m['imageUrl'] as String? ?? '').trim();
                final uri = Uri.tryParse(img);
                if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
                  m['previewUrl'] =
                      (m['previewUrl'] as String? ?? '').trim().isNotEmpty
                      ? m['previewUrl']
                      : img;
                  validRaw.add(m);
                }
              }
            }
            await prefs.setString(_remoteCacheKey, jsonEncode(validRaw));
            remote = validRaw.map(CardArtwork.fromJson).toList();
          }
        }
      } finally {
        if (client == null) httpClient.close();
      }
      if (remote.isEmpty) {
        final cached = prefs.getString(_remoteCacheKey);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is List) {
            remote = decoded
                .whereType<Map>()
                .map((m) => CardArtwork.fromJson(Map<String, dynamic>.from(m)))
                .toList();
          }
        }
      }
    } catch (_) {
      // Remote catalog is best-effort; offline bundled catalog remains usable.
    }
    if (remote.isEmpty) return bundled;
    final seenIds = <String>{};
    final seenUrls = <String>{};
    final merged = <CardArtwork>[];
    for (final c in [...remote, ...bundled.cards]) {
      if (seenIds.add(c.id) && seenUrls.add(c.imageUrl)) {
        merged.add(c);
      }
    }
    return CardCatalog._(merged);
  }

  List<CardArtwork> filter(
    Map<CardField, String> filters, {
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return cards.where((a) {
      for (final e in filters.entries) {
        if (e.value.isNotEmpty && a.field(e.key) != e.value) return false;
      }
      return q.isEmpty ||
          [
            a.name,
            a.issuer,
            a.brand,
            a.country,
            a.type,
            a.level,
          ].any((v) => v.toLowerCase().contains(q));
    }).toList();
  }

  List<String> options(CardField field, Map<CardField, String> filters) {
    final others = Map<CardField, String>.from(filters)..remove(field);
    final values = filter(others)
        .map((a) => a.field(field))
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    values.sort();
    return values;
  }
}
