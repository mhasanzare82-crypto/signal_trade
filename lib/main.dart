import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/crypto_quote.dart';
import 'models/market_price.dart';
import 'pages/price_alert_page.dart';
import 'services/binance_futures_service.dart';
import 'services/crypto_market_cache.dart';
import 'services/external_market_services.dart';
import 'services/lbank_futures_service.dart';
import 'services/xaus_price_service.dart';
import 'settings/market_settings.dart';
import 'widgets/home_asset_chart.dart';
import 'widgets/oanda_tradingview_chart.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SignalTradeApp());
}

class SignalTradeApp extends StatelessWidget {
  const SignalTradeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Signal Trade',
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF10151D),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF39C6A5),
            brightness: Brightness.dark,
            surface: const Color(0xFF1A222E),
          ),
          useMaterial3: true,
        ),
        home: const MarketHomePage(),
      );
}

class AssetSearchEntry {
  const AssetSearchEntry({required this.symbol, required this.source});
  final String symbol;
  final String source;
}

class MarketHomePage extends StatefulWidget {
  const MarketHomePage({super.key});

  @override
  State<MarketHomePage> createState() => _MarketHomePageState();
}

class _MarketHomePageState extends State<MarketHomePage> {
  final _goldService = XausPriceService();
  final _binance = BinanceFuturesService();
  final _lbank = LbankFuturesService();
  final _cache = CryptoMarketCache();
  final _deriv = DerivMarketService();
  final _biquote = BiquoteMarketService();
  static const _alertsChannel = MethodChannel('signal_trade/price_alerts');

  List<Map<String, dynamic>> _alertCards = [];
  bool _loadingAlertCards = true;

  StreamSubscription<PriceStreamEvent>? _goldSubscription;
  Timer? _refreshTimer;

  MarketPrice? _gold;
  List<CryptoQuote> _binanceQuotes = [];
  List<CryptoQuote> _lbankQuotes = [];
  List<String> _lbankSymbols = [];
  List<String> _derivSymbols = [];
  List<String> _biquoteSymbols = [];
  CryptoQuote? _derivQuote;
  CryptoQuote? _biquoteQuote;
  String? _selectedSymbol;
  String? _selectedSource;
  String? _chartSelectedSymbol;
  String? _chartSelectedSource;

  String _goldStatus = 'در حال اتصال به XAUS…';
  String _binanceStatus = 'در انتظار دریافت';
  String _lbankStatus = 'در انتظار دریافت';
  String _derivStatus = 'در انتظار دریافت';
  String _biquoteStatus = 'در انتظار دریافت';
  int _refreshSeconds = MarketSettings.defaultRefreshSeconds;
  bool _loadingBinance = false;
  bool _loadingLbank = false;
  bool _loadingDeriv = false;
  bool _loadingBiquote = false;

  List<AssetSearchEntry> get _assetEntries {
    final entries = <String, AssetSearchEntry>{};
    void add(String symbol, String source) {
      final normalized = symbol.trim().toUpperCase();
      if (normalized.isNotEmpty) {
        entries['$source|$normalized'] = AssetSearchEntry(symbol: normalized, source: source);
      }
    }
    for (final symbol in _lbankSymbols) { add(symbol, 'LBank'); }
    // OANDA instruments are searchable even when no OANDA account/API key exists.
    for (final symbol in const ['EURUSD', 'GBPUSD', 'USDJPY', 'AUDUSD', 'USDCAD', 'USDCHF', 'NZDUSD', 'EURGBP', 'EURJPY', 'GBPJPY', 'XAUUSD', 'XAGUSD']) { add(symbol, 'OANDA'); }
    for (final quote in _lbankQuotes) { add(quote.symbol, 'LBank'); }
    for (final symbol in _biquoteSymbols) { add(symbol, 'biquote'); }
    for (final quote in _binanceQuotes) { add(quote.symbol, 'Binance'); }
    for (final symbol in _derivSymbols) { add(_displayDerivSymbol(symbol), 'Deriv'); }
    final result = entries.values.toList()
      ..sort((left, right) {
        final bySymbol = left.symbol.compareTo(right.symbol);
        return bySymbol != 0 ? bySymbol : left.source.compareTo(right.source);
      });
    return result;
  }

