import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

/// 100% Free Dual Market Stream Service:
/// - Deriv Public WebSocket (`wss://api.derivws.com/trading/v1/options/ws/public`) for Forex Majors, Forex Crosses, Gold/Metals (`frxXAUUSD`, `frxXAGUSD`), & Oil/Indices (`frxBROUSD`).
/// - Binance Public WebSocket (`wss://data-stream.binance.vision/ws`) for 24/7 Crypto Majors (`BTCUSDT`, `ETHUSDT`, `SOLUSDT`) & Altcoins.
class MarketStreamService {
  static final MarketStreamService instance = MarketStreamService._internal();
  factory MarketStreamService() => instance;
  MarketStreamService._internal();

  static const String _derivWsUrl = 'wss://api.derivws.com/trading/v1/options/ws/public';
  static const String _binanceWsUrl = 'wss://data-stream.binance.vision/ws';

  WebSocketChannel? _derivChannel;
  WebSocketChannel? _binanceChannel;
  bool _isDerivConnected = false;
  bool _isBinanceConnected = false;

  Set<String> _persistentSymbols = {};
  Set<String> _transientSymbols = {};
  Set<String> _activeSubscriptionsSet = {};
  final Set<String> _historySymbols = {};

  int get totalConnectedCount => _historySymbols.length;
  Set<String> get activeSubscriptions => _activeSubscriptionsSet;

  final StreamController<Map<String, double>> _priceController =
      StreamController<Map<String, double>>.broadcast();

  late final Stream<Map<String, double>> _sampledPriceStream =
      _priceController.stream.sampleTime(const Duration(milliseconds: 500));

  Stream<Map<String, double>> get priceStream => _sampledPriceStream;

  final Map<String, double> _currentPrices = {};
  Map<String, double> get currentPrices => _currentPrices;

  final Map<String, double> _percentChanges24h = {};
  Map<String, double> get percentChanges24h => _percentChanges24h;

  final Connectivity _connectivity = Connectivity();
  final StreamController<bool> _connectivityController = StreamController<bool>.broadcast();
  Stream<bool> get connectivityStream => _connectivityController.stream;
  bool _isOnline = true;
  bool get isOnline => _isOnline;

