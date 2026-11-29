import 'dart:async';
import 'package:flutter/material.dart';
import 'models/market_price.dart';
import 'services/oanda_price_service.dart';

void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const SignalTradeApp()); }

class SignalTradeApp extends StatelessWidget {
  const SignalTradeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Signal Trade',
    theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF10151D),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF39C6A5), brightness: Brightness.dark, surface: const Color(0xFF1A222E)),
      useMaterial3: true),
    home: const MarketHomePage());
}

class MarketHomePage extends StatefulWidget {
  const MarketHomePage({super.key});
  @override
  State<MarketHomePage> createState() => _MarketHomePageState();
}
class _MarketHomePageState extends State<MarketHomePage> {
  XausPriceService? _service;
  StreamSubscription<PriceStreamEvent>? _subscription;
  MarketPrice? _price;
  String _status = 'در انتظار دریافت قیمت از XAUS';
  bool _connecting = true;

  @override
  void initState() { super.initState(); _connect(); }

  void _connect() {
    _subscription?.cancel(); _service?.dispose();
    final service = XausPriceService(); _service = service;
    setState(() { _connecting = true; _status = 'در حال دریافت قیمت از XAUS…'; });
    _subscription = service.watchGold().listen((event) {
      if (!mounted) return;
      setState(() {
        if (event.price != null) { _price = event.price; _status = 'قیمت مرجع تازه · XAUS'; _connecting = false; }
        else { _price = null; _status = event.error ?? 'قیمت در دسترس نیست'; _connecting = true; }
      });
    });
  }

  @override
  void dispose() { _subscription?.cancel(); _service?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final price = _price;
    return Scaffold(
      appBar: AppBar(title: const Text('Signal Trade', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [IconButton(tooltip: 'دریافت دوباره قیمت', onPressed: _connect, icon: const Icon(Icons.refresh_rounded))]),
      body: RefreshIndicator(onRefresh: () async => _connect(),
        child: ListView(padding: const EdgeInsets.fromLTRB(20,18,20,32), children: [
          Row(children: [
            if (_connecting) const SizedBox(width: 13,height: 13,child: CircularProgressIndicator(strokeWidth: 2))
            else const Icon(Icons.circle,size: 11,color: Color(0xFF39C6A5)),
            const SizedBox(width: 10),
            Expanded(child: Text(_status,style: TextStyle(color: _connecting ? Colors.orangeAccent : const Color(0xFF39C6A5),fontSize: 12))),
          ]),
          const SizedBox(height: 22),
          Container(padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(color: const Color(0xFF1A222E),borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha:.06))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
              Row(children: [
                const Expanded(child: Text('اونس جهانی طلا',style: TextStyle(fontSize:17,fontWeight:FontWeight.w600))),
                DecoratedBox(decoration: BoxDecoration(color: const Color(0xFF39C6A5).withValues(alpha:.12),borderRadius:BorderRadius.circular(8)),
                  child: const Padding(padding: EdgeInsets.symmetric(horizontal:9,vertical:5),
                    child: Text('XAUS · XAU/USD',style: TextStyle(color:Color(0xFF39C6A5),fontSize:11,fontWeight:FontWeight.w600)))),
              ]),
              const SizedBox(height:24),
              Text(price == null ? '— — —' : price.mid.toStringAsFixed(2),
                style: const TextStyle(fontSize:38,fontWeight:FontWeight.w700,letterSpacing:-.8)),
              const SizedBox(height:7),
              Text(price == null ? 'در انتظار قیمت معتبر XAU/USD' : 'قیمت مرجع میانی · دلار آمریکا',
                style: TextStyle(color:Colors.white.withValues(alpha:.58),fontSize:12)),
              const SizedBox(height:24), const Divider(color:Color(0xFF303A48)), const SizedBox(height:14),
              Text(price == null ? 'زمان آخرین قیمت معتبر: —' : 'زمان قیمت بازار: ${_formatTime(price.time)}',
                style: TextStyle(color:Colors.white.withValues(alpha:.55),fontSize:11)),
            ])),
          const SizedBox(height:18),
          const Text('قیمت از API عمومی XAUS دریافت می‌شود؛ بدون حساب کاربری و API Key. قیمت منبع تقریباً هر ۶۰ ثانیه تازه می‌شود؛ برنامه نیز هر ۶۰ ثانیه بررسی می‌کند.',
            textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,fontSize:12,height:1.7)),
        ])),
    );
  }

  String _formatTime(DateTime time) =>
    '${time.year}/${time.month.toString().padLeft(2,'0')}/${time.day.toString().padLeft(2,'0')}  '
    '${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}:${time.second.toString().padLeft(2,'0')}';
}
