import 'package:flutter/material.dart';

import '../models/market_candle.dart';
import '../services/external_market_services.dart';
import '../services/market_candle_service.dart';

class HomeAssetChart extends StatefulWidget {
  const HomeAssetChart({
    super.key,
    required this.symbol,
    required this.source,
    this.livePrice,
    this.fullScreen = false,
  });

  final String symbol;
  final String source;
  final double? livePrice;
  final bool fullScreen;

  @override
  State<HomeAssetChart> createState() => _HomeAssetChartState();
}

class _HomeAssetChartState extends State<HomeAssetChart> {
  final MarketCandleService _service = MarketCandleService();
  List<MarketCandle> _candles = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HomeAssetChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol || oldWidget.source != widget.source) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _candles = const [];
    });
    try {
      final values = await _service.fetch(source: widget.source, symbol: widget.symbol);
      if (!mounted) return;
      setState(() {
        _candles = values;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final price = widget.livePrice ??
          (error is UnsupportedError ? await _fetchLivePriceOnly() : null);
      if (!mounted) return;
      setState(() {
        _error = price != null
            ? 'قیمت لحظه‌ای موجود است: ${_format(price)} · داده کندلی در حال حاضر در دسترس نیست.'
            : error is UnsupportedError
                ? 'برای این دارایی در ${widget.source} داده کندلی یا قیمت لحظه‌ای قابل دریافت نیست.'
                : 'دریافت داده کندلی ناموفق بود: $error';
        _loading = false;
      });
    }
  }

  Future<double?> _fetchLivePriceOnly() async {
    if (widget.source == 'Deriv') {
      final service = DerivMarketService();
      try {
        final symbols = await service.fetchSymbols();
        String? sourceSymbol;
        for (final candidate in symbols) {
          final display = candidate.toUpperCase().startsWith('FRX')
              ? candidate.substring(3)
              : candidate;
          if (display.toUpperCase() == widget.symbol.toUpperCase()) {
            sourceSymbol = candidate;
            break;
          }
        }
        if (sourceSymbol == null) return null;
        return (await service.fetchQuote(sourceSymbol)).price;
      } catch (_) {
        return null;
      } finally {
        service.dispose();
      }
    }
    if (widget.source == 'biquote') {
      final service = BiquoteMarketService();
      try {
        final symbols = await service.fetchSymbols();
        if (!symbols.contains(widget.symbol)) return null;
        return (await service.fetchQuote(widget.symbol)).price;
      } catch (_) {
        return null;
      } finally {
        service.dispose();
      }
    }
    return null;
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chartContent = _loading
        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
        : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_error!, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
                ),
              )
            : CustomPaint(
                painter: _CandlePainter(_candles),
                child: const SizedBox.expand(),
              );

    if (widget.fullScreen) {
      return ColoredBox(
        color: const Color(0xFF10151D),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _loading ? 'در حال دریافت کندل‌ها…'
                          : _error ?? '${_candles.length} کندل واقعی · 1m',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ),
                  IconButton(
                    tooltip: 'بارگذاری مجدد',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                  ),
                ],
              ),
            ),
            Expanded(child: chartContent),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A222E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('${widget.symbol} · ${widget.source}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const Text('1m · Futures',
              style: TextStyle(color: Colors.white54, fontSize: 11)),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ]),
          if (_loading)
            const SizedBox(height: 190,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_error != null)
            SizedBox(height: 150,
              child: Center(child: Text(_error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, fontSize: 12))))
          else
            SizedBox(height: 210, width: double.infinity,
              child: CustomPaint(painter: _CandlePainter(_candles))),
          if (!_loading && _candles.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('${_candles.length} کندل واقعی · آخرین: ${_format(_candles.last.close)}',
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ),
        ],
      ),
    );
  }

  String _format(double value) =>
      value.toStringAsFixed(value >= 100 ? 2 : value >= 1 ? 4 : 8);
}

class _CandlePainter extends CustomPainter {
  const _CandlePainter(this.candles);
  final List<MarketCandle> candles;

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty || size.isEmpty) return;
    const left = 8.0;
    const right = 8.0;
    const top = 12.0;
    const bottom = 18.0;
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final minPrice = candles.map((c) => c.low).reduce((a, b) => a < b ? a : b);
    final maxPrice = candles.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    final range = (maxPrice - minPrice).abs();
    final safeRange = range == 0 ? maxPrice.abs() * 0.01 : range;
    final low = minPrice - safeRange * 0.08;
    final high = maxPrice + safeRange * 0.08;
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = plot.top + plot.height * i / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
    }
    final slot = plot.width / candles.length;
    final bodyWidth = (slot * 0.62).clamp(1.0, 9.0).toDouble();
    double y(double price) => plot.bottom - ((price - low) / (high - low)) * plot.height;
    final wick = Paint()..strokeWidth = 1.2;
    final body = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < candles.length; i++) {
      final c = candles[i];
      final x = plot.left + slot * (i + 0.5);
      final rising = c.close >= c.open;
      final color = rising ? const Color(0xFF39C6A5) : const Color(0xFFEF6262);
      wick.color = color;
      body.color = color;
      canvas.drawLine(Offset(x, y(c.high)), Offset(x, y(c.low)), wick);
      final topY = y(c.open > c.close ? c.open : c.close);
      final bottomY = y(c.open < c.close ? c.open : c.close);
      final rect = Rect.fromLTRB(
        x - bodyWidth / 2, topY,
        x + bodyWidth / 2, bottomY == topY ? bottomY + 1.2 : bottomY,
      );
      canvas.drawRect(rect, body);
    }
  }

  @override
  bool shouldRepaint(covariant _CandlePainter oldDelegate) =>
      oldDelegate.candles != candles;
}