class MarketPrice {
  const MarketPrice({
    required this.instrument,
    required this.bid,
    required this.ask,
    required this.time,
    required this.tradeable,
  });

  final String instrument;
  final double bid;
  final double ask;
  final DateTime time;
  final bool tradeable;

  double get mid => (bid + ask) / 2;

  factory MarketPrice.fromJson(Map<String, dynamic> json) {
    final bids = json['bids'] as List<dynamic>? ?? const [];
    final asks = json['asks'] as List<dynamic>? ?? const [];
    if (bids.isEmpty || asks.isEmpty) {
      throw const FormatException('OANDA returned an empty bid or ask side.');
    }
    final bid = double.parse((bids.first as Map<String, dynamic>)['price'] as String);
    final ask = double.parse((asks.first as Map<String, dynamic>)['price'] as String);
    return MarketPrice(
      instrument: json['instrument'] as String? ?? 'XAU_USD',
      bid: bid,
      ask: ask,
      time: DateTime.parse(json['time'] as String).toLocal(),
      tradeable: json['tradeable'] as bool? ?? json['status'] == 'tradeable',
    );
  }
}

class PriceStreamEvent {
  const PriceStreamEvent.price(this.price)
      : error = null,
        reconnecting = false;

  const PriceStreamEvent.status(this.error, {this.reconnecting = false})
      : price = null;

  final MarketPrice? price;
  final String? error;
  final bool reconnecting;
}