  /// Curated default catalog of Forex, Gold, Metals, Global Indices, CME/NYMEX/COMEX Futures, Crypto Majors & Altcoins (77 Assets)
  static const List<Map<String, dynamic>> defaultForexAndCryptoCatalog = [
    // Forex Majors (7)
    {'symbol': 'frxEURUSD', 'display_name': 'EUR/USD', 'short': 'EUR/USD', 'cat': 'Forex Majors'},
    {'symbol': 'frxGBPUSD', 'display_name': 'GBP/USD', 'short': 'GBP/USD', 'cat': 'Forex Majors'},
    {'symbol': 'frxUSDJPY', 'display_name': 'USD/JPY', 'short': 'USD/JPY', 'cat': 'Forex Majors'},
    {'symbol': 'frxUSDCHF', 'display_name': 'USD/CHF', 'short': 'USD/CHF', 'cat': 'Forex Majors'},
    {'symbol': 'frxAUDUSD', 'display_name': 'AUD/USD', 'short': 'AUD/USD', 'cat': 'Forex Majors'},
    {'symbol': 'frxUSDCAD', 'display_name': 'USD/CAD', 'short': 'USD/CAD', 'cat': 'Forex Majors'},
    {'symbol': 'frxNZDUSD', 'display_name': 'NZD/USD', 'short': 'NZD/USD', 'cat': 'Forex Majors'},
    // Forex Crosses & Exotics (18)
    {'symbol': 'frxGBPJPY', 'display_name': 'GBP/JPY', 'short': 'GBP/JPY', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURJPY', 'display_name': 'EUR/JPY', 'short': 'EUR/JPY', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURGBP', 'display_name': 'EUR/GBP', 'short': 'EUR/GBP', 'cat': 'Forex Crosses'},
    {'symbol': 'frxAUDJPY', 'display_name': 'AUD/JPY', 'short': 'AUD/JPY', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURAUD', 'display_name': 'EUR/AUD', 'short': 'EUR/AUD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxGBPAUD', 'display_name': 'GBP/AUD', 'short': 'GBP/AUD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURCAD', 'display_name': 'EUR/CAD', 'short': 'EUR/CAD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxGBPCAD', 'display_name': 'GBP/CAD', 'short': 'GBP/CAD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxAUDCAD', 'display_name': 'AUD/CAD', 'short': 'AUD/CAD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxAUDCHF', 'display_name': 'AUD/CHF', 'short': 'AUD/CHF', 'cat': 'Forex Crosses'},
    {'symbol': 'frxAUDNZD', 'display_name': 'AUD/NZD', 'short': 'AUD/NZD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURCHF', 'display_name': 'EUR/CHF', 'short': 'EUR/CHF', 'cat': 'Forex Crosses'},
    {'symbol': 'frxEURNZD', 'display_name': 'EUR/NZD', 'short': 'EUR/NZD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxGBPCHF', 'display_name': 'GBP/CHF', 'short': 'GBP/CHF', 'cat': 'Forex Crosses'},
    {'symbol': 'frxGBPNZD', 'display_name': 'GBP/NZD', 'short': 'GBP/NZD', 'cat': 'Forex Crosses'},
    {'symbol': 'frxNZDJPY', 'display_name': 'NZD/JPY', 'short': 'NZD/JPY', 'cat': 'Forex Crosses'},
    {'symbol': 'frxUSDMXN', 'display_name': 'USD/MXN', 'short': 'USD/MXN', 'cat': 'Forex Crosses'},
    {'symbol': 'frxUSDPLN', 'display_name': 'USD/PLN', 'short': 'USD/PLN', 'cat': 'Forex Crosses'},
    // Gold & Metals (4)
    {'symbol': 'frxXAUUSD', 'display_name': 'XAU/USD (Gold)', 'short': 'XAU/USD', 'cat': 'Gold & Metals'},
    {'symbol': 'frxXAGUSD', 'display_name': 'XAG/USD (Silver)', 'short': 'XAG/USD', 'cat': 'Gold & Metals'},
    {'symbol': 'frxXPTUSD', 'display_name': 'XPT/USD (Platinum)', 'short': 'XPT/USD', 'cat': 'Gold & Metals'},
    {'symbol': 'frxXPDUSD', 'display_name': 'XPD/USD (Palladium)', 'short': 'XPD/USD', 'cat': 'Gold & Metals'},
    // Global Stock Indices + DXY (13)
    {'symbol': 'DX-Y.NYB', 'display_name': 'US Dollar Index (DXY)', 'short': 'DXY', 'cat': 'Indices'},
    {'symbol': 'OTC_NDX',  'display_name': 'US Tech 100 (NAS100)',  'short': 'NAS100', 'cat': 'Indices'},
    {'symbol': 'OTC_DJI',  'display_name': 'Wall Street 30 (US30)', 'short': 'US30',   'cat': 'Indices'},
    {'symbol': 'OTC_SPC',  'display_name': 'US 500 (SPX500)',       'short': 'SPX500', 'cat': 'Indices'},
    {'symbol': 'OTC_GDAXI','display_name': 'Germany 40 (GER40 / DAX)', 'short': 'GER40', 'cat': 'Indices'},
    {'symbol': 'OTC_FTSE', 'display_name': 'UK 100 (FTSE 100)',     'short': 'UK100',  'cat': 'Indices'},
    {'symbol': 'OTC_N225', 'display_name': 'Japan 225 (JPN225 / Nikkei)', 'short': 'JPN225', 'cat': 'Indices'},
    {'symbol': 'OTC_FCHI', 'display_name': 'France 40 (FRA40 / CAC)', 'short': 'FRA40', 'cat': 'Indices'},
    {'symbol': 'OTC_SX5E', 'display_name': 'Euro 50 (EU50)',        'short': 'EU50',   'cat': 'Indices'},
    {'symbol': 'OTC_HSI',  'display_name': 'Hong Kong 50 (HK50)',   'short': 'HK50',   'cat': 'Indices'},
    {'symbol': 'OTC_AS51', 'display_name': 'Australia 200 (AUS200)','short': 'AUS200', 'cat': 'Indices'},
    {'symbol': 'OTC_SSMI', 'display_name': 'Swiss 20 (SWI20)',      'short': 'SWI20',  'cat': 'Indices'},
    {'symbol': 'OTC_AEX',  'display_name': 'Netherlands 25 (NED25)','short': 'NED25',  'cat': 'Indices'},
    // CME / NYMEX / COMEX Prop-Firm Futures (12)
    {'symbol': 'NQ=F', 'display_name': 'E-Mini Nasdaq 100 Futures (NQ)', 'short': 'NQ1!', 'cat': 'Futures'},
    {'symbol': 'ES=F', 'display_name': 'E-Mini S&P 500 Futures (ES)',    'short': 'ES1!', 'cat': 'Futures'},
    {'symbol': 'YM=F', 'display_name': 'Mini Dow 30 Futures (YM)',       'short': 'YM1!', 'cat': 'Futures'},
    {'symbol': 'RTY=F','display_name': 'E-Mini Russell 2000 Futures (RTY)','short': 'RTY1!','cat': 'Futures'},
    {'symbol': 'GC=F', 'display_name': 'COMEX Gold Futures (GC)',        'short': 'GC1!', 'cat': 'Futures'},
    {'symbol': 'SI=F', 'display_name': 'COMEX Silver Futures (SI)',      'short': 'SI1!', 'cat': 'Futures'},
    {'symbol': 'CL=F', 'display_name': 'WTI Crude Oil Futures (CL)',     'short': 'WTI',  'cat': 'Futures'},
    {'symbol': 'BZ=F', 'display_name': 'Brent Crude Oil Futures (BZ)',   'short': 'BRENT','cat': 'Futures'},
    {'symbol': 'NG=F', 'display_name': 'Natural Gas Futures (NG)',       'short': 'NGAS', 'cat': 'Futures'},
    {'symbol': 'HG=F', 'display_name': 'COMEX Copper Futures (HG)',      'short': 'HG1!', 'cat': 'Futures'},
    {'symbol': 'ZB=F', 'display_name': '30Y US Treasury Bond Futures (ZB)','short': 'ZB1!','cat': 'Futures'},
    {'symbol': '6E=F', 'display_name': 'Euro FX Futures (6E)',           'short': '6E1!', 'cat': 'Futures'},
    // Crypto Majors (5 — Binance 24/7)
    {'symbol': 'BTCUSDT', 'display_name': 'Bitcoin (BTC/USDT)',  'short': 'BTC/USD', 'cat': 'Crypto Majors'},
    {'symbol': 'ETHUSDT', 'display_name': 'Ethereum (ETH/USDT)', 'short': 'ETH/USD', 'cat': 'Crypto Majors'},
    {'symbol': 'SOLUSDT', 'display_name': 'Solana (SOL/USDT)',   'short': 'SOL/USD', 'cat': 'Crypto Majors'},
    {'symbol': 'BNBUSDT', 'display_name': 'BNB (BNB/USDT)',      'short': 'BNB/USD', 'cat': 'Crypto Majors'},
    {'symbol': 'XRPUSDT', 'display_name': 'XRP (XRP/USDT)',      'short': 'XRP/USD', 'cat': 'Crypto Majors'},
    // Altcoins (18 — Binance 24/7)
    {'symbol': 'ADAUSDT',  'display_name': 'Cardano (ADA/USDT)',   'short': 'ADA/USD',  'cat': 'Altcoins'},
    {'symbol': 'DOGEUSDT', 'display_name': 'Dogecoin (DOGE/USDT)', 'short': 'DOGE/USD', 'cat': 'Altcoins'},
    {'symbol': 'AVAXUSDT', 'display_name': 'Avalanche (AVAX/USDT)','short': 'AVAX/USD', 'cat': 'Altcoins'},
    {'symbol': 'LINKUSDT', 'display_name': 'Chainlink (LINK/USDT)','short': 'LINK/USD', 'cat': 'Altcoins'},
    {'symbol': 'TONUSDT',  'display_name': 'Toncoin (TON/USDT)',   'short': 'TON/USD',  'cat': 'Altcoins'},
    {'symbol': 'SUIUSDT',  'display_name': 'Sui (SUI/USDT)',       'short': 'SUI/USD',  'cat': 'Altcoins'},
    {'symbol': 'DOTUSDT',  'display_name': 'Polkadot (DOT/USDT)',  'short': 'DOT/USD',  'cat': 'Altcoins'},
    {'symbol': 'LTCUSDT',  'display_name': 'Litecoin (LTC/USDT)',  'short': 'LTC/USD',  'cat': 'Altcoins'},
    {'symbol': 'NEARUSDT', 'display_name': 'NEAR Protocol (NEAR)', 'short': 'NEAR/USD', 'cat': 'Altcoins'},
    {'symbol': 'TRXUSDT',  'display_name': 'TRON (TRX/USDT)',      'short': 'TRX/USD',  'cat': 'Altcoins'},
    {'symbol': 'APTUSDT',  'display_name': 'Aptos (APT/USDT)',     'short': 'APT/USD',  'cat': 'Altcoins'},
    {'symbol': 'INJUSDT',  'display_name': 'Injective (INJ/USDT)', 'short': 'INJ/USD',  'cat': 'Altcoins'},
    {'symbol': 'ARBUSDT',  'display_name': 'Arbitrum (ARB/USDT)',  'short': 'ARB/USD',  'cat': 'Altcoins'},
    {'symbol': 'OPUSDT',   'display_name': 'Optimism (OP/USDT)',   'short': 'OP/USD',   'cat': 'Altcoins'},
    {'symbol': 'RENDERUSDT','display_name':'Render (RENDER/USDT)', 'short': 'RNDR/USD', 'cat': 'Altcoins'},
    {'symbol': 'UNIUSDT',  'display_name': 'Uniswap (UNI/USDT)',   'short': 'UNI/USD',  'cat': 'Altcoins'},
    {'symbol': 'ATOMUSDT', 'display_name': 'Cosmos (ATOM/USDT)',   'short': 'ATOM/USD', 'cat': 'Altcoins'},
    {'symbol': 'AAVEUSDT', 'display_name': 'Aave (AAVE/USDT)',     'short': 'AAVE/USD', 'cat': 'Altcoins'},
  ];

  static List<Map<String, dynamic>> get defaultSymbols =>
      defaultForexAndCryptoCatalog.map((item) {
        final String sym = item['symbol'] as String;
        int decimals = 4;
        if (sym.contains('JPY') || sym.contains('XAG') || sym == 'DX-Y.NYB' || sym == 'NG=F' || sym == 'HG=F') {
          decimals = 3;
        } else if (sym.contains('XAU') ||
            sym.contains('XPT') ||
            sym.contains('XPD') ||
            sym.startsWith('OTC_') ||
            (sym.endsWith('=F') && sym != '6E=F') ||
            sym == 'BTCUSDT' ||
            sym == 'ETHUSDT' ||
            sym == 'SOLUSDT' ||
            sym == 'BNBUSDT' ||
            sym == 'AVAXUSDT' ||
            sym == 'LINKUSDT' ||
            sym == 'LTCUSDT' ||
            sym == 'AAVEUSDT') {
          decimals = 2;
        }
        return {
          ...item,
          'category': item['cat'],
          'decimals': decimals,
        };
      }).toList();

  static String formatPrice(String symbol, double price) {
    final upper = symbol.toUpperCase();
    if (upper.contains('JPY') || upper.contains('XAG') || upper == 'DX-Y.NYB' || upper == 'NG=F' || upper == 'HG=F') {
      return price.toStringAsFixed(3);
    }
    if (upper.contains('XAU') ||
        upper.contains('XPT') ||
        upper.contains('XPD') ||
        upper.startsWith('OTC_') ||
        (upper.endsWith('=F') && upper != '6E=F') ||
        upper == 'BTCUSDT' ||
        upper == 'ETHUSDT' ||
        upper == 'SOLUSDT' ||
        upper == 'BNBUSDT' ||
        upper == 'AVAXUSDT' ||
        upper == 'LINKUSDT' ||
        upper == 'LTCUSDT' ||
        upper == 'AAVEUSDT') {
      return price.toStringAsFixed(2);
    }
    if (price >= 100) return price.toStringAsFixed(2);
    if (price >= 10) return price.toStringAsFixed(3);
    return price.toStringAsFixed(4);
  }

  static bool isFuturesSymbol(String symbol) {
    final upper = symbol.toUpperCase();
    return upper.endsWith('=F') || upper == 'DX-Y.NYB';
  }

  static bool isDerivSymbol(String symbol) {
    final upper = symbol.toUpperCase();
    return !upper.endsWith('USDT') && !isFuturesSymbol(upper);
  }

  static String categorizeSymbol(String rawSym, [String? market, String? submarket]) {
    final upper = rawSym.toUpperCase();
    if (upper.endsWith('=F')) {
      return 'Futures';
    }
    if (upper.startsWith('OTC_') || upper == 'DX-Y.NYB' || market == 'indices') {
      return 'Indices';
    }
    if (upper.contains('XAU') || upper.contains('XAG') || upper.contains('XPT') || upper.contains('XPD')) {
      return 'Gold & Metals';
    }
    if (upper.startsWith('FRX')) {
      const majors = {
        'FRXEURUSD',
        'FRXGBPUSD',
        'FRXUSDJPY',
        'FRXUSDCHF',
        'FRXAUDUSD',
        'FRXUSDCAD',
        'FRXNZDUSD',
      };
      return majors.contains(upper) ? 'Forex Majors' : 'Forex Crosses';
    }
    const cryptoMajors = {'BTCUSDT', 'ETHUSDT', 'SOLUSDT', 'BNBUSDT', 'XRPUSDT'};
    if (cryptoMajors.contains(upper)) {
      return 'Crypto Majors';
    }
    return 'Altcoins';
  }

  static String formatShortSymbol(String rawSym) {
    final upper = rawSym.toUpperCase();
    for (final item in defaultForexAndCryptoCatalog) {
      if ((item['symbol'] as String).toUpperCase() == upper) {
        return item['short'] as String;
      }
    }
    if (upper.startsWith('FRX') && upper.length == 9) {
      return '${upper.substring(3, 6)}/${upper.substring(6, 9)}';
    }
    if (upper.endsWith('USDT')) {
      return '${upper.substring(0, upper.length - 4)}/USD';
    }
    return rawSym;
  }

  /// Dynamically fetch the active Forex/Commodities symbols from Deriv and combine with Binance Crypto symbols
  static Future<List<Map<String, dynamic>>> fetchActiveSymbols() async {
    final Map<String, Map<String, dynamic>> merged = {
      for (final item in defaultForexAndCryptoCatalog)
        item['symbol'] as String: Map<String, dynamic>.from(item),
    };

    try {
      final channel = WebSocketChannel.connect(Uri.parse(_derivWsUrl));
      final completer = Completer<List<Map<String, dynamic>>>();

      channel.stream.listen((message) {
        try {
          final data = jsonDecode(message);
          if (data['msg_type'] == 'active_symbols') {
            final List symbols = data['active_symbols'] ?? [];
            final fxAndCommodities = symbols
                .where((s) =>
                    s['market'] == 'forex' ||
                    s['market'] == 'commodities' ||
                    s['market'] == 'indices')
                .map((s) {
                  final map = Map<String, dynamic>.from(s as Map);
                  final sym = (map['symbol'] ?? map['underlying_symbol'] ?? '').toString();
                  final displayName = (map['display_name'] ?? map['underlying_symbol_name'] ?? sym).toString();
                  return {
                    'symbol': sym,
                    'display_name': displayName,
                    'short': formatShortSymbol(sym),
                    'cat': categorizeSymbol(sym, map['market']?.toString(), map['submarket']?.toString()),
                  };
                })
                .where((m) => (m['symbol'] as String).isNotEmpty)
                .toList();

            if (!completer.isCompleted) completer.complete(fxAndCommodities);
            channel.sink.close();
          } else if (data.containsKey('error')) {
            if (!completer.isCompleted) completer.complete([]);
            channel.sink.close();
          }
        } catch (_) {
          if (!completer.isCompleted) completer.complete([]);
        }
      }, onError: (_) {
        if (!completer.isCompleted) completer.complete([]);
      });

      channel.sink.add(jsonEncode({'active_symbols': 'brief'}));

      final remoteList = await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => [],
      );

      for (final s in remoteList) {
        final sym = s['symbol'] as String;
        merged.putIfAbsent(sym, () => s);
      }
    } catch (e) {
      debugPrint('Fallback to built-in Forex & Crypto symbol catalog: $e');
    }

    return merged.values.toList();
  }

