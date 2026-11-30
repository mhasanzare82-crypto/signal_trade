import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/crypto_quote.dart';

/// Public, read-only Deriv market-data client. No account token or App ID is used.
class DerivMarketService {
  static final Uri _endpoint = Uri.parse(
    'wss://api.derivws.com/trading/v1/options/ws/public',
  );

  Future<List<String>> fetchSymbols() async {
    final response = await _request(
      {'active_symbols': 'brief', 'req_id': 1},
      'active_symbols',
    );
    final rows = response['active_symbols'];
    if (rows is! List) {
      throw const FormatException('Deriv symbol list is missing.');
    }
    return rows
        .whereType<Map<String, dynamic>>()
        .map((row) => row['symbol'])
        .whereType<String>()
        .where((symbol) => symbol.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  Future<CryptoQuote> fetchQuote(String symbol) async {
    final response = await _request(
      {'ticks': symbol, 'req_id': 2},
      'tick',
    );
    final tick = response['tick'];
    if (tick is! Map<String, dynamic>) {
      throw const FormatException('Deriv tick payload is missing.');
    }
    final price = (tick['quote'] as num?)?.toDouble();
    if (price == null || !price.isFinite || price <= 0) {
      throw const FormatException('Deriv returned an invalid quote.');
    }
    final epoch = (tick['epoch'] as num?)?.toInt();
    return CryptoQuote(
      symbol: symbol,
      price: price,
      exchange: 'Deriv',
      updatedAt: epoch == null
          ? DateTime.now()
          : DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true)
              .toLocal(),
    );
  }

  Future<Map<String, dynamic>> _request(
    Map<String, Object?> request,
    String expectedType,
  ) async {
    final socket = await WebSocket.connect(_endpoint.toString())
        .timeout(const Duration(seconds: 15));
    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<dynamic> subscription;
    subscription = socket.listen(
      (raw) {
        try {
          final decoded = jsonDecode(raw as String);
          if (decoded is! Map<String, dynamic>) return;
          if (decoded['error'] is Map<String, dynamic>) {
            final error = decoded['error'] as Map<String, dynamic>;
            if (!completer.isCompleted) {
              completer.completeError(
                HttpException('${error['message'] ?? 'Deriv API error'}'),
              );
            }
            return;
          }
          if (decoded['msg_type'] == expectedType &&
              !completer.isCompleted) {
            completer.complete(decoded);
          }
        } catch (error) {
          if (!completer.isCompleted) completer.completeError(error);
        }
      },
      onError: (Object error) {
        if (!completer.isCompleted) completer.completeError(error);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            const SocketException('Deriv WebSocket closed before response.'),
          );
        }
      },
      cancelOnError: true,
    );

    try {
      socket.add(jsonEncode(request));
      return await completer.future.timeout(const Duration(seconds: 20));
    } finally {
      await subscription.cancel();
      await socket.close();
    }
  }

  void dispose() {}
}

/// Public biquote REST client. Read-only endpoints require no API key.
class BiquoteMarketService {
  BiquoteMarketService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  static final Uri _base = Uri.https('biquote.io', '');

  Future<List<String>> fetchSymbols() async {
    final response = await _client
        .get(_base.replace(path: '/api/active'),
            headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('biquote HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const FormatException('biquote active-symbol response is invalid.');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map((row) => row['name'])
        .whereType<String>()
        .where((symbol) => symbol.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  Future<CryptoQuote> fetchQuote(String symbol) async {
    final uri = _base.replace(
      path: '/api/$symbol',
      queryParameters: const {'allowStale': 'false'},
    );
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('biquote HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('biquote tick response is invalid.');
    }
    final mid = (decoded['mid'] as num?)?.toDouble();
    if (mid == null || !mid.isFinite || mid <= 0) {
      throw const FormatException('biquote returned an invalid mid price.');
    }
    final timestampValue = decoded['timestamp'];
    DateTime? timestamp;
    if (timestampValue is String) {
      timestamp = DateTime.tryParse(timestampValue);
    } else if (timestampValue is num) {
      final value = timestampValue.toInt();
      timestamp = DateTime.fromMillisecondsSinceEpoch(
        value < 1000000000000 ? value * 1000 : value,
        isUtc: true,
      );
    }
    return CryptoQuote(
      symbol: symbol,
      price: mid,
      exchange: 'biquote',
      updatedAt: timestamp?.toLocal() ?? DateTime.now(),
    );
  }

  void dispose() => _client.close();
}