  @override
  void initState() {
    super.initState();
    _restoreCacheAndStart();
    _loadAlertSymbols();
    _connectGold();
  }

  Future<void> _loadAlertSymbols() async {
    try {
      final raw = await _alertsChannel.invokeMethod<String>('getAllAlerts');
      final decoded = jsonDecode(raw ?? '[]');
      final alerts = decoded is List
          ? decoded
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
          : <Map<String, dynamic>>[];

      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final alert in alerts) {
        final symbol = (alert['symbol'] as String? ?? '').trim().toUpperCase();
        final source = (alert['source'] as String? ?? '').trim();
        if (symbol.isEmpty || source.isEmpty) continue;
        grouped.putIfAbsent('$source|$symbol', () => []).add(alert);
      }

      final cards = grouped.entries.map((entry) {
        final separator = entry.key.indexOf('|');
        final items = entry.value;
        return <String, dynamic>{
          'source': entry.key.substring(0, separator),
          'symbol': entry.key.substring(separator + 1),
          'totalCount': items.length,
          'enabledCount': items.where((item) => item['enabled'] == true).length,
        };
      }).toList()
        ..sort((left, right) {
          final bySymbol = (left['symbol'] as String).compareTo(right['symbol'] as String);
          return bySymbol != 0
              ? bySymbol
              : (left['source'] as String).compareTo(right['source'] as String);
        });

      if (!mounted) return;
      setState(() {
        _alertCards = cards;
        _loadingAlertCards = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAlertCards = false);
    }
  }

