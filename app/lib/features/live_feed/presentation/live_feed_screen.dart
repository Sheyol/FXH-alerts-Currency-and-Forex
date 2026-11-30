import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/market_stream_service.dart';
import '../../../core/services/pro_service.dart';

// ─── Category Colors (Exact Blueprint Section 3.1) ───────────────────────────
const Map<String, Color> _kCategoryColor = {
  'Forex Majors':   Color(0xFF7B61FF), // Violet
  'Forex Crosses':  Color(0xFF00BCD4), // Cyan
  'Gold & Metals':  Color(0xFFF9C436), // FXH Gold
  'Indices':        Color(0xFFE91E63), // Crimson Pink
  'Futures':        Color(0xFF3B82F6), // Institutional Blue
  'Crypto Majors':  Color(0xFFFF4C29), // Vermilion Orange
  'Altcoins':       Color(0xFF2ECC71), // Emerald Green
  'Indices & Oil':  Color(0xFFE91E63), // Fallback
};

class LiveFeedScreen extends StatefulWidget {
  final void Function(Map<String, dynamic>)? onAssetSelectedForAlert;
  final VoidCallback? onShowProUpsell;

  const LiveFeedScreen({
    super.key,
    this.onAssetSelectedForAlert,
    this.onShowProUpsell,
  });

  @override
  State<LiveFeedScreen> createState() => _LiveFeedScreenState();
}