  void initialize() {
    _initConnectivity();
  }

  void _initConnectivity() {
    _connectivity.onConnectivityChanged.listen((List<ConnectivityResult> results) {
      final bool hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (_isOnline != hasConnection) {
        _isOnline = hasConnection;
        _connectivityController.add(_isOnline);
        if (_isOnline && _activeSubscriptionsSet.isNotEmpty) {
          _syncSubscriptions(forceReconnect: true);
        }
      }
    });
  }

  void subscribeToTicks(List<String> symbols) {
    setPersistentSubscriptions(symbols);
  }

  void setPersistentSubscriptions(List<String> symbols) {
    _persistentSymbols = symbols.toSet();
    _syncSubscriptions();
  }

  void setTransientSubscriptions(List<String> symbols) {
    _transientSymbols = symbols.toSet();
    _syncSubscriptions();
  }

  void _syncSubscriptions({bool forceReconnect = false}) {
    final newSet = _persistentSymbols.union(_transientSymbols);

    if (!forceReconnect &&
        newSet.length == _activeSubscriptionsSet.length &&
        newSet.every(_activeSubscriptionsSet.contains)) {
      return;
    }

    _activeSubscriptionsSet = newSet;

    final derivSymbols = _activeSubscriptionsSet.where(isDerivSymbol).toList();
    final futuresSymbols = _activeSubscriptionsSet.where(isFuturesSymbol).toList();
    final binanceSymbols = _activeSubscriptionsSet
        .where((s) => !isDerivSymbol(s) && !isFuturesSymbol(s))
        .toList();

    if (derivSymbols.isNotEmpty) {
      if (_derivChannel != null && _isDerivConnected && !forceReconnect) {
        _derivChannel!.sink.add(jsonEncode({'forget_all': 'ticks'}));
        _subscribeDerivSet(derivSymbols);
      } else {
        _connectDeriv(derivSymbols);
      }
    }

    if (binanceSymbols.isNotEmpty) {
      if (_binanceChannel != null && _isBinanceConnected && !forceReconnect) {
        _subscribeBinanceSet(binanceSymbols);
      } else {
        _connectBinance(binanceSymbols);
      }
    }

    _startFuturesPolling(futuresSymbols);
  }

