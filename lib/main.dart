import 'dart:async';
import 'package:flutter/material.dart';
import 'models/market_price.dart';
import 'models/crypto_quote.dart';
import 'services/xaus_price_service.dart';
import 'services/binance_futures_service.dart';
import 'services/lbank_futures_service.dart';
import 'settings/market_settings.dart';

void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const SignalTradeApp()); }

class SignalTradeApp extends StatelessWidget {
  const SignalTradeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(debugShowCheckedModeBanner: false, title: 'Signal Trade',
    theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF10151D),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF39C6A5), brightness: Brightness.dark, surface: const Color(0xFF1A222E)), useMaterial3: true),
    home: const MarketHomePage());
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
  StreamSubscription<PriceStreamEvent>? _goldSubscription;
  Timer? _refreshTimer;
  MarketPrice? _gold;
  List<CryptoQuote> _binanceQuotes = [];
  List<CryptoQuote> _lbankQuotes = [];
  String _goldStatus = 'در حال اتصال به XAUS…';
  String _binanceStatus = 'در انتظار دریافت';
  String _lbankStatus = 'در انتظار دریافت';
  int _refreshSeconds = MarketSettings.defaultRefreshSeconds;
  bool _loadingBinance = false;
  bool _loadingLbank = false;
  String _search = '';

  @override
  void initState() { super.initState(); _loadSettingsAndStart(); _connectGold(); }

  Future<void> _loadSettingsAndStart() async {
    final seconds = await MarketSettings.loadRefreshSeconds();
    if (!mounted) return;
    setState(() => _refreshSeconds = seconds);
    await _refreshCrypto();
    _scheduleRefresh();
  }

  void _connectGold() {
    _goldSubscription = _goldService.watchGold().listen((event) {
      if (!mounted) return;
      setState(() {
        if (event.price != null) { _gold = event.price; _goldStatus = 'متصل · XAUS'; }
        else { _goldStatus = event.error ?? 'خطا در دریافت طلا'; }
      });
    });
  }

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(Duration(seconds: _refreshSeconds), (_) => _refreshCrypto());
  }

  Future<void> _refreshCrypto() async {
    if (_loadingBinance || _loadingLbank) return;
    if (mounted) setState(() { _loadingBinance = true; _loadingLbank = true; });
    await Future.wait([_refreshBinance(), _refreshLbank()]);
  }

  Future<void> _refreshBinance() async {
    try {
      final quotes = await _binance.fetchAll();
      if (!mounted) return;
      setState(() { _binanceQuotes = quotes; _binanceStatus = 'متصل · ${quotes.length} قرارداد'; });
    } catch (error) {
      if (mounted) setState(() => _binanceStatus = 'خطا: $error');
    } finally { if (mounted) setState(() => _loadingBinance = false); }
  }

  Future<void> _refreshLbank() async {
    try {
      final quotes = await _lbank.fetchAll();
      if (!mounted) return;
      setState(() { _lbankQuotes = quotes; _lbankStatus = 'متصل · ${quotes.length} قرارداد'; });
    } catch (error) {
      if (mounted) setState(() => _lbankStatus = 'خطا: $error');
    } finally { if (mounted) setState(() => _loadingLbank = false); }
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
    _refreshTimer?.cancel(); _goldSubscription?.cancel(); _goldService.dispose();
    _binance.dispose(); _lbank.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final binanceBySymbol = {for (final q in _binanceQuotes) q.symbol: q};
    final lbankBySymbol = {for (final q in _lbankQuotes) q.symbol: q};
    final symbols = {...binanceBySymbol.keys, ...lbankBySymbol.keys}.toList()..sort();
    final filtered = symbols.where((s) => s.toLowerCase().contains(_search.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Signal Trade', style: TextStyle(fontWeight: FontWeight.w700)), actions: [
        IconButton(tooltip: 'تنظیم فاصله به‌روزرسانی', onPressed: _showRefreshSettings, icon: const Icon(Icons.tune_rounded)),
        IconButton(tooltip: 'به‌روزرسانی', onPressed: _refreshCrypto, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: RefreshIndicator(onRefresh: _refreshCrypto, child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: [
        _sectionTitle('اونس جهانی طلا', _goldStatus),
        _goldCard(),
        const SizedBox(height: 24),
        _sectionTitle('USDT Futures', 'به‌روزرسانی هر $_refreshSeconds ثانیه'),
        Row(children: [Expanded(child: _exchangeStatus('Binance', _binanceStatus, _loadingBinance)), const SizedBox(width: 8), Expanded(child: _exchangeStatus('LBank', _lbankStatus, _loadingLbank))]),
        const SizedBox(height: 12),
        TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جست‌وجوی نماد مانند BTCUSDT', border: OutlineInputBorder()), onChanged: (v) => setState(() => _search = v)),
        const SizedBox(height: 12),
        Row(children: [const Expanded(child: Text('نماد', style: TextStyle(color: Colors.white60, fontSize: 12))), Expanded(child: Text('Binance · Last', textAlign: TextAlign.end, style: TextStyle(color: Colors.white60, fontSize: 11))), Expanded(child: Text('LBank · Last', textAlign: TextAlign.end, style: TextStyle(color: Colors.white60, fontSize: 11)))]),
        const Divider(color: Color(0xFF303A48)),
        if (filtered.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(symbols.isEmpty ? 'هنوز داده‌ای دریافت نشده است.' : 'نمادی با این عبارت پیدا نشد.'))),
        ...filtered.map((symbol) => _quoteRow(symbol, binanceBySymbol[symbol], lbankBySymbol[symbol])),
        const SizedBox(height: 12),
        const Text('قیمت‌ها، آخرین معامله قراردادهای دائمی USDT هستند؛ قیمت Mark در داده‌های LBank جداگانه در دسترس است. این داده‌ها قیمت اجرایی سفارش یا توصیه معاملاتی نیستند.', style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.6)),
      ])),
    );
  }

  Widget _sectionTitle(String title, String status) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))), Flexible(child: Text(status, textAlign: TextAlign.end, style: const TextStyle(color: Colors.white54, fontSize: 10))) ]));

  Widget _goldCard() => Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: const Color(0xFF1A222E), borderRadius: BorderRadius.circular(18)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('XAUS · XAU/USD', style: TextStyle(color: Color(0xFF39C6A5), fontSize: 11)), const SizedBox(height: 10),
    Text(_gold == null ? '— — —' : _gold!.mid.toStringAsFixed(2), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
    Text(_gold == null ? 'در انتظار قیمت معتبر' : 'زمان بازار: ${_formatTime(_gold!.time)}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
  ]));

  Widget _exchangeStatus(String name, String status, bool loading) => Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFF1A222E), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 4), Row(children: [if (loading) const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5)), if (loading) const SizedBox(width: 5), Expanded(child: Text(status, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 10)))]) ]));

  Widget _quoteRow(String symbol, CryptoQuote? binance, CryptoQuote? lbank) => Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Row(children: [
    Expanded(child: Text(symbol, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(binance == null ? '—' : _formatPrice(binance.price), style: const TextStyle(fontSize: 12)), if (binance != null) Text(_formatTime(binance.updatedAt), style: const TextStyle(color: Colors.white38, fontSize: 9))])),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(lbank == null ? '—' : _formatPrice(lbank.price), style: const TextStyle(fontSize: 12)), if (lbank != null) Text(lbank.markPrice == null ? _formatTime(lbank.updatedAt) : 'Mark ${_formatPrice(lbank.markPrice!)}', style: const TextStyle(color: Colors.white38, fontSize: 9))])),
  ]));

  Future<void> _showRefreshSettings() async {
    final controller = TextEditingController(text: '$_refreshSeconds');
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (sheetContext) => Padding(padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(sheetContext).viewInsets.bottom + 24), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('فاصله به‌روزرسانی قیمت', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), const SizedBox(height: 8),
      const Text('این فاصله برای هر دو صرافی Binance و LBank اعمال می‌شود. مقدار مجاز ۱ تا ۳۶۰۰ ثانیه است.', style: TextStyle(color: Colors.white60, fontSize: 12)), const SizedBox(height: 14),
      Wrap(spacing: 8, children: [5, 10, 15, 30, 60, 120].map((v) => ActionChip(label: Text('$v ثانیه'), onPressed: () => controller.text = '$v')).toList()),
      const SizedBox(height: 12), TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'فاصله دلخواه (ثانیه)', border: OutlineInputBorder())), const SizedBox(height: 14),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: () async { final value = int.tryParse(controller.text.trim()); if (value == null || value < 1 || value > 3600) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('عدد باید بین ۱ تا ۳۶۰۰ باشد.'))); return; } Navigator.pop(sheetContext); await _changeRefresh(value); }, child: const Text('ذخیره تنظیمات'))),
    ])));
    controller.dispose();
  }

  String _formatPrice(double value) => value.toStringAsFixed(value >= 100 ? 2 : value >= 1 ? 4 : 8);
  String _formatTime(DateTime time) => '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';
}