class _LiveFeedScreenState extends State<LiveFeedScreen> {
  Color get _kBgSurface   => Theme.of(context).colorScheme.surface;
  Color get _kBorderMuted => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A2A2A) : const Color(0xFFE1E8ED);
  Color get _kTextPrimary => Theme.of(context).colorScheme.onSurface;
  Color get _kTextMuted   => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9CA3AF) : const Color(0xFF8899A6);
  Color get _kBrandYellow => Theme.of(context).colorScheme.primary;
  Color get _kSuccess     => const Color(0xFF2ECC71);

  bool _isLoading = true;
  bool _isGridView = true;
  String _selectedFilter = 'Forex Majors';
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<String> _favorites = [];
  String? _longPressedSymbol;
  String? _activeQuickViewSymbol;
  StateSetter? _activeQuickViewSetter;
  final Map<String, List<double>> _tickHistory = {};
  static const int _kMaxTicks = 60;

  static const List<String> _filters = [
    'Forex Majors',
    'Gold & Metals',
    'Indices',
    'Futures',
    'Crypto Majors',
    'Forex Crosses',
    'Altcoins',
  ];

  List<Map<String, dynamic>> _pairs = [];
  final Map<String, double> _lastPrices = {};
  late final StreamSubscription<Map<String, double>> _priceSubscription;
  StreamSubscription<bool>? _connectivitySubscription;

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    final key = userId != null ? 'favorite_symbols_$userId' : 'favorite_symbols';
    setState(() {
      _favorites = prefs.getStringList(key) ?? [];
    });
  }

  Future<void> _toggleFavorite(String symbol) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_favorites.contains(symbol)) {
        _favorites.remove(symbol);
      } else {
        if (_favorites.length < 6) {
          _favorites.add(symbol);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('You can have a maximum of 6 favorites ("My 6")'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
    });
    final userId = Supabase.instance.client.auth.currentUser?.id;
    final key = userId != null ? 'favorite_symbols_$userId' : 'favorite_symbols';
    await prefs.setStringList(key, _favorites);
  }

  @override
  void initState() {
    super.initState();
    _loadFavorites();

    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.toLowerCase());
      _updateApiSubscriptions();
    });

    MarketStreamService.instance.initialize();

    _connectivitySubscription = MarketStreamService.instance.connectivityStream.listen((isOnline) {
      if (!mounted) return;
      if (isOnline && _pairs.isEmpty && !_isLoading) {
        _loadSymbols();
      }
    });

    _priceSubscription = MarketStreamService.instance.priceStream.sampleTime(const Duration(milliseconds: 500)).listen((prices) {
      if (!mounted) return;

      for (int i = 0; i < _pairs.length; i++) {
        final symbol = _pairs[i]['symbol'];
        if (prices.containsKey(symbol)) {
          final double newPrice = prices[symbol]!;
          final double? oldPrice = _lastPrices[symbol];

          bool isUp = _pairs[i]['up'];
          if (oldPrice != null && newPrice != oldPrice) {
            isUp = newPrice > oldPrice;
          }

          _lastPrices[symbol] = newPrice;
          _pairs[i]['price'] = newPrice.toStringAsFixed(newPrice < 10 ? 4 : 2);
          _pairs[i]['up'] = isUp;
          _pairs[i]['change'] = isUp ? 'Tick Up' : 'Tick Down';
          _pairs[i]['connected'] = true;

          final history = _tickHistory.putIfAbsent(symbol, () => []);
          if (history.isEmpty) {
            double temp = newPrice;
            for (int j = 0; j < 40; j++) {
              final double factor = 1.0 + (((i + j) * 13) % 21 - 10) * 0.0005;
              temp = temp * factor;
              history.insert(0, temp);
            }
          }
          history.add(newPrice);
          if (history.length > _kMaxTicks) history.removeAt(0);
        }
      }

      setState(() {});
      if (_activeQuickViewSymbol != null &&
          _activeQuickViewSetter != null &&
          prices.containsKey(_activeQuickViewSymbol)) {
        _activeQuickViewSetter!(() {});
      }
    });

    _loadSymbols();
  }

  Future<void> _loadSymbols() async {
    setState(() => _isLoading = true);

    try {
      final activeSymbols = await MarketStreamService.fetchActiveSymbols().timeout(const Duration(seconds: 8));
      if (!mounted) return;

      final List<Map<String, dynamic>> dynamicallyMapped = [];
      for (final s in activeSymbols) {
        final rawSym = (s['symbol'] as String?) ?? '';
        if (rawSym.isEmpty) continue;

        final name = (s['display_name'] as String?) ?? rawSym;
        final short = (s['short'] as String?) ?? MarketStreamService.formatShortSymbol(rawSym);
        final cat = (s['cat'] as String?) ?? MarketStreamService.categorizeSymbol(rawSym);
        final cachedPrice = MarketStreamService.instance.currentPrices[rawSym];

        dynamicallyMapped.add({
          'symbol': rawSym,
          'name': name,
          'short': short,
          'cat': cat,
          'price': cachedPrice != null ? MarketStreamService.formatPrice(rawSym, cachedPrice) : '',
          'change': cachedPrice != null ? 'Tick Up' : '',
          'up': true,
          'connected': cachedPrice != null,
        });
      }

      setState(() {
        _pairs = dynamicallyMapped;
        _isLoading = false;
      });

      _updateApiSubscriptions();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _updateApiSubscriptions() {
    final currentPrices = MarketStreamService.instance.currentPrices;
    for (int i = 0; i < _pairs.length; i++) {
      final sym = _pairs[i]['symbol'] as String;
      if (currentPrices.containsKey(sym)) {
        final p = currentPrices[sym]!;
        _pairs[i]['price'] = MarketStreamService.formatPrice(sym, p);
        _pairs[i]['connected'] = true;
        if ((_pairs[i]['change'] as String).isEmpty) {
          _pairs[i]['change'] = 'Tick Up';
        }
      }
    }
    final List<String> symbols = _filteredPairs.map((p) => p['symbol'] as String).toList();
    final subList = symbols.length > 40 ? symbols.sublist(0, 40) : symbols;
    MarketStreamService.instance.setTransientSubscriptions(subList);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _priceSubscription.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> get _filteredPairs {
    return _pairs.where((p) {
      final matchCat = p['cat'] == _selectedFilter;
      bool matchSearch = true;
      if (_searchQuery.isNotEmpty) {
        final terms = _searchQuery.trim().split(' ');
        matchSearch = terms.every((term) =>
            (p['name'] as String).toLowerCase().contains(term) ||
            (p['short'] as String).toLowerCase().contains(term));
      }
      return matchCat && matchSearch;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              _buildHeader(),
              const SizedBox(height: 12),
              _buildFavoritesStrip(),
              const SizedBox(height: 12),
              _buildSearchBar(),
              const SizedBox(height: 16),
              _buildFilterChips(),
              const SizedBox(height: 16),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _loadSymbols,
                  color: _kBrandYellow,
                  backgroundColor: _kBgSurface,
                  child: _isLoading
                      ? _buildSkeletonLoader()
                      : _isGridView
                          ? _buildGridContent()
                          : _buildListContent(),
                ),
              ),
            ],
          ),
        ),
        if (_longPressedSymbol != null) _buildInteractiveOverlay(),
      ],
    );
  }

  Widget _buildFavoritesStrip() {
    if (_favorites.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '⭐ MY 6 QUICK SWITCH',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _kBrandYellow,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _favorites.length,
              itemBuilder: (context, index) {
                final symbol = _favorites[index];
                final pair = _pairs.firstWhere(
                  (p) => p['symbol'] == symbol,
                  orElse: () => {
                    'symbol': symbol,
                    'short': MarketStreamService.formatShortSymbol(symbol),
                    'cat': MarketStreamService.categorizeSymbol(symbol),
                    'price': '',
                    'up': true,
                  },
                );

                final Color catColor = _kCategoryColor[pair['cat']] ?? _kBrandYellow;
                final livePrice = _lastPrices[symbol];
                final priceText = livePrice != null ? livePrice.toStringAsFixed(livePrice < 10 ? 4 : 2) : '';

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedFilter = pair['cat'];
                      _searchController.text = pair['short'];
                    });
                    _updateApiSubscriptions();
                  },
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: _kBgSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: catColor.withValues(alpha: 0.4), width: 1.2),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pair['short'],
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: catColor,
                          ),
                        ),
                        if (priceText.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            priceText,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _kTextPrimary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Live Feed',
            style: GoogleFonts.poppins(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: _kTextPrimary,
              letterSpacing: -1.0,
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _isGridView = !_isGridView),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _kBgSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kBorderMuted, width: 1),
              ),
              child: Icon(
                _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
                color: _kTextPrimary,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        decoration: BoxDecoration(
          color: _kBgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kBorderMuted, width: 1),
        ),
        child: TextField(
          controller: _searchController,
          style: GoogleFonts.poppins(fontSize: 14, color: _kTextPrimary),
          decoration: InputDecoration(
            hintText: 'Search EUR/USD, XAU/USD, BTC...',
            hintStyle: GoogleFonts.poppins(fontSize: 14, color: _kTextMuted),
            prefixIcon: Icon(Icons.search_rounded, color: _kTextMuted, size: 22),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear_rounded, color: _kTextMuted, size: 20),
                    onPressed: () {
                      _searchController.clear();
                      FocusScope.of(context).unfocus();
                    },
                  )
                : null,
            border: InputBorder.none,
            focusedBorder: InputBorder.none,
            enabledBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        separatorBuilder: (_, i) => const SizedBox(width: 8),
        itemCount: _filters.length,
        itemBuilder: (_, i) {
          final filter = _filters[i];
          final bool isActive = _selectedFilter == filter;
          final Color accent = _kCategoryColor[filter] ?? _kBrandYellow;
          return GestureDetector(
            onTap: () {
              setState(() => _selectedFilter = filter);
              _updateApiSubscriptions();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(
                color: isActive ? accent : _kBgSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isActive ? accent : _kBorderMuted,
                  width: 1.2,
                ),
              ),
              child: Text(
                filter,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive ? const Color(0xFF111111) : _kTextMuted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildListContent() {
    final pairs = _filteredPairs;
    if (_pairs.isEmpty) return _buildEmptyState(isErrorState: true);
    if (pairs.isEmpty) return _buildEmptyState(isErrorState: false);
    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      separatorBuilder: (_, i) => const SizedBox(height: 12),
      itemCount: pairs.length,
      itemBuilder: (_, i) => _buildListCard(pairs[i]),
    );
  }

  Widget _buildListCard(Map<String, dynamic> pair) {
    final bool connected = pair['connected'] as bool;
    final bool isUp = pair['up'] as bool;
    final Color catColor = _kCategoryColor[pair['cat']] ?? _kBrandYellow;
    final Color changeColor = isUp ? _kSuccess : const Color(0xFFFF4D4F);

    return GestureDetector(
      onTap: () => _showPairQuickView(pair),
      onLongPress: () => _handleAssetLongPress(pair),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: _kBgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kBorderMuted, width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 46,
              decoration: BoxDecoration(
                color: catColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
              ),
              child: Center(
                child: Text(
                  (pair['short'] as String?) ?? (pair['symbol'] as String?) ?? '',
                  style: GoogleFonts.poppins(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: catColor,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: Icon(
                _favorites.contains(pair['symbol']) ? Icons.star_rounded : Icons.star_border_rounded,
                color: _favorites.contains(pair['symbol']) ? _kBrandYellow : _kTextMuted,
                size: 20,
              ),
              onPressed: () => _toggleFavorite(pair['symbol']),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (pair['name'] as String?) ?? (pair['display_name'] as String?) ?? 'Unknown',
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _kTextPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    (pair['cat'] as String?) ?? 'Forex Majors',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: _kTextMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                connected
                    ? Text(
                        (pair['price']?.toString()) ?? '0.00',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _kTextPrimary,
                          letterSpacing: -0.4,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      )
                    : Text(
                        'Getting price…',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: _kBrandYellow.withValues(alpha: 0.7),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                const SizedBox(height: 4),
                connected
                    ? Row(
                        children: [
                          Icon(
                            isUp ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            size: 12,
                            color: changeColor,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            (pair['change'] as String?) ?? '---',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: changeColor,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: _kTextMuted.withValues(alpha: 0.4),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Streaming',
                            style: GoogleFonts.poppins(
                              fontSize: 10,
                              color: _kTextMuted,
                            ),
                          ),
                        ],
                      ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _showSetAlertSheet(pair),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: catColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Set Alert',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF111111),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridContent() {
    final pairs = _filteredPairs;
    if (_pairs.isEmpty) return _buildEmptyState(isErrorState: true);
    if (pairs.isEmpty) return _buildEmptyState(isErrorState: false);
    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: pairs.length,
      itemBuilder: (_, i) => _buildGridCard(pairs[i]),
    );
  }

  Widget _buildGridCard(Map<String, dynamic> pair) {
    final bool connected = pair['connected'] as bool;
    final bool isUp = pair['up'] as bool;
    final Color catColor = _kCategoryColor[pair['cat']] ?? _kBrandYellow;
    final Color changeColor = isUp ? _kSuccess : const Color(0xFFFF4D4F);

    return GestureDetector(
      onTap: () => _showPairQuickView(pair),
      onLongPress: () => _handleAssetLongPress(pair),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _kBgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kBorderMuted, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: catColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
                  ),
                  child: Text(
                    (pair['short'] as String?) ?? (pair['symbol'] as String?) ?? '',
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: catColor,
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => _toggleFavorite(pair['symbol']),
                      child: Icon(
                        _favorites.contains(pair['symbol']) ? Icons.star_rounded : Icons.star_border_rounded,
                        color: _favorites.contains(pair['symbol']) ? _kBrandYellow : _kTextMuted,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: connected ? _kSuccess : _kTextMuted.withValues(alpha: 0.4),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              (pair['name'] as String?) ?? (pair['display_name'] as String?) ?? 'Unknown',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: _kTextPrimary,
                height: 1.2,
                letterSpacing: -0.2,
              ),
            ),
            const Spacer(),
            connected
                ? Text(
                    (pair['price']?.toString()) ?? '0.00',
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: _kTextPrimary,
                      letterSpacing: -0.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                : Text(
                    'Getting\nprice…',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: _kBrandYellow.withValues(alpha: 0.7),
                      fontStyle: FontStyle.italic,
                      height: 1.3,
                    ),
                  ),
            const SizedBox(height: 4),
            connected
                ? Row(
                    children: [
                      Icon(
                        isUp ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                        size: 12,
                        color: changeColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        (pair['change'] as String?) ?? '---',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: changeColor,
                        ),
                      ),
                    ],
                  )
                : Text(
                    'Streaming Live',
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      color: _kTextMuted,
                    ),
                  ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => _showSetAlertSheet(pair),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: catColor,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Center(
                  child: Text(
                    'Set Alert',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF111111),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPairQuickView(Map<String, dynamic> pair) {
    final String symbol = pair['symbol'] as String? ?? '';
    final Color catColor = _kCategoryColor[pair['cat']] ?? _kBrandYellow;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            _activeQuickViewSetter = setSheetState;
            _activeQuickViewSymbol = symbol;

            final double? livePrice = _lastPrices[symbol];
            final String priceText = livePrice != null
                ? livePrice.toStringAsFixed(livePrice < 10 ? 4 : 2)
                : (pair['price']?.toString() ?? '---');

            final currentPair = _pairs.firstWhere((p) => p['symbol'] == symbol, orElse: () => pair);
            final bool isUp = currentPair['up'] as bool? ?? true;
            final Color changeColor = isUp ? _kSuccess : const Color(0xFFFF4D4F);
            final List<double> history = List<double>.from(_tickHistory[symbol] ?? []);
            final bool connected = currentPair['connected'] as bool? ?? false;

            return Container(
              decoration: BoxDecoration(
                color: _kBgSurface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: _kBorderMuted,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
                        ),
                        child: Text(
                          (pair['short'] as String?) ?? symbol,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: catColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          (pair['name'] as String?) ?? (pair['display_name'] as String?) ?? symbol,
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _kTextPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: connected
                              ? changeColor.withValues(alpha: 0.1)
                              : _kBorderMuted,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (connected)
                              Icon(
                                isUp ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                                size: 12,
                                color: changeColor,
                              ),
                            if (connected) const SizedBox(width: 3),
                            Text(
                              priceText,
                              style: GoogleFonts.poppins(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: connected ? changeColor : _kTextMuted,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Container(
                    height: 100,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _kBorderMuted, width: 1),
                    ),
                    child: history.length < 2
                        ? Center(
                            child: Text(
                              connected ? 'Collecting data…' : 'Waiting for feed',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: _kTextMuted,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: _InteractiveChart(
                              ticks: history,
                              lineColor: changeColor,
                              fillColor: changeColor.withValues(alpha: 0.1),
                            ),
                          ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: _buildQuickActionButton(
                          icon: Icons.candlestick_chart_rounded,
                          label: 'Open Charts',
                          color: _kBrandYellow,
                          onTap: () {
                            Navigator.pop(ctx);
                            if (widget.onAssetSelectedForAlert != null) {
                              widget.onAssetSelectedForAlert!({
                                ...pair,
                                '_action': 'open_chart',
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildQuickActionButton(
                          icon: Icons.notifications_active_rounded,
                          label: 'Set Alert',
                          color: _kSuccess,
                          onTap: () {
                            Navigator.pop(ctx);
                            _showSetAlertSheet(pair);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatefulBuilder(
                          builder: (ctx2, setStar) {
                            final bool starred = _favorites.contains(symbol);
                            return _buildQuickActionButton(
                              icon: starred ? Icons.star_rounded : Icons.star_border_rounded,
                              label: starred ? 'Unfavorite' : 'Favorite',
                              color: starred ? const Color(0xFFFF4D4F) : _kTextMuted,
                              onTap: () {
                                _toggleFavorite(symbol);
                                setStar(() {});
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      _activeQuickViewSymbol = null;
      _activeQuickViewSetter = null;
    });
  }

  Widget _buildQuickActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSetAlertSheet(Map<String, dynamic> pair) {
    if (widget.onAssetSelectedForAlert != null) {
      widget.onAssetSelectedForAlert!(pair);
    }
  }

  Widget _buildEmptyState({bool isErrorState = false}) {
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isErrorState ? Icons.cloud_off_rounded : Icons.search_off_rounded,
                size: 48,
                color: isErrorState ? _kBrandYellow : _kTextMuted.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 14),
              Text(
                isErrorState ? 'Failed to Load Pairs' : 'No pairs found',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isErrorState
                    ? 'Check your connection or try manual reload'
                    : 'Try a different search or filter',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: _kTextMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonLoader() {
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.85,
      ),
      itemCount: 8,
      itemBuilder: (context, index) => Container(
        decoration: BoxDecoration(
          color: _kBorderMuted.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Future<void> _handleAssetLongPress(Map<String, dynamic> pair) async {
    final isPro = await ProService().isUserPro();
    if (!isPro) {
      if (widget.onShowProUpsell != null) {
        widget.onShowProUpsell!();
      }
      return;
    }
    setState(() {
      _longPressedSymbol = pair['symbol'];
    });
  }

  Widget _buildInteractiveOverlay() {
    final pair = _pairs.firstWhere(
      (p) => p['symbol'] == _longPressedSymbol,
      orElse: () => <String, dynamic>{},
    );
    if (pair.isEmpty) return const SizedBox.shrink();

    final isFavorited = _favorites.contains(pair['symbol']);

    return GestureDetector(
      onTap: () => setState(() => _longPressedSymbol = null),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: Container(
          color: Colors.black.withValues(alpha: 0.82),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'QUICK ACTIONS',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: _kBrandYellow,
                    letterSpacing: 1.5,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: IgnorePointer(
                    child: Material(
                      color: Colors.transparent,
                      child: _buildListCard(pair),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildQuickActionButton(
                      icon: Icons.notification_add_rounded,
                      label: 'Set Alert',
                      color: _kBrandYellow,
                      onTap: () {
                        setState(() => _longPressedSymbol = null);
                        _showSetAlertSheet(pair);
                      },
                    ),
                    const SizedBox(width: 24),
                    _buildQuickActionButton(
                      icon: isFavorited ? Icons.star_border_rounded : Icons.star_rounded,
                      label: isFavorited ? 'Unfavorite' : 'Favorite',
                      color: isFavorited ? const Color(0xFFFF4D4F) : _kSuccess,
                      onTap: () {
                        _toggleFavorite(pair['symbol']);
                        setState(() => _longPressedSymbol = null);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> ticks;
  final Color lineColor;
  final Color fillColor;
  final int? selectedIndex;

  const _SparklinePainter({
    required this.ticks,
    required this.lineColor,
    required this.fillColor,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (ticks.length < 2) return;

    final double minVal = ticks.reduce((a, b) => a < b ? a : b);
    final double maxVal = ticks.reduce((a, b) => a > b ? a : b);
    final double range = (maxVal - minVal) == 0 ? 1 : maxVal - minVal;
    const double padding = 16;

    final List<Offset> points = [];
    for (int i = 0; i < ticks.length; i++) {
      final double x = (i / (ticks.length - 1)) * size.width;
      final double y = padding + ((maxVal - ticks[i]) / range) * (size.height - 2 * padding);
      points.add(Offset(x, y));
    }

    final Paint linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Paint fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.25),
          lineColor.withValues(alpha: 0.00),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;

    final Path linePath = Path();
    final Path fillPath = Path();

    if (points.isNotEmpty) {
      linePath.moveTo(points[0].dx, points[0].dy);
      fillPath.moveTo(points[0].dx, size.height);
      fillPath.lineTo(points[0].dx, points[0].dy);

      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final double controlX1 = p0.dx + (p1.dx - p0.dx) / 2.0;
        linePath.cubicTo(controlX1, p0.dy, controlX1, p1.dy, p1.dx, p1.dy);
        fillPath.cubicTo(controlX1, p0.dy, controlX1, p1.dy, p1.dx, p1.dy);
      }
      fillPath.lineTo(points.last.dx, size.height);
      fillPath.close();
    }

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, linePaint);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.ticks != ticks || old.lineColor != lineColor || old.selectedIndex != selectedIndex;
}

class _InteractiveChart extends StatefulWidget {
  final List<double> ticks;
  final Color lineColor;
  final Color fillColor;

  const _InteractiveChart({
    required this.ticks,
    required this.lineColor,
    required this.fillColor,
  });

  @override
  State<_InteractiveChart> createState() => _InteractiveChartState();
}

class _InteractiveChartState extends State<_InteractiveChart> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _SparklinePainter(
        ticks: widget.ticks,
        lineColor: widget.lineColor,
        fillColor: widget.fillColor,
        selectedIndex: _selectedIndex,
      ),
    );
  }
}