  void _connectDeriv(List<String> symbols) {
    try {
      _derivChannel?.sink.close();
    } catch (_) {}

    _derivChannel = WebSocketChannel.connect(Uri.parse(_derivWsUrl));
    _isDerivConnected = true;

    _derivChannel!.stream.listen(
      (message) => _handleDerivMessage(message),
      onDone: () {
        _isDerivConnected = false;
        if (_isOnline) {
          Future.delayed(const Duration(seconds: 3), () {
            final currentDeriv = _activeSubscriptionsSet.where(isDerivSymbol).toList();
            if (currentDeriv.isNotEmpty) _connectDeriv(currentDeriv);
          });
        }
      },
      onError: (_) {
        _isDerivConnected = false;
      },
    );

    _subscribeDerivSet(symbols);
  }

  Future<void> _subscribeDerivSet(List<String> symbols) async {
    if (_derivChannel == null) return;
    // 1. Subscribe to live ticks for all symbols
    for (final symbol in symbols) {
      if (_derivChannel == null || !_isDerivConnected) return;
      _derivChannel!.sink.add(jsonEncode({
        'ticks': symbol,
        'subscribe': 1,
      }));
    }
    // 2. Fetch last 2 ticks/candles via ticks_history for symbols missing a cached price
    // Paced at 250ms (4 req/s) to respect Deriv's 5 req/s ticks_history rate limit
    for (final symbol in symbols) {
      if (_derivChannel == null || !_isDerivConnected) return;
      if (_currentPrices.containsKey(symbol) && (_currentPrices[symbol] ?? 0) > 0) {
        continue;
      }
      _derivChannel!.sink.add(jsonEncode({
        'ticks_history': symbol,
        'adjust_start_time': 1,
        'count': 2,
        'end': 'latest',
        'style': 'ticks',
      }));
      await Future.delayed(const Duration(milliseconds: 250));
    }
  }

