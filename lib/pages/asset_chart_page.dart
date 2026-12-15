import 'package:flutter/material.dart';

import '../widgets/home_asset_chart.dart';
import '../widgets/oanda_tradingview_chart.dart';

class AssetChartPage extends StatelessWidget {
  const AssetChartPage({
    super.key,
    required this.symbol,
    required this.source,
  });

  final String symbol;
  final String source;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF10151D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF10151D),
        title: Text('$symbol · $source',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: const [
          Padding(
            padding: EdgeInsetsDirectional.only(end: 14),
            child: Center(
              child: Text('CHART',
                style: TextStyle(color: Colors.white54, fontSize: 10,
                  letterSpacing: 1.2, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
      body: SizedBox.expand(
        child: source == 'OANDA'
            ? OandaTradingViewChart(
                key: ValueKey('fullscreen-oanda-$symbol'),
                symbol: symbol,
                fullScreen: true,
              )
            : HomeAssetChart(
                key: ValueKey('fullscreen-$source-$symbol'),
                symbol: symbol,
                source: source,
                fullScreen: true,
              ),
      ),
    );
  }
}
