import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import 'animated_charts.dart';
import 'settings_screen.dart';
import 'menu_screen.dart';
import 'sales_hub_screen.dart';
import 'summary_hub_screen.dart';

/// Home tab — colored header (matches the app's primary green, same idea as
/// the Sales/Summary hub headers), a compact "today's sales" card that sits
/// right below the header, a big swipeable one-at-a-time module carousel
/// with real background artwork, then the animated weekly/monthly trend
/// chart. Every number on this screen is fetched live from the API — no
/// demo/placeholder data anywhere.
///
/// NOTE: `assets/summary1.jpg` must be registered in pubspec.yaml under
/// `flutter: assets:` alongside `assets/menu1.jpg` and `assets/sales.jpg`
/// if it isn't already, or the asset image will silently fall back to the
/// tinted-color placeholder.
class HomeScreen extends StatefulWidget {
  final String username;
  const HomeScreen({super.key, required this.username});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Which range the trend chart is currently showing.
enum _TrendRange { week, month }

class _ModuleCardData {
  final String title;
  final String subtitle;
  final List<String> contents;
  final IconData icon;
  final Color accent;
  final String imageUrl;
  final bool isAsset;
  final VoidCallback Function(BuildContext) onTapBuilder;

  const _ModuleCardData({
    required this.title,
    required this.subtitle,
    required this.contents,
    required this.icon,
    required this.accent,
    required this.imageUrl,
    this.isAsset = false,
    required this.onTapBuilder,
  });
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late final AnimationController _headerController;
  late final PageController _moduleController;

  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

  bool _statsLoading = true;
  int? _todayOrders;
  double? _todaySales;

  bool _trendLoading = true;
  List<TrendPoint> _trendPoints = [];
  _TrendRange _trendRange = _TrendRange.week;

  int _modulePage = 0;