  void _handleDerivMessage(dynamic message) {
    try {
      final Map<String, dynamic> data = jsonDecode(message);
      if (data['error'] != null) {
        final String? code = data['error']?['code']?.toString();
        final String? symbol = data['echo_req']?['ticks_history']?.toString();
        if (symbol != null && code == 'RateLimit') {
          Future.delayed(const Duration(milliseconds: 1500), () {
            if (_derivChannel != null && _isDerivConnected && !_currentPrices.containsKey(symbol)) {
              _derivChannel!.sink.add(jsonEncode({
                'ticks_history': symbol,
                'adjust_start_time': 1,
                'count': 2,
                'end': 'latest',
                'style': 'ticks',
              }));
            }
          });
        }
        return;
      }

      if (data['msg_type'] == 'tick' && data['tick'] != null) {
        final tick = data['tick'];
        final String symbol = tick['symbol'];
        final double quote = (tick['quote'] as num).toDouble();

        _historySymbols.add(symbol);
        _currentPrices[symbol] = quote;
        _priceController.add(_currentPrices);
      } else if (data['msg_type'] == 'history' && data['history'] != null) {
        final String? symbol = data['echo_req']?['ticks_history']?.toString();
        final List? prices = data['history']?['prices'] as List?;
        if (symbol != null && prices != null && prices.isNotEmpty) {
          final double latestQuote = double.tryParse(prices.last.toString()) ?? 0.0;
          if (latestQuote > 0) {
            _historySymbols.add(symbol);
            _currentPrices[symbol] = latestQuote;
            if (prices.length >= 2) {
              final double prevQuote = double.tryParse(prices.first.toString()) ?? latestQuote;
              if (prevQuote > 0) {
                _percentChanges24h[symbol] = ((latestQuote - prevQuote) / prevQuote) * 100.0;
              }
            }
            _priceController.add(_currentPrices);
          }
        } else if (symbol != null && (prices == null || prices.isEmpty)) {
          // Fallback to daily candles if ticks array is empty on weekend/holiday
          _derivChannel?.sink.add(jsonEncode({
            'ticks_history': symbol,
            'adjust_start_time': 1,
            'count': 2,
            'end': 'latest',
            'style': 'candles',
            'granularity': 86400,
          }));
        }
      } else if (data['msg_type'] == 'candles' && data['candles'] != null) {
        final String? symbol = data['echo_req']?['ticks_history']?.toString();
        final List? candles = data['candles'] as List?;
        if (symbol != null && candles != null && candles.isNotEmpty) {
          final lastCandle = candles.last as Map;
          final double latestQuote = double.tryParse(lastCandle['close']?.toString() ?? '') ?? 0.0;
          if (latestQuote > 0) {
            _historySymbols.add(symbol);
            _currentPrices[symbol] = latestQuote;
            final double openQuote = double.tryParse(lastCandle['open']?.toString() ?? '') ?? latestQuote;
            if (openQuote > 0) {
              _percentChanges24h[symbol] = ((latestQuote - openQuote) / openQuote) * 100.0;
            }
            _priceController.add(_currentPrices);
          }
        }
      }
    } catch (e) {
      debugPrint('Error parsing Deriv tick: $e');
    }
  }

