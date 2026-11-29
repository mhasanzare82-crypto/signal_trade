import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/crypto_quote.dart';

class BinanceFuturesService {
  BinanceFuturesService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static final Uri _endpoint = Uri.https('fapi.binance.com', '/fapi/v1/ticker/price');

  Future<List<CryptoQuote>> fetchAll() async {
    final response = await _client.get(_endpoint, headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('Binance HTTP ${response.statusCode}');
    final decoded = jsonDecode(response.body);
    if (decoded is! List) throw const FormatException('پاسخ Binance معتبر نیست.');
    final receivedAt = DateTime.now();
    return decoded.whereType<Map<String, dynamic>>().where((row) => row['symbol'] is String && (row['symbol'] as String).endsWith('USDT')).map((row) {
      final price = double.tryParse('${row['price']}');
      if (price == null || !price.isFinite || price <= 0) return null;
      final millis = int.tryParse('${row['time']}');
      return CryptoQuote(symbol: '${row['symbol']}', price: price, exchange: 'Binance', updatedAt: millis == null ? receivedAt : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal());
    }).whereType<CryptoQuote>().toList();
  }
  void dispose() => _client.close();
}
