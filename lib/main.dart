import 'dart:async';

import 'package:flutter/material.dart';

import 'models/crypto_quote.dart';
import 'models/market_price.dart';
import 'services/binance_futures_service.dart';
import 'services/crypto_market_cache.dart';
import 'services/lbank_futures_service.dart';
import 'services/xaus_price_service.dart';
import 'settings/market_settings.dart';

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

  StreamSubscription<PriceStreamEvent>? _goldSubscription;
  Timer? _refreshTimer;

  MarketPrice? _gold;
  List<CryptoQuote> _binanceQuotes = [];
  List<CryptoQuote> _lbankQuotes = [];
  String? _selectedSymbol;

  String _goldStatus = 'در حال اتصال به XAUS…';
  String _binanceStatus = 'در انتظار دریافت';
  String _lbankStatus = 'در انتظار دریافت';
  int _refreshSeconds = MarketSettings.defaultRefreshSeconds;
  bool _loadingBinance = false;
  bool _loadingLbank = false;

  List<String> get _symbols {
    final symbols = <String>{
      ..._binanceQuotes.map((quote) => quote.symbol.toUpperCase()),
      ..._lbankQuotes.map((quote) => quote.symbol.toUpperCase()),
    }.toList()
      ..sort();
    return symbols;
  }

  @override
  void initState() {
    super.initState();
    _restoreCacheAndStart();
    _connectGold();
  }

  Future<void> _restoreCacheAndStart() async {
    final results = await Future.wait<Object?>([
      MarketSettings.loadRefreshSeconds(),
      _cache.loadBinanceQuotes(),
      _cache.loadLbankQuotes(),
      _cache.loadSelectedSymbol(),
    ]);

    if (!mounted) return;

    final seconds = results[0] as int;
    final binanceQuotes = results[1] as List<CryptoQuote>;
    final lbankQuotes = results[2] as List<CryptoQuote>;
    final savedSymbol = results[3] as String?;

    setState(() {
      _refreshSeconds = seconds;
      _binanceQuotes = binanceQuotes;
      _lbankQuotes = lbankQuotes;
      if (savedSymbol != null && savedSymbol.isNotEmpty) {
        _selectedSymbol = savedSymbol.toUpperCase();
      }
      if (binanceQuotes.isNotEmpty) {
        _binanceStatus = 'اطلاعات ذخیره‌شده · ${binanceQuotes.length} نماد';
      }
      if (lbankQuotes.isNotEmpty) {
        _lbankStatus = 'اطلاعات ذخیره‌شده · ${lbankQuotes.length} نماد';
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
    await Future.wait([_refreshBinance(), _refreshLbank()]);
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
      final quotes = await _lbank.fetchAll();
      await _cache.saveLbankQuotes(quotes);
      if (!mounted) return;
      setState(() {
        _lbankQuotes = quotes;
        _lbankStatus = 'متصل · ${quotes.length} نماد';
      });
    } catch (error) {
      if (mounted) setState(() => _lbankStatus = 'خطا در دریافت LBank');
    } finally {
      if (mounted) setState(() => _loadingLbank = false);
    }
  }

  Future<void> _selectSymbol(String value) async {
    final symbol = value.trim().toUpperCase();
    if (symbol.isEmpty || !_symbols.contains(symbol)) return;
    setState(() => _selectedSymbol = symbol);
    await _cache.saveSelectedSymbol(symbol);
  }

  Future<void> _clearAssetSelection() async {
    setState(() => _selectedSymbol = null);
    await _cache.clearSelectedSymbol();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final binanceQuote = _quoteFor(_binanceQuotes, _selectedSymbol);
    final lbankQuote = _quoteFor(_lbankQuotes, _selectedSymbol);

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
            const SizedBox(height: 24),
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
            const SizedBox(height: 16),
            _assetSearch(),
            const SizedBox(height: 16),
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
              _selectedAssetCard(
                _selectedSymbol!,
                binanceQuote,
                lbankQuote,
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

  Widget _assetSearch() => Autocomplete<String>(
        key: ValueKey(_selectedSymbol ?? 'no-selected-symbol'),
        initialValue: TextEditingValue(
          text: _selectedSymbol ?? '',
        ),
        displayStringForOption: (symbol) => symbol,
        optionsBuilder: (textEditingValue) {
          final query = textEditingValue.text.trim().toUpperCase();
          if (query.isEmpty) return const Iterable<String>.empty();
          return _symbols.where(
            (symbol) => symbol.toUpperCase().contains(query),
          );
        },
        onSelected: _selectSymbol,
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8,
            color: const Color(0xFF202B39),
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final symbol = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    title: Text(
                      symbol,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.north_west, size: 16),
                    onTap: () => onSelected(symbol),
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
            hintText: 'نام دارایی را وارد کنید؛ مثلاً BTC',
            helperText: _symbols.isEmpty
                ? 'پس از دریافت فهرست صرافی‌ها، جست‌وجو فعال می‌شود.'
                : '${_symbols.length} نماد از Binance و LBank',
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

  CryptoQuote? _quoteFor(List<CryptoQuote> quotes, String? symbol) {
    if (symbol == null) return null;
    for (final quote in quotes) {
      if (quote.symbol.toUpperCase() == symbol.toUpperCase()) return quote;
    }
    return null;
  }

  Widget _selectedAssetCard(
    String symbol,
    CryptoQuote? binance,
    CryptoQuote? lbank,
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
                  symbol,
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