  void _connectBinance(List<String> symbols) {
    try {
      _binanceChannel?.sink.close();
    } catch (_) {}

    _binanceChannel = WebSocketChannel.connect(Uri.parse(_binanceWsUrl));
    _isBinanceConnected = true;

    _binanceChannel!.stream.listen(
      (message) => _handleBinanceMessage(message),
      onDone: () {
        _isBinanceConnected = false;
        if (_isOnline) {
          Future.delayed(const Duration(seconds: 3), () {
            final currentCrypto = _activeSubscriptionsSet.where((s) => !isDerivSymbol(s)).toList();
            if (currentCrypto.isNotEmpty) _connectBinance(currentCrypto);
          });
        }
      },
      onError: (_) {
        _isBinanceConnected = false;
      },
    );

    _subscribeBinanceSet(symbols);
  }

  void _subscribeBinanceSet(List<String> symbols) {
    if (_binanceChannel == null) return;
    final Set<String> setWithGoldProxy = {...symbols, 'PAXGUSDT'};
    final params = setWithGoldProxy.map((s) => '${s.toLowerCase()}@miniTicker').toList();
    _binanceChannel!.sink.add(jsonEncode({
      'method': 'SUBSCRIBE',
      'params': params,
      'id': DateTime.now().millisecondsSinceEpoch,
    }));
  }

