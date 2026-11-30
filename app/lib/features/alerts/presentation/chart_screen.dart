import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/services/market_stream_service.dart';

const Color kBgBase = Color(0xFF121212);
const Color kBgSurface = Color(0xFF1A1A1A);
const Color kBrandYellow = Color(0xFFF9C436);
const Color kRedAccent = Color(0xFFFF4C29);
const Color kTextPrimary = Color(0xFFF5F5F5);
const Color kTextSecondary = Color(0xFFC4C4C4);
const Color kTextMuted = Color(0xFF9CA3AF);
const Color kBorderMuted = Color(0xFF2A2A2A);
const Color kSuccess = Color(0xFF2ECC71);

class ChartScreen extends StatefulWidget {
  final String symbol;
  final String displayName;
  final double? targetPrice;
  final String? alertType;
  final bool isPro;
  final VoidCallback onShowProUpsell;

  const ChartScreen({
    super.key,
    required this.symbol,
    required this.displayName,
    this.targetPrice,
    this.alertType,
    required this.isPro,
    required this.onShowProUpsell,
  });

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  late final WebViewController _webViewController;
  bool _isWebViewReady = false;
  bool _isLoadingChart = true;
  bool _showAllActiveAlerts = true;
  final GlobalKey _toggleKey = GlobalKey();
  String _selectedTimeframeLabel = '1m';
  int _currentGranularity = 60;
  double? _livePrice;
  bool _priceIncreased = true;

  StreamSubscription<Map<String, double>>? _priceSub;
  List<Map<String, dynamic>> _activeSymbolAlerts = [];

  int? _activeCandleEpoch;
  double? _activeCandleOpen;
  double? _activeCandleHigh;
  double? _activeCandleLow;
  double? _activeCandleClose;

  static const String _kChartHtml = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
  <style>
    body {
      margin: 0;
      padding: 0;
      background-color: #121212;
      overflow: hidden;
      width: 100vw;
      height: 100vh;
    }
    #chart-container {
      width: 100vw;
      height: 100vh;
    }
  </style>
  <script src="https://unpkg.com/lightweight-charts@4.1.1/dist/lightweight-charts.standalone.production.js"></script>
</head>
<body>
  <div id="chart-container"></div>
  <script>
    let chart;
    let candleSeries;
    let priceLines = [];

    function initChart() {
      const container = document.getElementById('chart-container');
      chart = LightweightCharts.createChart(container, {
        width: container.clientWidth,
        height: container.clientHeight,
        layout: {
          background: { type: 'solid', color: '#121212' },
          textColor: '#C4C4C4',
        },
        grid: {
          vertLines: { color: '#1F1F1F' },
          horzLines: { color: '#1F1F1F' },
        },
        crosshair: {
          mode: LightweightCharts.CrosshairMode.Normal,
        },
        rightPriceScale: {
          borderColor: '#2A2A2A',
          autoScale: true,
        },
        timeScale: {
          borderColor: '#2A2A2A',
          timeVisible: true,
          secondsVisible: false,
        },
      });

      candleSeries = chart.addCandlestickSeries({
        upColor: '#2ECC71',
        downColor: '#FF4C29',
        borderVisible: false,
        wickVisible: true,
        wickUpColor: '#2ECC71',
        wickDownColor: '#FF4C29',
      });

      window.addEventListener('resize', () => {
        chart.resize(container.clientWidth, container.clientHeight);
      });
    }

    function loadHistory(candlesJson) {
      const candles = JSON.parse(candlesJson);
      candleSeries.setData(candles);
      chart.timeScale().fitContent();
    }

    function updateTick(time, open, high, low, close) {
      candleSeries.update({
        time: time,
        open: open,
        high: high,
        low: low,
        close: close
      });
    }

    function clearPriceLines() {
      priceLines.forEach(line => candleSeries.removePriceLine(line));
      priceLines = [];
    }

    function addPriceLine(price, color, label) {
      const priceLine = candleSeries.createPriceLine({
        price: price,
        color: color,
        lineWidth: 2,
        lineStyle: LightweightCharts.LineStyle.Dashed,
        axisLabelVisible: true,
        title: label,
      });
      priceLines.push(priceLine);
    }

    initChart();
  </script>