  Future<void> _openPriceAlerts(
    String symbol,
    String source, {
    double? currentPrice,
  }) async {
    final sourceSymbol = source == 'Deriv'
        ? (_derivSourceSymbolFor(symbol) ?? symbol)
        : symbol;
    final resolvedPrice = currentPrice ??
        switch (source) {
          'Binance' => _quoteFor(_binanceQuotes, symbol)?.price,
          'LBank' => _quoteFor(_lbankQuotes, symbol)?.price,
          'Deriv' => _selectedSymbol == symbol ? _derivQuote?.price : null,
          'biquote' => _selectedSymbol == symbol ? _biquoteQuote?.price : null,
          _ => null,
        };

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PriceAlertPage(
          symbol: symbol,
          source: source,
          sourceSymbol: sourceSymbol,
          currentPrice: resolvedPrice,
        ),
      ),
    );
    await _loadAlertSymbols();
  }

  Widget _alertSymbolCard(Map<String, dynamic> item) {
    final symbol = item['symbol'] as String;
    final source = item['source'] as String;
    final totalCount = item['totalCount'] as int;
    final enabledCount = item['enabledCount'] as int;
    final status = enabledCount == 0
        ? 'همه هشدارها غیرفعال'
        : '$enabledCount از $totalCount هشدار فعال';
    return Card(
      color: const Color(0xFF1A222E),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _openPriceAlerts(symbol, source),
        leading: const CircleAvatar(
          backgroundColor: Color(0x2639C6A5),
          child: Icon(Icons.notifications_active_outlined, color: Color(0xFF39C6A5)),
        ),
        title: Text(symbol, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '$source · $totalCount هشدار ثبت‌شده · $status',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
      ),
    );
  }

  Future<void> _restoreCacheAndStart() async {
    final results = await Future.wait<Object?>([
      MarketSettings.loadRefreshSeconds(),
      _cache.loadBinanceQuotes(),
      _cache.loadLbankQuotes(),
      _cache.loadSelectedSymbol(),
      _cache.loadSelectedSource(),
      _cache.loadLbankSymbols(),
      _cache.loadDerivSymbols(),
      _cache.loadBiquoteSymbols(),
      _cache.loadDerivQuotes(),
      _cache.loadBiquoteQuotes(),
    ]);

    if (!mounted) return;

    final seconds = results[0] as int;
    final binanceQuotes = results[1] as List<CryptoQuote>;
    final lbankQuotes = results[2] as List<CryptoQuote>;
    final savedSymbol = results[3] as String?;
    final savedSource = results[4] as String?;
    final lbankSymbols = results[5] as List<String>;
    final derivSymbols = results[6] as List<String>;
    final biquoteSymbols = results[7] as List<String>;
    final derivQuotes = results[8] as List<CryptoQuote>;
    final biquoteQuotes = results[9] as List<CryptoQuote>;

    setState(() {
      _refreshSeconds = seconds;
      _binanceQuotes = binanceQuotes;
      _lbankQuotes = lbankQuotes;
      _lbankSymbols = lbankSymbols;
      _selectedSource = savedSource;
      _derivSymbols = derivSymbols;
      _biquoteSymbols = biquoteSymbols;
      _derivQuote = _quoteFor(derivQuotes, savedSymbol);
      _biquoteQuote = _quoteFor(biquoteQuotes, savedSymbol);
      if (savedSymbol != null && savedSymbol.isNotEmpty) {
        _selectedSymbol = savedSymbol.toUpperCase();
      }
      if (binanceQuotes.isNotEmpty) {
        _binanceStatus = 'اطلاعات ذخیره‌شده · ${binanceQuotes.length} نماد';
      }
      if (lbankSymbols.isNotEmpty) {
        _lbankStatus = 'اطلاعات ذخیره‌شده · ${lbankSymbols.length} نماد';
      } else if (lbankQuotes.isNotEmpty) {
        _lbankStatus = 'اطلاعات ذخیره‌شده · ${lbankQuotes.length} نماد';
      }
      if (derivSymbols.isNotEmpty) {
        _derivStatus = 'اطلاعات ذخیره‌شده · ${derivSymbols.length} نماد';
      }
      if (biquoteSymbols.isNotEmpty) {
        _biquoteStatus = 'اطلاعات ذخیره‌شده · ${biquoteSymbols.length} نماد';
      }
    });

    await _refreshCrypto();
    if (!mounted) return;
    _scheduleRefresh();
  }

  void _connectGold() {
    _goldSubscription = _goldService.watchGold().listen((event) {
      if (!mounted) return;
      setState(() {
        if (event.price != null) {
          _gold = event.price;
          _goldStatus = 'متصل · XAUS';
        } else {
          _goldStatus = event.error ?? 'خطا در دریافت طلا';
        }
      });
    });
  }

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      Duration(seconds: _refreshSeconds),
      (_) => _refreshCrypto(),
    );
  }

  Future<void> _refreshCrypto() async {
    if (_loadingBinance || _loadingLbank) return;
    if (mounted) {
      setState(() {
        _loadingBinance = true;
        _loadingLbank = true;
      });
    }
    await Future.wait([
      _refreshBinance(),
      _refreshLbank(),
      _refreshDeriv(),
      _refreshBiquote(),
    ]);
  }

  String _displayDerivSymbol(String symbol) {
    final upper = symbol.toUpperCase();
    return upper.startsWith('FRX') ? upper.substring(3) : upper;
  }

  String? _derivSourceSymbolFor(String selected) {
    for (final sourceSymbol in _derivSymbols) {
      if (_displayDerivSymbol(sourceSymbol) == selected.toUpperCase()) {
        return sourceSymbol;
      }
    }
    return null;
  }

  Future<void> _refreshDeriv() async {
    if (mounted) setState(() => _loadingDeriv = true);
    try {
      final symbols = await _deriv.fetchSymbols();
      CryptoQuote? quote;
      final selected = _selectedSymbol;
      String? sourceSymbol;
      if (selected != null) {
        for (final item in symbols) {
          if (_displayDerivSymbol(item) == selected) {
            sourceSymbol = item;
            break;
          }
        }
      }
      if (selected != null && sourceSymbol != null) {
        final received = await _deriv.fetchQuote(sourceSymbol);
        quote = CryptoQuote(
          symbol: selected,
          price: received.price,
          exchange: received.exchange,
          updatedAt: received.updatedAt,
        );
      }
      await _cache.saveDerivSymbols(symbols);
      if (quote != null) await _cache.saveDerivQuotes([quote]);
      if (!mounted) return;
      setState(() {
        _derivSymbols = symbols;
        _derivQuote = quote;
        _derivStatus = 'متصل · ${symbols.length} نماد';
      });
    } catch (error) {
      if (mounted) setState(() => _derivStatus = 'خطا در دریافت Deriv');
    } finally {
      if (mounted) setState(() => _loadingDeriv = false);
    }
  }

  Future<void> _refreshBiquote() async {
    if (mounted) setState(() => _loadingBiquote = true);
    try {
      final symbols = await _biquote.fetchSymbols();
      CryptoQuote? quote;
      final selected = _selectedSymbol;
      if (selected != null && symbols.contains(selected)) {
        quote = await _biquote.fetchQuote(selected);
      }
      await _cache.saveBiquoteSymbols(symbols);
      if (quote != null) await _cache.saveBiquoteQuotes([quote]);
      if (!mounted) return;
      setState(() {
        _biquoteSymbols = symbols;
        _biquoteQuote = quote;
        _biquoteStatus = 'متصل · ${symbols.length} نماد';
      });
    } catch (error) {
      if (mounted) setState(() => _biquoteStatus = 'خطا در دریافت biquote');
    } finally {
      if (mounted) setState(() => _loadingBiquote = false);
    }
  }

  Future<void> _refreshExternalQuotes() async {
    final symbol = _selectedSymbol;
    if (symbol == null) return;
    final tasks = <Future<void>>[];
    final derivSourceSymbol = _derivSourceSymbolFor(symbol);
    if (derivSourceSymbol != null) {
      tasks.add(() async {
        try {
          final received = await _deriv.fetchQuote(derivSourceSymbol);
          final quote = CryptoQuote(
            symbol: symbol,
            price: received.price,
            exchange: received.exchange,
            updatedAt: received.updatedAt,
          );
          await _cache.saveDerivQuotes([quote]);
          if (mounted && _selectedSymbol == symbol) {
            setState(() => _derivQuote = quote);
          }
        } catch (_) {
          if (mounted) setState(() => _derivQuote = null);
        }
      }());
    }
    if (_biquoteSymbols.contains(symbol)) {
      tasks.add(() async {
        try {
          final quote = await _biquote.fetchQuote(symbol);
          await _cache.saveBiquoteQuotes([quote]);
          if (mounted && _selectedSymbol == symbol) {
            setState(() => _biquoteQuote = quote);
          }
        } catch (_) {
          if (mounted) setState(() => _biquoteQuote = null);
        }
      }());
    }
    await Future.wait(tasks);
  }

  Future<void> _refreshBinance() async {
    try {
      final quotes = await _binance.fetchAll();
      await _cache.saveBinanceQuotes(quotes);
      if (!mounted) return;
      setState(() {
        _binanceQuotes = quotes;
        _binanceStatus = 'متصل · ${quotes.length} نماد';
      });
    } catch (error) {
      if (mounted) setState(() => _binanceStatus = 'خطا در دریافت Binance');
    } finally {
      if (mounted) setState(() => _loadingBinance = false);
    }
  }

  Future<void> _refreshLbank() async {
    try {
      final symbols = await _lbank.fetchSymbols();
      await _cache.saveLbankSymbols(symbols);
      if (mounted) {
        setState(() {
          _lbankSymbols = symbols;
          _lbankStatus = 'فهرست به‌روز · ${symbols.length} نماد';
        });
      }
    } catch (_) {
      // Keep the last successful catalog after a temporary outage.
    }
    try {
      final quotes = await _lbank.fetchAll();
      await _cache.saveLbankQuotes(quotes);
      if (!mounted) return;
      setState(() {
        _lbankQuotes = quotes;
        _lbankStatus = 'متصل · ${_lbankSymbols.isNotEmpty ? _lbankSymbols.length : quotes.length} نماد';
      });
    } catch (error) {
      if (mounted) setState(() => _lbankStatus = 'خطا در دریافت LBank · فهرست ذخیره‌شده حفظ شد');
    } finally {
      if (mounted) setState(() => _loadingLbank = false);
    }
  }

  Future<void> _selectSymbol(AssetSearchEntry entry) async {
    final symbol = entry.symbol.trim().toUpperCase();
    if (symbol.isEmpty) return;
    setState(() {
      _selectedSymbol = symbol;
      _selectedSource = entry.source;
      _derivQuote = null;
      _biquoteQuote = null;
    });
    await _cache.saveSelectedSymbol(symbol);
    await _cache.saveSelectedSource(entry.source);
    await _refreshExternalQuotes();
  }

  Future<void> _clearAssetSelection() async {
    setState(() {
      _selectedSymbol = null;
      _selectedSource = null;
      _derivQuote = null;
      _biquoteQuote = null;
    });
    await _cache.clearSelectedSymbol();
    await _cache.clearSelectedSource();
  }

  Future<void> _changeRefresh(int seconds) async {
    await MarketSettings.saveRefreshSeconds(seconds);
    if (!mounted) return;
    setState(() => _refreshSeconds = seconds);
    _scheduleRefresh();
    await _refreshCrypto();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _goldSubscription?.cancel();
    _goldService.dispose();
    _binance.dispose();
    _lbank.dispose();
    _deriv.dispose();
    _biquote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final binanceQuote = _quoteFor(_binanceQuotes, _selectedSymbol);
    final lbankQuote = _quoteFor(_lbankQuotes, _selectedSymbol);
    final selectedQuote = switch (_selectedSource) {
      'Binance' => binanceQuote,
      'LBank' => lbankQuote,
      'Deriv' => _derivQuote,
      'biquote' => _biquoteQuote,
      _ => null,
    };
    final chartLiveQuote = switch (_chartSelectedSource) {
      'Binance' => _quoteFor(_binanceQuotes, _chartSelectedSymbol),
      'LBank' => _quoteFor(_lbankQuotes, _chartSelectedSymbol),
      'Deriv' => _chartSelectedSymbol == _selectedSymbol ? _derivQuote : null,
      'biquote' => _chartSelectedSymbol == _selectedSymbol ? _biquoteQuote : null,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Signal Trade',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'تنظیم فاصله به‌روزرسانی',
            onPressed: _showRefreshSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _refreshCrypto,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshCrypto,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _sectionTitle('اونس جهانی طلا', _goldStatus),
            _goldCard(),
            const SizedBox(height: 20),
            _sectionTitle('دارایی‌های دارای هشدار', '${_alertCards.length} نماد'),
            if (_loadingAlertCards)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_alertCards.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'هنوز برای هیچ نمادی هشداری ثبت نشده است.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              )
            else
              ..._alertCards.map(_alertSymbolCard),
            const SizedBox(height: 14),
            _sectionTitle(
              'USDT Futures',
              'به‌روزرسانی هر $_refreshSeconds ثانیه',
            ),
            Row(
              children: [
                Expanded(
                  child: _exchangeStatus(
                    'Binance',
                    _binanceStatus,
                    _loadingBinance,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _exchangeStatus(
                    'LBank',
                    _lbankStatus,
                    _loadingLbank,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _exchangeStatus('Deriv', _derivStatus, _loadingDeriv),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _exchangeStatus('biquote', _biquoteStatus, _loadingBiquote),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _assetSearch(),
            const SizedBox(height: 16),
            _sectionTitle('نمودار سریع دارایی', 'داده کندلی واقعی از صرافی انتخاب‌شده'),
            _homeChartSearch(),
            if (_chartSelectedSymbol != null && _chartSelectedSource == 'OANDA')
              OandaTradingViewChart(
                key: ValueKey('OANDA|${_chartSelectedSymbol}'),
                symbol: _chartSelectedSymbol!,
              )
            else if (_chartSelectedSymbol != null && _chartSelectedSource != null)
              HomeAssetChart(
                key: ValueKey('${_chartSelectedSource}|${_chartSelectedSymbol}'),
                symbol: _chartSelectedSymbol!,
                source: _chartSelectedSource!,
                livePrice: chartLiveQuote?.price,
              ),
            const SizedBox(height: 18),
            if (_selectedSymbol == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'نام دارایی را جست‌وجو و از نتایج انتخاب کنید.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              )
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openPriceAlerts(
                  _selectedSymbol!,
                  _selectedSource ?? 'Binance',
                  currentPrice: selectedQuote?.price,
                ),
                child: _selectedAssetCard(
                  _selectedSymbol!,
                  _selectedSource,
                  binanceQuote,
                  lbankQuote,
                  _derivQuote,
                  _biquoteQuote,
                ),
              ),
            const SizedBox(height: 14),
            const Text(
              'قیمت‌ها مربوط به آخرین معامله قراردادهای دائمی USDT هستند. '
              'قیمت‌های ذخیره‌شده در زمان قطع اینترنت ممکن است قدیمی باشند.',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _assetSearch() => Autocomplete<AssetSearchEntry>(
        key: ValueKey(_selectedSymbol ?? 'no-selected-symbol'),
        initialValue: TextEditingValue(text: _selectedSymbol ?? ''),
        displayStringForOption: (entry) => entry.symbol,
        optionsBuilder: (textEditingValue) {
          final query = textEditingValue.text.trim().toUpperCase();
          if (query.isEmpty) return const Iterable<AssetSearchEntry>.empty();
          return _assetEntries.where((entry) => entry.symbol.contains(query));
        },
        onSelected: _selectSymbol,
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8,
            color: const Color(0xFF202B39),
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final entry = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    title: Text(entry.symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('منبع: ${entry.source}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                    trailing: const Icon(Icons.north_west, size: 16),
                    onTap: () => onSelected(entry),
                  );
                },
              ),
            ),
          ),
        ),
        fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => TextField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'نام دارایی را وارد کنید؛ مثلاً BTC',
            helperText: _assetEntries.isEmpty
                ? 'پس از دریافت فهرست منابع، جست‌وجو فعال می‌شود.'
                : '${_assetEntries.length} نماد/منبع ذخیره‌شده',
            border: const OutlineInputBorder(),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'پاک کردن جست‌وجو',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      controller.clear();
                      focusNode.requestFocus();
                      _clearAssetSelection();
                    },
                  ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => onFieldSubmitted(),
        ),
      );

  Future<void> _selectChartAsset(AssetSearchEntry entry) async {
    final symbol = entry.symbol.trim().toUpperCase();
    if (symbol.isEmpty) return;
    setState(() {
      _chartSelectedSymbol = symbol;
      _chartSelectedSource = entry.source;
    });
  }

  Widget _homeChartSearch() => Autocomplete<AssetSearchEntry>(
        key: ValueKey('home-chart-${_chartSelectedSymbol ?? 'empty'}'),
        initialValue: TextEditingValue(text: _chartSelectedSymbol ?? ''),
        displayStringForOption: (entry) => entry.symbol,
        optionsBuilder: (textEditingValue) {
          final query = textEditingValue.text.trim().toUpperCase();
          if (query.isEmpty) return const Iterable<AssetSearchEntry>.empty();
          return _assetEntries.where((entry) => entry.symbol.contains(query));
        },
        onSelected: _selectChartAsset,
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8,
            color: const Color(0xFF202B39),
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final entry = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    title: Text(entry.symbol,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('منبع: ${entry.source}',
                      style: const TextStyle(color: Colors.white60, fontSize: 11)),
                    trailing: const Icon(Icons.north_west, size: 16),
                    onTap: () => onSelected(entry),
                  );
                },
              ),
            ),
          ),
        ),
        fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
            TextField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'برای نمایش نمودار، دارایی و صرافی را انتخاب کنید',
            helperText: _assetEntries.isEmpty
                ? 'پس از دریافت فهرست منابع، جست‌وجو فعال می‌شود.'
                : '${_assetEntries.length} نماد/منبع قابل جست‌وجو',
            border: const OutlineInputBorder(),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'پاک کردن انتخاب نمودار',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      controller.clear();
                      focusNode.requestFocus();
                      setState(() {
                        _chartSelectedSymbol = null;
                        _chartSelectedSource = null;
                      });
                    },
                  ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => onFieldSubmitted(),
        ),
      );

  CryptoQuote? _quoteFor(List<CryptoQuote> quotes, String? symbol) {
    if (symbol == null) return null;
    for (final quote in quotes) {
      if (quote.symbol.toUpperCase() == symbol.toUpperCase()) return quote;
    }
    return null;
  }

  Widget _selectedAssetCard(
    String symbol,
    String? selectedSource,
    CryptoQuote? binance,
    CryptoQuote? lbank,
    CryptoQuote? deriv,
    CryptoQuote? biquote,
  ) =>
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1A222E),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'دارایی انتخاب‌شده',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
                Text(
                  '$symbol · ${selectedSource ?? 'منبع نامشخص'}',
                  style: const TextStyle(
                    color: Color(0xFF39C6A5),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _exchangePrice('Binance', binance, _loadingBinance),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _exchangePrice('LBank', lbank, _loadingLbank),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _exchangePrice('Deriv', deriv, _loadingDeriv),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _exchangePrice('biquote', biquote, _loadingBiquote),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _exchangePrice(
    String exchange,
    CryptoQuote? quote,
    bool loading,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            exchange,
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            quote == null ? '—' : _formatPrice(quote.price),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            quote == null
                ? (loading ? 'در حال دریافت…' : 'قیمت در دسترس نیست')
                : 'آخرین داده: ${_formatTime(quote.updatedAt)}',
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          if (quote?.markPrice != null) ...[
            const SizedBox(height: 4),
            Text(
              'Mark: ${_formatPrice(quote!.markPrice!)}',
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
        ],
      );

  Widget _sectionTitle(String title, String status) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: Text(
                status,
                textAlign: TextAlign.end,
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ),
          ],
        ),
      );

  Widget _goldCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1A222E),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'XAUS · XAU/USD',
              style: TextStyle(color: Color(0xFF39C6A5), fontSize: 11),
            ),
            const SizedBox(height: 10),
            Text(
              _gold == null ? '— — —' : _gold!.mid.toStringAsFixed(2),
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              _gold == null
                  ? 'در انتظار قیمت معتبر'
                  : 'زمان بازار: ${_formatTime(_gold!.time)}',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _exchangeStatus(String name, String status, bool loading) =>
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A222E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Row(
              children: [
                if (loading)
                  const SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
                if (loading) const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    status,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Future<void> _showRefreshSettings() async {
    final controller = TextEditingController(text: '$_refreshSeconds');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(sheetContext).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'فاصله به‌روزرسانی قیمت',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'این فاصله برای هر دو صرافی Binance و LBank اعمال می‌شود. '
              'مقدار مجاز ۱ تا ۳۶۰۰ ثانیه است.',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              children: [5, 10, 15, 30, 60, 120]
                  .map(
                    (value) => ActionChip(
                      label: Text('$value ثانیه'),
                      onPressed: () => controller.text = '$value',
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'فاصله دلخواه (ثانیه)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  final value = int.tryParse(controller.text.trim());
                  if (value == null || value < 1 || value > 3600) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('عدد باید بین ۱ تا ۳۶۰۰ باشد.'),
                      ),
                    );
                    return;
                  }
                  Navigator.pop(sheetContext);
                  await _changeRefresh(value);
                },
                child: const Text('ذخیره تنظیمات'),
              ),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  String _formatPrice(double value) =>
      value.toStringAsFixed(value >= 100 ? 2 : value >= 1 ? 4 : 8);

  String _formatTime(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}:'
      '${time.second.toString().padLeft(2, '0')}';
}