  void _handleBinanceMessage(dynamic message) {
    try {
      final Map<String, dynamic> data = jsonDecode(message);
      if (data['e'] == '24hrMiniTicker' && data['s'] != null && data['c'] != null) {
        final String symbol = data['s'].toString().toUpperCase();
        final double quote = double.tryParse(data['c'].toString()) ?? 0.0;
        final double open24h = double.tryParse(data['o']?.toString() ?? '') ?? 0.0;
        if (quote > 0) {
          if (symbol == 'PAXGUSDT') {
            // Mirror 24/7 Spot Gold ticks into frxXAUUSD if Deriv Spot Gold is closed on the weekend
            if (_activeSubscriptionsSet.contains('frxXAUUSD')) {
              _historySymbols.add('frxXAUUSD');
              _currentPrices['frxXAUUSD'] = quote;
              if (open24h > 0) {
                _percentChanges24h['frxXAUUSD'] = ((quote - open24h) / open24h) * 100.0;
              }
            }
          } else {
            _historySymbols.add(symbol);
            _currentPrices[symbol] = quote;
            if (open24h > 0) {
              _percentChanges24h[symbol] = ((quote - open24h) / open24h) * 100.0;
            }
          }
          _priceController.add(_currentPrices);
        }
      }
    } catch (e) {
      debugPrint('Error parsing Binance tick: $e');
    }
  }

