import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/crypto_quote.dart';

class LbankFuturesService {
  LbankFuturesService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static final Uri _endpoint = Uri.https('openapi.lbank.com', '/api/v3/market/tickers-full');

  Future<List<String>> fetchSymbols() async {
    final response = await _requestTickers();
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['code'] != 200) {
      throw const FormatException('پاسخ فهرست نمادهای LBank معتبر نیست.');
    }
    final data = decoded['data'];
    final rows = data is Map<String, dynamic> ? data['list'] : null;
    if (rows is! List) {
      throw const FormatException('فهرست قراردادهای LBank موجود نیست.');
    }
    return rows
        .whereType<Map<String, dynamic>>()
        .map((row) => row['s'])
        .whereType<String>()
        .map((symbol) => symbol.toUpperCase())
        .where((symbol) => symbol.endsWith('USDT'))
        .toSet()
        .toList()
      ..sort();
  }

  Future<http.Response> _requestTickers() async {
    final timestampNs = DateTime.now().microsecondsSinceEpoch * 1000;
    final response = await _client.post(
      _endpoint,
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'ex-timestamp': '$timestampNs',
      },
      body: jsonEncode({'category': 'linear'}),
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw Exception('LBank HTTP ${response.statusCode}');
    }
    return response;
  }

  Future<List<CryptoQuote>> fetchAll() async {
    final response = await _requestTickers();
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['code'] != 200) throw const FormatException('پاسخ LBank معتبر نیست.');
    final data = decoded['data'];
    final rows = data is Map<String, dynamic> ? data['list'] : null;
    if (rows is! List) throw const FormatException('فهرست قراردادهای LBank موجود نیست.');
    final receivedAt = DateTime.now();
    return rows.whereType<Map<String, dynamic>>().where((row) => row['s'] is String && (row['s'] as String).toUpperCase().endsWith('USDT')).map((row) {
      final symbol = '${row['s']}'.toUpperCase();
      final price = double.tryParse('${row['c']}');
      if (price == null || !price.isFinite || price <= 0) return null;
      final mark = double.tryParse('${row['m']}');
      final millis = int.tryParse('${row['t']}');
      return CryptoQuote(symbol: symbol, price: price, markPrice: mark, exchange: 'LBank', updatedAt: millis == null ? receivedAt : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal());
    }).whereType<CryptoQuote>().toList();
  }
  void dispose() => _client.close();
}
