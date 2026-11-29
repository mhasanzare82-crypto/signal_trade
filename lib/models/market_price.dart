class MarketPrice {
  const MarketPrice({required this.instrument, required this.mid, required this.time, required this.isFresh});
  final String instrument;
  final double mid;
  final DateTime time;
  final bool isFresh;

  factory MarketPrice.fromJson(Map<String, dynamic> json) {
    final state = json['data_state'] as Map<String, dynamic>?;
    final status = state?['status'] as String? ?? (json['stale'] == true ? 'stale' : 'fresh');
    final timestamp = (state?['as_of'] ?? json['price_as_of'] ?? json['updated_at']) as String?;
    final rawPrice = json['spot_usd_oz'];
    if (timestamp == null || rawPrice is! num) throw const FormatException('XAUS response is missing price or timestamp.');
    return MarketPrice(
      instrument: 'XAU/USD',
      mid: rawPrice.toDouble(),
      time: DateTime.parse(timestamp).toLocal(),
      isFresh: status == 'fresh' && json['stale'] != true,
    );
  }
}
class PriceStreamEvent {
  const PriceStreamEvent.price(this.price) : error = null, reconnecting = false;
  const PriceStreamEvent.status(this.error, {this.reconnecting = false}) : price = null;
  final MarketPrice? price;
  final String? error;
  final bool reconnecting;
}