  /// Fetches historical candle data from Deriv Public WS (for Forex/Gold/Indices), Yahoo Finance (for Futures/DXY), or Binance Public REST API (for Crypto)
  static Future<List<Map<String, dynamic>>> fetchCandleHistory(
    String symbol, {
    required int granularity,
    int count = 200,
  }) async {
    if (isFuturesSymbol(symbol)) {
      return _fetchYahooCandles(symbol, granularity: granularity, count: count);
    }
    if (!isDerivSymbol(symbol)) {
      return _fetchBinanceCandles(symbol, granularity: granularity, count: count);
    }

    try {
      final channel = WebSocketChannel.connect(Uri.parse(_derivWsUrl));
      final completer = Completer<List<Map<String, dynamic>>>();

      channel.stream.listen((message) {
        try {
          final data = jsonDecode(message);
          if (data['msg_type'] == 'candles') {
            final List rawCandles = data['candles'] ?? [];
            final List<Map<String, dynamic>> parsed = rawCandles.map((c) {
              return {
                'time': (c['epoch'] as num).toInt(),
                'open': (c['open'] as num).toDouble(),
                'high': (c['high'] as num).toDouble(),
                'low': (c['low'] as num).toDouble(),
                'close': (c['close'] as num).toDouble(),
              };
            }).toList();
            if (!completer.isCompleted) completer.complete(parsed);
            channel.sink.close();
          } else if (data.containsKey('error')) {
            if (!completer.isCompleted) completer.completeError(data['error']['message'] ?? 'Unknown error');
            channel.sink.close();
          }
        } catch (err) {
          if (!completer.isCompleted) completer.completeError(err);
          channel.sink.close();
        }
      }, onError: (e) {
        if (!completer.isCompleted) completer.completeError(e);
      }, onDone: () {
        if (!completer.isCompleted) completer.complete([]);
      });

      channel.sink.add(jsonEncode({
        'ticks_history': symbol,
        'adjust_start_time': 1,
        'count': count,
        'end': 'latest',
        'start': 1,
        'style': 'candles',
        'granularity': granularity,
      }));

      return await completer.future;
    } catch (e) {
      debugPrint('Failed to fetch Deriv candle history: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> _fetchBinanceCandles(
    String symbol, {
    required int granularity,
    int count = 150,
  }) async {
    String interval = '1m';
    if (granularity == 300) interval = '5m';
    else if (granularity == 900) interval = '15m';
    else if (granularity == 3600) interval = '1h';
    else if (granularity == 14400) interval = '4h';
    else if (granularity == 86400) interval = '1d';

    try {
      final uri = Uri.parse(
        'https://data-api.binance.vision/api/v3/klines?symbol=${symbol.toUpperCase()}&interval=$interval&limit=$count',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        return list.map<Map<String, dynamic>>((item) {
          final k = item as List;
          return {
            'time': (k[0] as num).toInt() ~/ 1000,
            'open': double.parse(k[1].toString()),
            'high': double.parse(k[2].toString()),
            'low': double.parse(k[3].toString()),
            'close': double.parse(k[4].toString()),
          };
        }).toList();
      }
    } catch (e) {
      debugPrint('Failed to fetch Binance candle history: $e');
    }
    return [];
  }

  Timer? _futuresPollTimer;
  List<String> _activeFuturesSymbols = [];

  void _startFuturesPolling(List<String> symbols) {
    _activeFuturesSymbols = List<String>.from(symbols);
    _futuresPollTimer?.cancel();
    if (_activeFuturesSymbols.isEmpty) return;

    _pollFuturesQuotes(_activeFuturesSymbols);
    _futuresPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_isOnline && _activeFuturesSymbols.isNotEmpty) {
        _pollFuturesQuotes(_activeFuturesSymbols);
      }
    });
  }

  Future<void> _pollFuturesQuotes(List<String> symbols) async {
    bool updatedAny = false;
    await Future.wait(
      symbols.map((sym) async {
        try {
          final uri = kIsWeb
              ? Uri.parse(
                  'https://fxh-alerts-currency-and-forex.vercel.app/api/yahoo?symbol=${Uri.encodeComponent(sym)}&interval=1m&range=1d',
                )
              : Uri.parse(
                  'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(sym)}?interval=1m&range=1d',
                );
          final res = await http
              .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(seconds: 6));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            final meta = decoded?['chart']?['result']?[0]?['meta'];
            if (meta != null) {
              final double quote = (meta['regularMarketPrice'] as num?)?.toDouble() ?? 0.0;
              final double prevClose = (meta['chartPreviousClose'] as num?)?.toDouble() ?? 0.0;
              if (quote > 0) {
                _historySymbols.add(sym);
                _currentPrices[sym] = quote;
                if (prevClose > 0) {
                  _percentChanges24h[sym] = ((quote - prevClose) / prevClose) * 100.0;
                }
                updatedAny = true;
              }
            }
          }
        } catch (_) {}
      }),
    );
    if (updatedAny) {
      _priceController.add(_currentPrices);
    }
  }

  static Future<List<Map<String, dynamic>>> _fetchYahooCandles(
    String symbol, {
    required int granularity,
    int count = 150,
  }) async {
    String interval = '1m';
    String range = '1d';
    if (granularity == 300) {
      interval = '5m';
      range = '5d';
    } else if (granularity == 900) {
      interval = '15m';
      range = '5d';
    } else if (granularity == 3600) {
      interval = '60m';
      range = '1mo';
    } else if (granularity == 14400) {
      interval = '60m';
      range = '3mo';
    } else if (granularity == 86400) {
      interval = '1d';
      range = '6mo';
    }

    try {
      final uri = kIsWeb
          ? Uri.parse(
              'https://fxh-alerts-currency-and-forex.vercel.app/api/yahoo?symbol=${Uri.encodeComponent(symbol)}&interval=$interval&range=$range',
            )
          : Uri.parse(
              'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(symbol)}?interval=$interval&range=$range',
            );
      final res = await http
          .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final result = decoded?['chart']?['result']?[0];
        final List? timestamps = result?['timestamp'] as List?;
        final quoteObj = result?['indicators']?['quote']?[0];
        if (timestamps != null && quoteObj != null) {
          final List opens = quoteObj['open'] ?? [];
          final List highs = quoteObj['high'] ?? [];
          final List lows = quoteObj['low'] ?? [];
          final List closes = quoteObj['close'] ?? [];
          final List<Map<String, dynamic>> candles = [];
          for (int i = 0; i < timestamps.length; i++) {
            final o = opens.length > i ? opens[i] : null;
            final h = highs.length > i ? highs[i] : null;
            final l = lows.length > i ? lows[i] : null;
            final c = closes.length > i ? closes[i] : null;
            if (o != null && h != null && l != null && c != null) {
              candles.add({
                'time': (timestamps[i] as num).toInt(),
                'open': (o as num).toDouble(),
                'high': (h as num).toDouble(),
                'low': (l as num).toDouble(),
                'close': (c as num).toDouble(),
              });
            }
          }
          if (candles.length > count) {
            return candles.sublist(candles.length - count);
          }
          return candles;
        }
      }
    } catch (e) {
      debugPrint('Failed to fetch Futures candle history: $e');
    }
    return [];
  }

  static Future<bool> triggerDelayedTestPush(String fcmToken) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://fxh-alerts-currency-and-forex.vercel.app/api/test-push'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'token': fcmToken}),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _isDerivConnected = false;
    _isBinanceConnected = false;
    _futuresPollTimer?.cancel();
    _derivChannel?.sink.close();
    _binanceChannel?.sink.close();
    _priceController.close();
    _connectivityController.close();
  }
}

extension StreamExtensions<T> on Stream<T> {
  Stream<T> sampleTime(Duration duration) {
    StreamController<T>? controller;
    StreamSubscription<T>? subscription;
    Timer? timer;
    T? latestValue;
    bool hasValue = false;

    controller = StreamController<T>.broadcast(
      onListen: () {
        subscription = listen(
          (value) {
            latestValue = value;
            hasValue = true;
            timer ??= Timer.periodic(duration, (t) {
              if (hasValue && controller != null && !controller.isClosed) {
                controller.add(latestValue as T);
                hasValue = false;
              }
            });
          },
          onError: (err) {
            if (controller != null && !controller.isClosed) {
              controller.addError(err);
            }
          },
          onDone: () {
            timer?.cancel();
            if (controller != null && !controller.isClosed) {
              controller.close();
            }
          },
        );
      },
      onCancel: () {
        timer?.cancel();
        subscription?.cancel();
      },
    );

    return controller.stream;
  }
}
