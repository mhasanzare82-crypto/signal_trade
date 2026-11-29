import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/market_price.dart';

class XausPriceService {
  XausPriceService({http.Client? client}) : _client = client ?? http.Client();
  static const _endpoint = 'https://xaus.com/api/v1/spot?compact=1';
  static const _pollInterval = Duration(seconds: 60);
  final http.Client _client;
  bool _disposed = false;

  Stream<PriceStreamEvent> watchGold() async* {
    while (!_disposed) {
      try {
        final response = await _client.get(Uri.parse(_endpoint),
          headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          throw XausApiException(response.statusCode);
        }
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final price = MarketPrice.fromJson(json);
        final age = DateTime.now().difference(price.time);
        if (!price.isFresh || age.isNegative || age > const Duration(seconds: 90)) {
          yield const PriceStreamEvent.status('قیمت دریافتی قدیمی است؛ تا دریافت داده تازه هشدار صادر نمی‌شود.');
        } else {
          yield PriceStreamEvent.price(price);
        }
      } catch (error) {
        if (_disposed) break;
        yield PriceStreamEvent.status(_friendlyError(error));
      }
      if (!_disposed) await Future<void>.delayed(_pollInterval);
    }
  }

  String _friendlyError(Object error) {
    if (error is XausApiException) return 'خطای سرویس XAUS (${error.statusCode}). دریافت دوباره انجام می‌شود.';
    if (error is TimeoutException) return 'پاسخ XAUS دیر رسید؛ دریافت دوباره انجام می‌شود.';
    return 'دریافت قیمت ناموفق بود: $error';
  }

  void dispose() { _disposed = true; _client.close(); }
}
class XausApiException implements Exception {
  const XausApiException(this.statusCode);
  final int statusCode;
}