</body>
</html>
''';

  @override
  void initState() {
    super.initState();
    _initWebView();
    _fetchActiveAlerts();
    _subscribeToLiveTicks();
  }

  void _initWebView() {
    if (kIsWeb) {
      _loadHistoricalDataWeb();
      return;
    }
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF121212))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if (mounted) {
              setState(() {
                _isWebViewReady = true;
              });
              _loadHistoricalData();
            }
          },
        ),
      )
      ..loadHtmlString(_kChartHtml);
  }

  List<Map<String, dynamic>> _webCandles = [];

  Future<void> _loadHistoricalDataWeb() async {
    setState(() {
      _isLoadingChart = true;
    });
    try {
      final candles = await MarketStreamService.fetchCandleHistory(
        widget.symbol,
        granularity: _currentGranularity,
        count: 80,
      );
      if (mounted) {
        setState(() {
          _webCandles = candles;
          if (candles.isNotEmpty) {
            _livePrice ??= candles.last['close'];
          }
          _isLoadingChart = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingChart = false);
    }
  }

  Future<void> _fetchActiveAlerts() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId != null) {
      try {
        final res = await Supabase.instance.client
            .from('user_alerts')
            .select('*')
            .eq('user_id', userId)
            .eq('symbol', widget.symbol)
            .eq('status', 'active');
        if (mounted) {
          setState(() {
            _activeSymbolAlerts = List<Map<String, dynamic>>.from(res);
          });
          _drawTargetLines();
        }
      } catch (e) {
        debugPrint('Error fetching active alerts for chart: $e');
      }
    }
  }

  void _subscribeToLiveTicks() {
    _priceSub = MarketStreamService.instance.priceStream.listen((prices) {
      if (!mounted) return;
      if (prices.containsKey(widget.symbol)) {
        final double newPrice = prices[widget.symbol]!;
        final double? oldPrice = _livePrice;

        setState(() {
          _priceIncreased = oldPrice == null ? true : newPrice >= oldPrice;
          _livePrice = newPrice;
        });

        if (oldPrice == null) {
          _drawTargetLines();
        }

        _processLiveTick(newPrice);
      }
    });
  }

  void _processLiveTick(double tickPrice) {
    if (!_isWebViewReady || _isLoadingChart) return;

    final int nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final int interval = _currentGranularity;
    final int candleEpoch = (nowSeconds ~/ interval) * interval;

    if (_activeCandleEpoch == null || _activeCandleEpoch != candleEpoch) {
      _activeCandleEpoch = candleEpoch;
      _activeCandleOpen = tickPrice;
      _activeCandleHigh = tickPrice;
      _activeCandleLow = tickPrice;
      _activeCandleClose = tickPrice;
    } else {
      _activeCandleClose = tickPrice;
      if (tickPrice > (_activeCandleHigh ?? tickPrice)) {
        _activeCandleHigh = tickPrice;
      }
      if (tickPrice < (_activeCandleLow ?? tickPrice)) {
        _activeCandleLow = tickPrice;
      }
    }

    _webViewController.runJavaScript(
      'updateTick($_activeCandleEpoch, $_activeCandleOpen, $_activeCandleHigh, $_activeCandleLow, $_activeCandleClose);',
    );
  }

  Future<void> _loadHistoricalData() async {
    if (!_isWebViewReady) return;

    setState(() {
      _isLoadingChart = true;
    });

    try {
      final List<Map<String, dynamic>> candles = await MarketStreamService.fetchCandleHistory(
        widget.symbol,
        granularity: _currentGranularity,
        count: 150,
      );

      if (candles.isNotEmpty) {
        final last = candles.last;
        _activeCandleEpoch = last['time'];
        _activeCandleOpen = last['open'];
        _activeCandleHigh = last['high'];
        _activeCandleLow = last['low'];
        _activeCandleClose = last['close'];

        final String jsonCandles = jsonEncode(candles);
        await _webViewController.runJavaScript('loadHistory(\'$jsonCandles\');');
        _livePrice ??= last['close'];
        _drawTargetLines();
      }
    } catch (e) {
      debugPrint('Error loading historical chart: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingChart = false;
        });
        _drawTargetLines();
      }
    }
  }

  void _drawTargetLines() {
    if (!_isWebViewReady || _isLoadingChart) return;

    _webViewController.runJavaScript('clearPriceLines();');
    final double? live = _livePrice;

    if (widget.isPro && _showAllActiveAlerts) {
      for (final alert in _activeSymbolAlerts) {
        final double price = (alert['target_price'] as num).toDouble();
        final String type = alert['alert_type'] ?? 'ABOVE';
        final String color = live != null
            ? (price > live ? '#2ECC71' : '#FF4C29')
            : ((type == 'ABOVE' || type == 'REACHES') ? '#2ECC71' : '#FF4C29');
        final String label = '${price.toStringAsFixed(price < 10 ? 4 : 2)} (${live != null ? (price > live ? "ABOVE" : "BELOW") : type})';
        _webViewController.runJavaScript('addPriceLine($price, "$color", "$label");');
      }
    } else if (widget.targetPrice != null) {
      final double price = widget.targetPrice!;
      final String clickedColor = live != null
          ? (price > live ? '#2ECC71' : '#FF4C29')
          : ((widget.alertType == 'ABOVE' || widget.alertType == 'REACHES') ? '#2ECC71' : '#FF4C29');
      final String label = '${price.toStringAsFixed(price < 10 ? 4 : 2)} (${live != null ? (price > live ? "ABOVE" : "BELOW") : widget.alertType})';
      _webViewController.runJavaScript('addPriceLine($price, "$clickedColor", "$label");');
    }
  }

  void _changeTimeframe(String label, int granularity) {
    if (label != '1m' && label != '5m' && !widget.isPro) {
      widget.onShowProUpsell();
      return;
    }

    setState(() {
      _selectedTimeframeLabel = label;
      _currentGranularity = granularity;
      _activeCandleEpoch = null;
    });
    if (kIsWeb) {
      _loadHistoricalDataWeb();
    } else {
      _loadHistoricalData();
    }
  }

  @override
  void dispose() {
    _priceSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double? target = widget.targetPrice;
    final String formattedTarget = target != null ? target.toStringAsFixed(target < 10 ? 4 : 2) : '';
    final String livePriceText = _livePrice != null
        ? _livePrice!.toStringAsFixed(_livePrice! < 10 ? 4 : 2)
        : 'Connecting...';

    return Scaffold(
      backgroundColor: kBgBase,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kBgSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kBorderMuted, width: 1),
                      ),
                      child: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.displayName,
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          livePriceText,
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _livePrice == null
                                ? kTextMuted
                                : (_priceIncreased ? kSuccess : kRedAccent),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (target != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (widget.alertType == 'ABOVE' || widget.alertType == 'REACHES')
                            ? kSuccess.withValues(alpha: 0.14)
                            : kRedAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Target: $formattedTarget',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: (widget.alertType == 'ABOVE' || widget.alertType == 'REACHES')
                              ? kSuccess
                              : kRedAccent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              height: 48,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  _timeframeChip('1m', 60),
                  _timeframeChip('5m', 300),
                  _timeframeChip('15m', 900),
                  _timeframeChip('1h', 3600),
                  _timeframeChip('4h', 14400),
                  _timeframeChip('1d', 86400),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  if (kIsWeb)
                    SizedBox.expand(
                      child: CustomPaint(
                        painter: _WebCandlestickPainter(
                          candles: _webCandles,
                          livePrice: _livePrice,
                          targetPrice: widget.targetPrice,
                          alertType: widget.alertType,
                        ),
                      ),
                    )
                  else
                    WebViewWidget(controller: _webViewController),
                  if (_isLoadingChart)
                    Container(
                      color: kBgBase,
                      child: const Center(
                        child: CircularProgressIndicator(
                          color: kBrandYellow,
                          strokeWidth: 3,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeframeChip(String label, int granularity) {
    final bool isSelected = _selectedTimeframeLabel == label;
    final bool isLocked = !widget.isPro && (label != '1m' && label != '5m');

    return GestureDetector(
      onTap: () => _changeTimeframe(label, granularity),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? kBrandYellow : kBgSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? kBrandYellow : kBorderMuted,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected ? Colors.black : (isLocked ? kTextMuted : Colors.white),
              ),
            ),
            if (isLocked) ...[
              const SizedBox(width: 4),
              const Icon(Icons.lock_rounded, size: 10, color: kTextMuted),
            ],
          ],
        ),
      ),
    );
  }
}

class _WebCandlestickPainter extends CustomPainter {
  final List<Map<String, dynamic>> candles;
  final double? livePrice;
  final double? targetPrice;
  final String? alertType;

  _WebCandlestickPainter({
    required this.candles,
    this.livePrice,
    this.targetPrice,
    this.alertType,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;

    final gridPaint = Paint()
      ..color = const Color(0xFF1F1F1F)
      ..strokeWidth = 1;

    for (int i = 1; i <= 4; i++) {
      final y = size.height * (i / 5);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    double minPrice = double.infinity;
    double maxPrice = -double.infinity;

    for (final c in candles) {
      final double l = (c['low'] as num).toDouble();
      final double h = (c['high'] as num).toDouble();
      if (l < minPrice) minPrice = l;
      if (h > maxPrice) maxPrice = h;
    }
    if (targetPrice != null) {
      if (targetPrice! < minPrice) minPrice = targetPrice!;
      if (targetPrice! > maxPrice) maxPrice = targetPrice!;
    }
    if (livePrice != null) {
      if (livePrice! < minPrice) minPrice = livePrice!;
      if (livePrice! > maxPrice) maxPrice = livePrice!;
    }

    final double range = (maxPrice - minPrice) <= 0 ? 1.0 : (maxPrice - minPrice);
    final double pad = range * 0.08;
    minPrice -= pad;
    maxPrice += pad;
    final double totalRange = maxPrice - minPrice;

    double toY(double price) =>
        size.height - ((price - minPrice) / totalRange) * size.height;

    final double slotWidth = (size.width - 24) / candles.length;
    final double bodyWidth = (slotWidth * 0.65).clamp(2.0, 12.0);

    for (int i = 0; i < candles.length; i++) {
      final c = candles[i];
      final double o = (c['open'] as num).toDouble();
      final double h = (c['high'] as num).toDouble();
      final double l = (c['low'] as num).toDouble();
      final double cl = (i == candles.length - 1 && livePrice != null)
          ? livePrice!
          : (c['close'] as num).toDouble();

      final bool isUp = cl >= o;
      final Color color = isUp ? kSuccess : kRedAccent;
      final Paint paint = Paint()
        ..color = color
        ..strokeWidth = 1.4;

      final double x = 12 + i * slotWidth + slotWidth / 2;
      canvas.drawLine(Offset(x, toY(h)), Offset(x, toY(l)), paint);

      final double topY = toY(isUp ? cl : o);
      final double bottomY = toY(isUp ? o : cl);
      final double rectHeight = (bottomY - topY).abs() < 2 ? 2.0 : (bottomY - topY).abs();

      canvas.drawRect(
        Rect.fromLTWH(x - bodyWidth / 2, topY, bodyWidth, rectHeight),
        paint,
      );
    }

    if (targetPrice != null) {
      final double y = toY(targetPrice!);
      final Paint targetPaint = Paint()
        ..color = (alertType == 'BELOW') ? kRedAccent : kSuccess
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), targetPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WebCandlestickPainter oldDelegate) => true;
}
