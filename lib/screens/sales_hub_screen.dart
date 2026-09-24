import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import 'animated_charts.dart';
import 'day_sales_screen.dart';
import 'daywise_sales_screen.dart';
import 'monthly_sales_screen.dart';

/// Sales tab — landing hub for all sales-related modules.
/// Gradient hero (built entirely from AppColors) shows this week's total
/// (animated count-up), growth vs the previous week, and an animated
/// trend line — then a plain module list sits on a light sheet below.
class SalesHubScreen extends StatefulWidget {
  const SalesHubScreen({super.key});

  @override
  State<SalesHubScreen> createState() => _SalesHubScreenState();
}

class _SalesHubScreenState extends State<SalesHubScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

  bool _loading = true;
  List<TrendPoint> _weekTrend = [];
  double _currentWeekTotal = 0;
  double _previousWeekTotal = 0;

  double get _growthPercent {
    if (_previousWeekTotal <= 0) return _currentWeekTotal > 0 ? 100 : 0;
    return ((_currentWeekTotal - _previousWeekTotal) / _previousWeekTotal) * 100;
  }

  @override
  void initState() {
    super.initState();
    _fetchWeekTrend();
  }

  Future<void> _fetchWeekTrend() async {
    setState(() => _loading = true);
    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      // Pull 14 days so we can compare this week vs the previous one.
      final uri = Uri.parse('$_baseUrl/mobile/daywise-sales/').replace(queryParameters: {
        'client_id': clientId,
        'limit': '14',
      });
      final response = await http.get(uri);
      if (response.statusCode != 200) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();

      double parseAmount(Map<String, dynamic> json) {
        final raw = json['amount'];
        return raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '') ?? 0.0;
      }

      // Data is newest-first: [0..6] = this week, [7..13] = previous week.
      final currentRaw = data.take(7).toList();
      final previousRaw = data.length > 7 ? data.skip(7).take(7).toList() : <Map<String, dynamic>>[];

      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final points = currentRaw.reversed.map((json) {
        final amount = parseAmount(json);
        final date = DateTime.tryParse(json['date']?.toString() ?? '');
        final label = date != null ? weekdays[date.weekday - 1] : '?';
        return TrendPoint(label, amount);
      }).toList();

      final currentTotal = currentRaw.fold<double>(0, (s, j) => s + parseAmount(j));
      final previousTotal = previousRaw.fold<double>(0, (s, j) => s + parseAmount(j));

      if (!mounted) return;
      setState(() {
        _loading = false;
        _weekTrend = points;
        _currentWeekTotal = currentTotal;
        _previousWeekTotal = previousTotal;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatCompact(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    final isUp = _growthPercent >= 0;
    final growthColor = isUp ? AppColors.primaryLight : AppColors.error;

    return Scaffold(
      backgroundColor: AppColors.primaryDark,
      body: Column(
        children: [
          // ── Gradient hero: total, growth, animated trend line ──
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primaryDark, AppColors.green],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              rs(context, 20),
              MediaQuery.of(context).padding.top + rs(context, 18),
              rs(context, 20),
              rs(context, 6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'SALES · THIS WEEK',
                      style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w700, color: AppColors.primaryLight, letterSpacing: 1.1),
                    ),
                    GestureDetector(
                      onTap: _fetchWeekTrend,
                      child: Container(
                        width: rs(context, 30),
                        height: rs(context, 30),
                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(rs(context, 9))),
                        child: Icon(Icons.refresh_rounded, color: Colors.white.withOpacity(0.85), size: 16),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: rs(context, 6)),
                _loading
                    ? Text('…', style: headlineFont(fontSize: rs(context, 40), color: AppColors.white))
                    : AnimatedCountUpText(
                        value: _currentWeekTotal,
                        format: _formatCompact,
                        style: headlineFont(fontSize: rs(context, 40), color: AppColors.white),
                      ),
                SizedBox(height: rs(context, 4)),
                Row(
                  children: [
                    Icon(isUp ? Icons.arrow_outward_rounded : Icons.south_east_rounded, size: 14, color: growthColor),
                    SizedBox(width: rs(context, 4)),
                    Text(
                      '${_growthPercent.abs().toStringAsFixed(1)}% vs last week',
                      style: TextStyle(fontSize: rs(context, 12.5), fontWeight: FontWeight.w600, color: growthColor),
                    ),
                  ],
                ),
                SizedBox(height: rs(context, 8)),
                _loading
                    ? SizedBox(height: rs(context, 92), child: const Center(child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2)))
                    : AnimatedHeroLineChart(points: _weekTrend, lineColor: AppColors.primaryLight),
              ],
            ),
          ),

          // ── Light sheet: module list ──
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.only(topLeft: Radius.circular(rs(context, 22)), topRight: Radius.circular(rs(context, 22))),
              ),
              child: RefreshIndicator(
                onRefresh: _fetchWeekTrend,
                color: AppColors.green,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(rs(context, 18), rs(context, 20), rs(context, 18), rs(context, 20)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('MODULES', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.2)),
                      SizedBox(height: rs(context, 12)),
                      StaggeredFadeSlide(
                        index: 0,
                        child: HubModuleCard(
                          title: 'Daily sales',
                          subtitle: 'Every bill for a chosen date',
                          icon: Icons.receipt_long,
                          iconColor: AppColors.green,
                          iconBg: AppColors.green.withOpacity(0.12),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DaySalesScreen())),
                        ),
                      ),
                      SizedBox(height: rs(context, 14)),
                      StaggeredFadeSlide(
                        index: 1,
                        child: HubModuleCard(
                          title: 'Daywise sales',
                          subtitle: 'Totals grouped by day',
                          icon: Icons.bar_chart,
                          iconColor: AppColors.green,
                          iconBg: AppColors.green.withOpacity(0.12),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DaywiseSalesScreen())),
                        ),
                      ),
                      SizedBox(height: rs(context, 14)),
                      StaggeredFadeSlide(
                        index: 2,
                        child: HubModuleCard(
                          title: 'Monthly sales',
                          subtitle: 'Totals grouped by month & FY',
                          icon: Icons.calendar_month,
                          iconColor: AppColors.green,
                          iconBg: AppColors.green.withOpacity(0.12),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MonthlySalesScreen())),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}