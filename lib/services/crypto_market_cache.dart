import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/crypto_quote.dart';

/// Persists exchange symbol catalogs, the last known quotes and the user's
/// current selection so the search remains useful after an app restart.
class CryptoMarketCache {
  static const _binanceKey = 'crypto_cache_binance_quotes_v1';
  static const _lbankKey = 'crypto_cache_lbank_quotes_v1';
  static const _lbankSymbolsKey = 'crypto_cache_lbank_symbols_v1';
  static const _selectedSourceKey = 'crypto_selected_source_v1';
  static const _selectedSymbolKey = 'crypto_selected_symbol_v1';
  static const _derivKey = 'crypto_cache_deriv_quotes_v1';
  static const _biquoteKey = 'crypto_cache_biquote_quotes_v1';
  static const _derivSymbolsKey = 'crypto_cache_deriv_symbols_v1';
  static const _biquoteSymbolsKey = 'crypto_cache_biquote_symbols_v1';

  Future<String?> loadSelectedSymbol() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_selectedSymbolKey);
  }

  Future<void> saveSelectedSymbol(String symbol) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selectedSymbolKey, symbol);
  }

  Future<String?> loadSelectedSource() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_selectedSourceKey);
  }

  Future<void> saveSelectedSource(String source) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selectedSourceKey, source);
  }

  Future<void> clearSelectedSource() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_selectedSourceKey);
  }

  Future<void> clearSelectedSymbol() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_selectedSymbolKey);
  }

  Future<List<String>> loadLbankSymbols() => _loadSymbols(_lbankSymbolsKey);
  Future<void> saveLbankSymbols(List<String> symbols) =>
      _saveSymbols(_lbankSymbolsKey, symbols);

  Future<List<String>> loadDerivSymbols() => _loadSymbols(_derivSymbolsKey);
  Future<List<String>> loadBiquoteSymbols() => _loadSymbols(_biquoteSymbolsKey);
  Future<void> saveDerivSymbols(List<String> symbols) =>
      _saveSymbols(_derivSymbolsKey, symbols);
  Future<void> saveBiquoteSymbols(List<String> symbols) =>
      _saveSymbols(_biquoteSymbolsKey, symbols);

  Future<List<String>> _loadSymbols(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key) ?? const [];
  }

  Future<void> _saveSymbols(String key, List<String> symbols) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, symbols);
  }

  Future<List<CryptoQuote>> loadDerivQuotes() => _loadQuotes(_derivKey);
  Future<List<CryptoQuote>> loadBiquoteQuotes() => _loadQuotes(_biquoteKey);
  Future<void> saveDerivQuotes(List<CryptoQuote> quotes) =>
      _saveQuotes(_derivKey, quotes);
  Future<void> saveBiquoteQuotes(List<CryptoQuote> quotes) =>
      _saveQuotes(_biquoteKey, quotes);

  Future<List<CryptoQuote>> loadBinanceQuotes() => _loadQuotes(_binanceKey);
  Future<List<CryptoQuote>> loadLbankQuotes() => _loadQuotes(_lbankKey);

  Future<void> saveBinanceQuotes(List<CryptoQuote> quotes) =>
      _saveQuotes(_binanceKey, quotes);

  Future<void> saveLbankQuotes(List<CryptoQuote> quotes) =>
      _saveQuotes(_lbankKey, quotes);

  Future<List<CryptoQuote>> _loadQuotes(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(_quoteFromJson)
          .whereType<CryptoQuote>()
          .toList(growable: false);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  Future<void> _saveQuotes(String key, List<CryptoQuote> quotes) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = quotes.map(_quoteToJson).toList(growable: false);
    await prefs.setString(key, jsonEncode(encoded));
  }

  Map<String, Object?> _quoteToJson(CryptoQuote quote) => {
        'symbol': quote.symbol,
        'price': quote.price,
        'exchange': quote.exchange,
        'updatedAt': quote.updatedAt.millisecondsSinceEpoch,
        'markPrice': quote.markPrice,
      };

  CryptoQuote? _quoteFromJson(Map<String, dynamic> json) {
    final symbol = json['symbol'];
    final price = (json['price'] as num?)?.toDouble();
    final exchange = json['exchange'];
    final updatedAt = json['updatedAt'];
    if (symbol is! String ||
        price == null ||
        !price.isFinite ||
        price <= 0 ||
        exchange is! String ||
        updatedAt is! num) {
      return null;
    }
    final markPrice = (json['markPrice'] as num?)?.toDouble();
    return CryptoQuote(
      symbol: symbol,
      price: price,
      exchange: exchange,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt.toInt()),
      markPrice: markPrice,
    );
  }
}
