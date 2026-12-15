import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// OANDA quotes and chart are rendered by TradingView's public embed.
/// This does not claim that the app has downloaded 300 native OHLC candles.
class OandaTradingViewChart extends StatefulWidget {
  const OandaTradingViewChart({super.key, required this.symbol, this.fullScreen = false});

  final String symbol;
  final bool fullScreen;

  @override
  State<OandaTradingViewChart> createState() => _OandaTradingViewChartState();
}

class _OandaTradingViewChartState extends State<OandaTradingViewChart> {
  late final WebViewController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF171F2B))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() {
            _loading = true;
            _error = null;
          });
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            setState(() {
              _loading = false;
              _error = 'بارگذاری نمودار OANDA ناموفق بود. اتصال اینترنت را بررسی و دوباره تلاش کنید.';
            });
          }
        },
      ));
    _loadChart();
  }

  @override
  void didUpdateWidget(covariant OandaTradingViewChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) _loadChart();
  }

  Future<void> _loadChart() async {
    final symbol = widget.symbol.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final params = <String, String>{
      'symbol': 'OANDA:$symbol',
      'interval': '15',
      'theme': 'dark',
      'style': '1',
      'locale': 'en',
      'timezone': 'Etc/UTC',
      'hide_top_toolbar': '0',
      'hide_side_toolbar': '0',
      'allow_symbol_change': '1',
      'save_image': '1',
      'withdateranges': '1',
      'details': '1',
      'hotlist': '0',
      'calendar': '0',
    };
    final uri = Uri.https('www.tradingview.com', '/widgetembed/', params);
    if (mounted) setState(() {
      _loading = true;
      _error = null;
    });
    await _controller.loadRequest(uri);
  }

  @override
  Widget build(BuildContext context) {
    final chart = Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_loading)
          const Positioned.fill(
            child: IgnorePointer(
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ),
        if (_error != null)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFF171F2B),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_error!, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70)),
                ),
              ),
            ),
          ),
      ],
    );

    if (widget.fullScreen) {
      return ColoredBox(
        color: const Color(0xFF171F2B),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('OANDA · TradingView',
                      style: TextStyle(color: Colors.white60, fontSize: 11)),
                  ),
                  IconButton(
                    tooltip: 'بارگذاری مجدد نمودار',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loadChart,
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                  ),
                ],
              ),
            ),
            Expanded(child: chart),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A222E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.symbol} · OANDA · TradingView',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'بارگذاری مجدد نمودار',
                  visualDensity: VisualDensity.compact,
                  onPressed: _loadChart,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              ],
            ),
          ),
          SizedBox(height: 430, child: chart),
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Text(
              'نمایش نمودار از طریق TradingView؛ داده کندلی درون برنامه دریافت یا ذخیره نمی‌شود.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
