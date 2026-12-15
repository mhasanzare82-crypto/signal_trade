import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/market_candle.dart';

/// Read-only OHLC history for supported public futures venues.
class MarketCandleService {
  MarketCandleService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<MarketCandle>> fetch({
    required String source,
    required String symbol,
    String interval = '1m',
    int limit = 120,
  }) async {
    switch (source) {
      case 'Binance':
        return _fetchBinance(symbol, interval, limit);
      case 'LBank':
        return _fetchLbank(symbol, interval, limit);
      default:
        throw UnsupportedError('این منبع فعلاً تاریخچه کندلی عمومی ندارد.');
    }
  }

  Future<List<MarketCandle>> _fetchBinance(
    String symbol,
    String interval,
    int limit,
  ) async {
    final uri = Uri.https('fapi.binance.com', '/fapi/v1/klines', {
      'symbol': symbol.toUpperCase(),
      'interval': interval,
      'limit': '$limit',
    });
    final response = await _client.get(uri, headers: const {
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Binance OHLC HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) throw const FormatException('پاسخ کندل Binance معتبر نیست.');
    final candles = <MarketCandle>[];
    for (final row in decoded) {
      if (row is! List || row.length < 6) continue;
      final timestamp = int.tryParse('${row[0]}');
      final open = double.tryParse('${row[1]}');
      final high = double.tryParse('${row[2]}');
      final low = double.tryParse('${row[3]}');
      final close = double.tryParse('${row[4]}');
      final volume = double.tryParse('${row[5]}') ?? 0;
      if (timestamp == null || open == null || high == null || low == null || close == null) continue;
      if (![open, high, low, close, volume].every((v) => v.isFinite) || low <= 0 || high < low) continue;
      candles.add(MarketCandle(
        time: DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true).toLocal(),
        open: open, high: high, low: low, close: close, volume: volume,
      ));
    }
    if (candles.isEmpty) throw const FormatException('Binance کندل معتبری برنگرداند.');
    return candles;
  }

  Future<List<MarketCandle>> _fetchLbank(
    String symbol,
    String interval,
    int limit,
  ) async {
    final uri = Uri.https('openapi.lbank.com', '/api/v3/market/kline');
    final timestampNs = DateTime.now().microsecondsSinceEpoch * 1000;
    final response = await _client.post(
      uri,
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'ex-timestamp': '$timestampNs',
      },
      body: jsonEncode({
        'category': 'linear',
        'symbol': symbol.toUpperCase(),
        'interval': interval,
        'limit': limit,
      }),
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw Exception('LBank OHLC HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['code'] != 200) {
      throw const FormatException('پاسخ کندل LBank معتبر نیست.');
    }
    final data = decoded['data'];
    final rows = data is Map<String, dynamic> ? data['list'] : null;
    if (rows is! List) throw const FormatException('فهرست کندل LBank موجود نیست.');
    final candles = <MarketCandle>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) continue;
      final timestamp = int.tryParse('${row['timestamp']}');
      final open = double.tryParse('${row['open']}');
      final high = double.tryParse('${row['high']}');
      final low = double.tryParse('${row['low']}');
      final close = double.tryParse('${row['close']}');
      final volume = double.tryParse('${row['qty']}') ?? 0;
      if (timestamp == null || open == null || high == null || low == null || close == null) continue;
      if (![open, high, low, close, volume].every((v) => v.isFinite) || low <= 0 || high < low) continue;
      candles.add(MarketCandle(
        time: DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true).toLocal(),
        open: open, high: high, low: low, close: close, volume: volume,
      ));
    }
    if (candles.isEmpty) throw const FormatException('LBank کندل معتبری برنگرداند.');
    candles.sort((a, b) => a.time.compareTo(b.time));
    return candles;
  }

  void dispose() => _client.close();
}
