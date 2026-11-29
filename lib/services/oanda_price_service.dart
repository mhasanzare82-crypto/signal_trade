import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/market_price.dart';
import 'oanda_config_store.dart';

class OandaPriceService {
  OandaPriceService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  bool _disposed = false;

  Uri _streamUri(OandaConfig config) {
    final host = config.environment == OandaEnvironment.live
        ? 'stream-fxtrade.oanda.com'
        : 'stream-fxpractice.oanda.com';
    return Uri.https(
      host,
      '/v3/accounts/${Uri.encodeComponent(config.accountId)}/pricing/stream',
      const {'instruments': 'XAU_USD', 'snapshot': 'true'},
    );
  }

  Stream<PriceStreamEvent> watchGold(OandaConfig config) async* {
    var retryDelay = const Duration(seconds: 2);
    while (!_disposed) {
      try {
        final request = http.Request('GET', _streamUri(config))
          ..headers['Authorization'] = 'Bearer ${config.token}'
          ..headers['Accept'] = 'application/octet-stream'
          ..headers['Connection'] = 'keep-alive';

        final response = await _client.send(request).timeout(
          const Duration(seconds: 20),
        );
        if (response.statusCode != 200) {
          final body = await response.stream.bytesToString();
          throw OandaApiException(
            response.statusCode,
            _extractError(body),
          );
        }

        retryDelay = const Duration(seconds: 2);
        await for (final line in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
          if (_disposed || line.trim().isEmpty) continue;
          final decoded = jsonDecode(line) as Map<String, dynamic>;
          if (decoded['type'] == 'HEARTBEAT') continue;
          if (decoded['type'] == 'PRICE' || decoded.containsKey('bids')) {
            yield PriceStreamEvent.price(MarketPrice.fromJson(decoded));
          }
        }
        if (!_disposed) {
          yield const PriceStreamEvent.status(
            'ارتباط قیمت قطع شد؛ تلاش برای اتصال مجدد…',
            reconnecting: true,
          );
        }
      } catch (error) {
        if (_disposed) break;
        yield PriceStreamEvent.status(_friendlyError(error), reconnecting: true);
      }
      if (!_disposed) {
        await Future<void>.delayed(retryDelay);
        final nextSeconds = (retryDelay.inSeconds * 2).clamp(2, 30).toInt();
        retryDelay = Duration(seconds: nextSeconds);
      }
    }
  }

  String _extractError(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      return (json['errorMessage'] ?? json['errorCode'] ?? body).toString();
    } catch (_) {
      return body.isEmpty ? 'پاسخ نامعتبر از OANDA' : body;
    }
  }

  String _friendlyError(Object error) {
    if (error is OandaApiException) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        return 'توکن یا دسترسی حساب OANDA معتبر نیست.';
      }
      if (error.statusCode == 400 || error.statusCode == 404) {
        return 'حساب یا نماد XAU_USD در این محیط در دسترس نیست: ${error.message}';
      }
      return 'خطای OANDA (${error.statusCode}): ${error.message}';
    }
    if (error is TimeoutException) return 'پاسخ OANDA دیر رسید؛ اتصال دوباره امتحان می‌شود.';
    return 'اتصال برقرار نشد: $error';
  }

  void dispose() {
    _disposed = true;
    _client.close();
  }
}

class OandaApiException implements Exception {
  const OandaApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;
}
