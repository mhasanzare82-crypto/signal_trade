# Home asset search and OHLC chart

The home page has a second, independent asset search. Selecting a result binds the chart panel to that exact symbol and source.

## Data policy

- Binance Futures: public 1-minute OHLC candles from `/fapi/v1/klines`.
- LBank Linear Futures: public OHLC candles from `/api/v3/market/kline`.
- Deriv and biquote: live quote is shown when available; no candle chart is fabricated when a public OHLC history adapter is not available.
- Network/API errors remain visible in the chart panel. No cached or synthetic candle series is substituted.

The chart currently requests 120 one-minute candles and draws them with a local Flutter CustomPainter, without adding a third-party chart dependency.
