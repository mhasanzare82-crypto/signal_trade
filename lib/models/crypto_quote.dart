class CryptoQuote {
  const CryptoQuote({required this.symbol, required this.price, required this.exchange, required this.updatedAt, this.markPrice});
  final String symbol;
  final double price;
  final String exchange;
  final DateTime updatedAt;
  final double? markPrice;
}
