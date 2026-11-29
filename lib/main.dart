import 'dart:async';

import 'package:flutter/material.dart';

import 'models/market_price.dart';
import 'services/oanda_config_store.dart';
import 'services/oanda_price_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SignalTradeApp());
}

class SignalTradeApp extends StatelessWidget {
  const SignalTradeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
}

class MarketHomePage extends StatefulWidget {
  const MarketHomePage({super.key});

  @override
  State<MarketHomePage> createState() => _MarketHomePageState();
}

class _MarketHomePageState extends State<MarketHomePage> {
  final _store = OandaConfigStore();
  OandaConfig? _config;
  OandaPriceService? _priceService;
  StreamSubscription<PriceStreamEvent>? _subscription;
  MarketPrice? _price;
  String _status = 'در انتظار تنظیم اتصال';
  bool _connecting = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final config = await _store.read();
    if (!mounted) return;
    setState(() {
      _config = config;
      _loading = false;
    });
    if (config != null) _connect(config);
  }

  Future<void> _connect(OandaConfig config) async {
    await _subscription?.cancel();
    _priceService?.dispose();
    final service = OandaPriceService();
    setState(() {
      _config = config;
      _connecting = true;
      _status = 'در حال اتصال به OANDA…';
      _price = null;
    });
    _priceService = service;
    _subscription = service.watchGold(config).listen((event) {
      if (!mounted) return;
      setState(() {
        if (event.price != null) {
          _price = event.price;
          _status = event.price!.tradeable
              ? 'دریافت قیمت زنده'
              : 'بازار در وضعیت غیرقابل معامله';
          _connecting = false;
        } else {
          _status = event.error ?? 'در حال اتصال مجدد…';
          _connecting = event.reconnecting;
        }
      });
    });
  }

  Future<void> _openSettings() async {
    final result = await showModalBottomSheet<OandaConfig>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1A222E),
      builder: (_) => OandaSettingsSheet(initial: _config),
    );
    if (result != null) {
      await _store.save(result);
      if (mounted) _connect(result);
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _priceService?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final price = _price;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Signal Trade',
            style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'تنظیمات اتصال OANDA',
            onPressed: _openSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                if (_config != null) await _connect(_config!);
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                children: [
                  _ConnectionStatus(
                    status: _status,
                    connecting: _connecting,
                    connected: price != null,
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A222E),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .06),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'اونس جهانی طلا',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFF39C6A5)
                                    .withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                child: Text(
                                  'OANDA · XAU/USD',
                                  style: TextStyle(
                                    color: Color(0xFF39C6A5),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Text(
                          price == null ? '— — —' : price.mid.toStringAsFixed(2),
                          style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.8,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          price == null
                              ? 'برای مشاهده قیمت، اتصال OANDA را تنظیم کن.'
                              : 'قیمت میانی (Mid) · دلار آمریکا',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .58),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Divider(color: Color(0xFF303A48)),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _PriceDetail(label: 'Bid', value: price?.bid),
                            ),
                            Expanded(
                              child: _PriceDetail(label: 'Ask', value: price?.ask),
                            ),
                            Expanded(
                              child: _PriceDetail(
                                label: 'Spread',
                                value: price == null ? null : price.ask - price.bid,
                              ),
                            ),
                          ],
                        ),
                        if (price != null) ...[
                          const SizedBox(height: 18),
                          Text(
                            'آخرین به‌روزرسانی: ${_formatTime(price.time)}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .48),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_config == null)
                    FilledButton.icon(
                      onPressed: _openSettings,
                      icon: const Icon(Icons.link_rounded),
                      label: const Text('تنظیم اتصال به OANDA'),
                    ),
                  const SizedBox(height: 18),
                  const Text(
                    'دارایی‌های بیشتر و هشدارهای قیمتی در مراحل بعدی به همین هسته اضافه می‌شوند.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      height: 1.7,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  String _formatTime(DateTime time) =>
      '${time.year}/${time.month.toString().padLeft(2, '0')}/'
      '${time.day.toString().padLeft(2, '0')}  '
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}:'
      '${time.second.toString().padLeft(2, '0')}';
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({
    required this.status,
    required this.connecting,
    required this.connected,
  });

  final String status;
  final bool connecting;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final color = connected ? const Color(0xFF39C6A5) : Colors.orangeAccent;
    return Row(
      children: [
        if (connecting)
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(Icons.circle, size: 11, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            status,
            style: TextStyle(
              color: connected ? color : Colors.white70,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _PriceDetail extends StatelessWidget {
  const _PriceDetail({required this.label, required this.value});

  final String label;
  final double? value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
          const SizedBox(height: 7),
          Text(
            value?.toStringAsFixed(3) ?? '—',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ],
      );
}

class OandaSettingsSheet extends StatefulWidget {
  const OandaSettingsSheet({super.key, this.initial});

  final OandaConfig? initial;

  @override
  State<OandaSettingsSheet> createState() => _OandaSettingsSheetState();
}

class _OandaSettingsSheetState extends State<OandaSettingsSheet> {
  late final TextEditingController _accountController;
  late final TextEditingController _tokenController;
  late OandaEnvironment _environment;
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    _accountController =
        TextEditingController(text: widget.initial?.accountId ?? '');
    _tokenController = TextEditingController(text: widget.initial?.token ?? '');
    _environment = widget.initial?.environment ?? OandaEnvironment.practice;
  }

  @override
  void dispose() {
    _accountController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  void _save() {
    final account = _accountController.text.trim();
    final token = _tokenController.text.trim();
    if (account.isEmpty || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('شناسه حساب و توکن OANDA را وارد کن.')),
      );
      return;
    }
    Navigator.of(context).pop(
      OandaConfig(
        accountId: account,
        token: token,
        environment: _environment,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اتصال مستقیم به OANDA',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'اطلاعات API در حافظه امن دستگاه ذخیره می‌شود و داخل کد برنامه قرار نمی‌گیرد.',
                style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.6),
              ),
              const SizedBox(height: 20),
              SegmentedButton<OandaEnvironment>(
                segments: const [
                  ButtonSegment(
                    value: OandaEnvironment.practice,
                    label: Text('آزمایشی'),
                  ),
                  ButtonSegment(
                    value: OandaEnvironment.live,
                    label: Text('واقعی'),
                  ),
                ],
                selected: {_environment},
                onSelectionChanged: (value) =>
                    setState(() => _environment = value.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _accountController,
                decoration: const InputDecoration(
                  labelText: 'شناسه حساب OANDA',
                  border: OutlineInputBorder(),
                ),
                autocorrect: false,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _tokenController,
                obscureText: _obscureToken,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'توکن API',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscureToken = !_obscureToken),
                    icon: Icon(
                      _obscureToken ? Icons.visibility : Icons.visibility_off,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _save,
                  child: const Text('ذخیره و اتصال'),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'برای شروع می‌توانی از حساب Practice استفاده کنی. توکن را با هیچ‌کس به اشتراک نگذار.',
                style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