  late final List<_ModuleCardData> _moduleCards = [
    _ModuleCardData(
      title: 'Menu',
      subtitle: 'Browse and manage menu items',
      contents: const ['ITEMS', 'CATEGORIES', 'PRICING'],
      icon: Icons.menu_book_rounded,
      accent: const Color(0xFF3D7A2A),
      imageUrl: 'assets/menu1.jpg',
      isAsset: true,
      onTapBuilder: (context) => () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const MenuScreen()),
          ),
    ),
    _ModuleCardData(
      title: 'Sales',
      subtitle: 'Daily, daywise and monthly sales',
      contents: const ['DAILY SALES', 'DAYWISE SALES', 'MONTHLY SALES'],
      icon: Icons.point_of_sale_rounded,
      accent: AppColors.green,
      imageUrl: 'assets/sales.jpg',
      isAsset: true,
      onTapBuilder: (context) => () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SalesHubScreen()),
          ),
    ),
    _ModuleCardData(
      title: 'Summary',
      subtitle: 'Item and type-wise breakdown',
      contents: const ['ITEM SUMMARY', 'TYPE SUMMARY'],
      icon: Icons.insights_rounded,
      accent: AppColors.green,
      imageUrl: 'assets/summary1.jpg',
      isAsset: true,
      onTapBuilder: (context) => () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SummaryHubScreen()),
          ),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _headerController = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))..forward();
    _moduleController = PageController(viewportFraction: 0.88);
    _fetchTodayStats();
    _fetchTrend(_TrendRange.week);
  }

  @override
  void dispose() {
    _headerController.dispose();
    _moduleController.dispose();
    super.dispose();
  }

  String _fmtQueryDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetchTodayStats() async {
    setState(() => _statsLoading = true);
    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() => _statsLoading = false);
        return;
      }

      final uri = Uri.parse('$_baseUrl/mobile/daily-sales/').replace(queryParameters: {
        'client_id': clientId,
        'date': _fmtQueryDate(DateTime.now()),
      });
      final response = await http.get(uri);
      if (response.statusCode != 200) {
        setState(() => _statsLoading = false);
        return;
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawTotal = body['total_amount'];
      setState(() {
        _statsLoading = false;
        _todayOrders = int.tryParse(body['total_bills']?.toString() ?? '');
        _todaySales = rawTotal is num ? rawTotal.toDouble() : double.tryParse(rawTotal?.toString() ?? '');
      });
    } catch (_) {
      if (mounted) setState(() => _statsLoading = false);
    }
  }

  /// Fetches the trend chart's data for either the 7-day or 30-day range.
  /// Both use the same daywise-sales endpoint, just with a different limit.
  Future<void> _fetchTrend(_TrendRange range) async {
    setState(() {
      _trendLoading = true;
      _trendRange = range;
    });
    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() => _trendLoading = false);
        return;
      }

      final limit = range == _TrendRange.week ? 7 : 30;
      final uri = Uri.parse('$_baseUrl/mobile/daywise-sales/').replace(queryParameters: {
        'client_id': clientId,
        'limit': '$limit',
      });
      final response = await http.get(uri);
      if (response.statusCode != 200) {
        setState(() => _trendLoading = false);
        return;
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();

      // API returns most-recent first; reverse so the chart reads left→right
      // chronologically.
      final chronological = data.take(limit).toList().reversed.toList();
      final n = chronological.length;
      // For the 30-day view, labelling every single day is too cramped —
      // only label roughly every 5th day plus the last one.
      final labelStep = range == _TrendRange.week ? 1 : (n / 6).ceil().clamp(1, n);

      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

      final points = List.generate(n, (i) {
        final json = chronological[i];
        final rawAmount = json['amount'];
        final amount = rawAmount is num ? rawAmount.toDouble() : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
        final date = DateTime.tryParse(json['date']?.toString() ?? '');

        String label = '';
        if (date != null) {
          if (range == _TrendRange.week) {
            label = weekdays[date.weekday - 1];
          } else if (i % labelStep == 0 || i == n - 1) {
            label = '${date.day}';
          }
        }
        return TrendPoint(label, amount);
      });

      setState(() {
        _trendLoading = false;
        _trendPoints = points;
      });
    } catch (_) {
      if (mounted) setState(() => _trendLoading = false);
    }
  }

  void _onTrendRangeChanged(_TrendRange range) {
    if (range == _trendRange) return;
    _fetchTrend(range);
  }

  Future<void> _refreshAll() async {
    await Future.wait([_fetchTodayStats(), _fetchTrend(_trendRange)]);
  }

  String _formatCompact(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  /// Compares the two most-recent points in the currently loaded trend data
  /// (today vs. the day before) to produce the "vs yesterday" badge — no
  /// extra API call needed since the trend fetch already has it.
  String _vsYesterdayLabel() {
    if (_trendPoints.length < 2) return '—';
    final today = _trendPoints.last.value;
    final prev = _trendPoints[_trendPoints.length - 2].value;
    if (prev == 0) return today > 0 ? '+100%' : '—';
    final pct = (today - prev) / prev * 100;
    final sign = pct >= 0 ? '+' : '';
    return '$sign${pct.toStringAsFixed(0)}%';
  }

  bool _vsYesterdayIsPositive() {
    if (_trendPoints.length < 2) return true;
    final today = _trendPoints.last.value;
    final prev = _trendPoints[_trendPoints.length - 2].value;
    return today >= prev;
  }

  double get _trendTotal => _trendPoints.fold<double>(0, (s, p) => s + p.value);

  @override
  Widget build(BuildContext context) {
    final avgBill = (_statsLoading || _todayOrders == null || _todayOrders == 0 || _todaySales == null)
        ? '—'
        : '₹${(_todaySales! / _todayOrders!).toStringAsFixed(0)}';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // ── Colored header — same accent as the rest of the app ──
          FadeTransition(
            opacity: _headerController,
            child: Container(
              width: double.infinity,
              color: AppColors.green,
              padding: EdgeInsets.fromLTRB(
                rs(context, 18),
                MediaQuery.of(context).padding.top + rs(context, 10),
                rs(context, 18),
                rs(context, 14),
              ),
              child: Row(
                children: [
                 SizedBox(
                  width: rs(context, 56),
                  height: rs(context, 56),
                  child: OverflowBox(
                    maxWidth: rs(context, 98),
                    maxHeight: rs(context, 98),
                    child: Image.asset(
                      'assets/white-logo-only.png',
                      width: rs(context, 98),
                      height: rs(context, 98),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                  SizedBox(width: rs(context, 4)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: 'Dine',
                                style: TextStyle(fontFamily: 'Roboto', fontSize: rs(context, 32), fontWeight: FontWeight.w900, letterSpacing: 0.2, color: Colors.white),
                              ),
                              TextSpan(
                                text: 'PRO',
                                style: TextStyle(fontFamily: 'Roboto', fontSize: rs(context, 32), fontWeight: FontWeight.w900, letterSpacing: 0.5, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: rs(context, 3)),
                        Text(
                          widget.username.toUpperCase(),
                          style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w500, letterSpacing: 0.5, color: Colors.white.withOpacity(0.85)),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => SettingsScreen(username: widget.username)),
                    ),
                    child: Container(
                      width: rs(context, 44),
                      height: rs(context, 44),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 12))),
                      child: const Icon(Icons.settings_outlined, color: Colors.white, size: 22),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Scrollable body ──
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshAll,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(bottom: rs(context, 28)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Today's sales card — compact, sits cleanly below ──
                    // ── the header with clear breathing room before the ──
                    // ── "Your modules" section beneath it ──
                    SizedBox(height: rs(context, 12)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: rs(context, 16)),
                      child: Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 10)),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(rs(context, 14)),
                          border: Border.all(color: AppColors.border),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("TODAY'S SALES", style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, letterSpacing: 0.6, color: const Color(0xFF9A9A94))),
                            SizedBox(height: rs(context, 3)),
                            Text(
                              _statsLoading ? '…' : (_todaySales != null ? _formatCompact(_todaySales!) : '—'),
                              style: headlineFont(fontSize: rs(context, 19), color: AppColors.textPrimary),
                            ),
                            SizedBox(height: rs(context, 8)),
                            Row(
                              children: [
                                _heroStat(context, 'Orders', _statsLoading ? '…' : (_todayOrders?.toString() ?? '—')),
                                SizedBox(width: rs(context, 18)),
                                _heroStat(context, 'Avg bill', avgBill),
                                SizedBox(width: rs(context, 18)),
                                _heroStat(
                                  context,
                                  'vs yesterday',
                                  _trendLoading ? '…' : _vsYesterdayLabel(),
                                  valueColor: _vsYesterdayIsPositive() ? const Color(0xFF3B6D11) : const Color(0xFFA32D2D),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: rs(context, 22)),

                    // ── Modules — big, one-at-a-time swipeable carousel ──
                    Padding(
                      padding: EdgeInsets.fromLTRB(rs(context, 16), 0, rs(context, 16), rs(context, 12)),
                      child: Text('Your modules', style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    ),
                    SizedBox(
                      height: rs(context, 180),
                      child: PageView.builder(
                        controller: _moduleController,
                        itemCount: _moduleCards.length,
                        onPageChanged: (i) => setState(() => _modulePage = i),
                        itemBuilder: (context, i) => Padding(
                          padding: EdgeInsets.symmetric(horizontal: rs(context, 6)),
                          child: _ModuleCard(data: _moduleCards[i]),
                        ),
                      ),
                    ),
                    SizedBox(height: rs(context, 10)),
                    Center(child: _pageDots(context)),

                    // ── Sales trend — animated line chart, Week/Month toggle ──
                    Padding(
                      padding: EdgeInsets.fromLTRB(rs(context, 16), rs(context, 24), rs(context, 16), 0),
                      child: Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(rs(context, 16)),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(rs(context, 16)),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _trendRange == _TrendRange.week ? 'WEEKLY TREND' : 'MONTHLY TREND',
                                      style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 1.2),
                                    ),
                                    SizedBox(height: rs(context, 4)),
                                    Text(
                                      _trendLoading ? '…' : _formatCompact(_trendTotal),
                                      style: headlineFont(fontSize: rs(context, 17), color: AppColors.green),
                                    ),
                                  ],
                                ),
                                _rangeToggle(context),
                              ],
                            ),
                            SizedBox(height: rs(context, 14)),
                            _trendLoading
                                ? SizedBox(height: rs(context, 110), child: const Center(child: CircularProgressIndicator()))
                                : AnimatedTrendLineChart(
                                    points: _trendPoints,
                                    accent: AppColors.green,
                                    formatValue: _formatCompact,
                                  ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroStat(BuildContext context, String label, String value, {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: rs(context, 10), color: const Color(0xFF9A9A94))),
        SizedBox(height: rs(context, 2)),
        Text(value, style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: valueColor ?? AppColors.textPrimary)),
      ],
    );
  }

  Widget _pageDots(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(_moduleCards.length, (i) {
        final active = i == _modulePage;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: EdgeInsets.symmetric(horizontal: rs(context, 3)),
          width: active ? rs(context, 18) : rs(context, 6),
          height: rs(context, 6),
          decoration: BoxDecoration(
            color: active ? AppColors.green : const Color(0xFFD9D9D0),
            borderRadius: BorderRadius.circular(rs(context, 3)),
          ),
        );
      }),
    );
  }

  /// The Week / Month segmented control above the trend chart.
  Widget _rangeToggle(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(rs(context, 2)),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F0EA),
        borderRadius: BorderRadius.circular(rs(context, 8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _rangePill(context, 'Week', _TrendRange.week),
          _rangePill(context, 'Month', _TrendRange.month),
        ],
      ),
    );
  }

  Widget _rangePill(BuildContext context, String label, _TrendRange range) {
    final active = _trendRange == range;
    return GestureDetector(
      onTap: () => _onTrendRangeChanged(range),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(horizontal: rs(context, 10), vertical: rs(context, 5)),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(rs(context, 6)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: rs(context, 11),
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.textPrimary : const Color(0xFF9A9A94),
          ),
        ),
      ),
    );
  }
}

/// One big background-image module card for the home carousel.
/// Falls back to a solid tinted color + icon if the image fails to load
/// (e.g. asset not yet registered in pubspec.yaml).
class _ModuleCard extends StatefulWidget {
  final _ModuleCardData data;
  const _ModuleCard({required this.data});

  @override
  State<_ModuleCard> createState() => _ModuleCardState();
}

class _ModuleCardState extends State<_ModuleCard> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapUp: (_) => setState(() => _scale = 1.0),
      onTapCancel: () => setState(() => _scale = 1.0),
      onTap: data.onTapBuilder(context),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 100),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(rs(context, 20)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Background artwork.
              data.isAsset
                  ? Image.asset(
                      data.imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(color: data.accent.withOpacity(0.22)),
                    )
                  : Image.network(
                      data.imageUrl,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Container(color: data.accent.withOpacity(0.18));
                      },
                      errorBuilder: (context, error, stackTrace) => Container(color: data.accent.withOpacity(0.22)),
                    ),
              // Uniform dark veil across the whole card so text stays legible
              // no matter how bright the underlying photo is...
              Container(color: Colors.black.withOpacity(0.22)),
              // ...plus a stronger gradient toward the bottom where the
              // title/subtitle/tags sit.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withOpacity(0.0), Colors.black.withOpacity(0.72)],
                    stops: const [0.30, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: rs(context, 16),
                right: rs(context, 16),
                bottom: rs(context, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Small content tags — what's inside this module.
                    Wrap(
                      spacing: rs(context, 6),
                      runSpacing: rs(context, 6),
                      children: data.contents
                          .map((tag) => Container(
                                padding: EdgeInsets.symmetric(horizontal: rs(context, 8), vertical: rs(context, 3)),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.20),
                                  borderRadius: BorderRadius.circular(rs(context, 20)),
                                  border: Border.all(color: Colors.white.withOpacity(0.35), width: 0.6),
                                ),
                                child: Text(
                                  tag,
                                  style: TextStyle(fontSize: rs(context, 8.5), fontWeight: FontWeight.w700, letterSpacing: 0.4, color: Colors.white),
                                ),
                              ))
                          .toList(),
                    ),
                    SizedBox(height: rs(context, 8)),
                    Row(
                      children: [
                        Container(
                          width: rs(context, 40),
                          height: rs(context, 40),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: Colors.white.withOpacity(0.24), borderRadius: BorderRadius.circular(rs(context, 12))),
                          child: Icon(data.icon, color: Colors.white, size: rs(context, 20)),
                        ),
                        SizedBox(width: rs(context, 12)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data.title.toUpperCase(),
                                style: TextStyle(
                                  fontSize: rs(context, 20),
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: Colors.white,
                                  shadows: [Shadow(color: Colors.black.withOpacity(0.35), blurRadius: 6, offset: const Offset(0, 1))],
                                ),
                              ),
                              SizedBox(height: rs(context, 2)),
                              Text(
                                data.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: rs(context, 11.5), color: Colors.white.withOpacity(0.92)),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios_rounded, color: Colors.white.withOpacity(0.9), size: rs(context, 14)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}