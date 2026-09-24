// category_summary_screen.dart
//
// PRO-LEVEL Category Summary module for DinePro.
// Wired live to: GET /api/mobile/today-category-summary/
// No demo/mock data — every number on this screen comes from the API.
//
// ── ASSUMPTIONS (please verify / adjust) ──────────────────────────────────
// 1. HTTP client: this file uses the `http` package. Add to pubspec.yaml if
//    not already present:
//        dependencies:
//          http: ^1.2.0
// 2. client_id source: assumed to come from `LicenseStorage.getClientId()`
//    (mirroring the LicenseStorage/SessionStorage pattern used elsewhere in
//    the app, e.g. license_activation_screen.dart). If the real accessor is
//    named differently, only `_loadClientId()` below needs to change.
// 3. Base URL: hardcoded to https://dineprosyncapi.imcbs.com/api — move to
//    a shared ApiConfig/Constants file if you already have one.
// ────────────────────────────────────────────────────────────────────────

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart'; // ASSUMPTION — adjust path/class if different

const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

// ─────────────────────────────────────────────────────────────────────────
// MODELS
// ─────────────────────────────────────────────────────────────────────────

class CategoryStat {
  final String date;
  final String categoryCode;
  final String categoryName;
  final double qty;
  final double amount;

  const CategoryStat({
    required this.date,
    required this.categoryCode,
    required this.categoryName,
    required this.qty,
    required this.amount,
  });

  factory CategoryStat.fromJson(Map<String, dynamic> json) {
    return CategoryStat(
      date: json['date']?.toString() ?? '',
      categoryCode: json['category_code']?.toString() ?? '',
      categoryName: json['category_name']?.toString() ?? 'Unknown',
      qty: (json['qty'] as num?)?.toDouble() ?? 0.0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class CategorySummaryResponse {
  final int total;
  final double? grandQty;
  final double? grandAmount;
  final List<CategoryStat> data;

  const CategorySummaryResponse({
    required this.total,
    required this.grandQty,
    required this.grandAmount,
    required this.data,
  });

  factory CategorySummaryResponse.fromJson(Map<String, dynamic> json) {
    return CategorySummaryResponse(
      total: (json['total'] as num?)?.toInt() ?? 0,
      grandQty: (json['grand_qty'] as num?)?.toDouble(),
      grandAmount: (json['grand_amount'] as num?)?.toDouble(),
      data: (json['data'] as List<dynamic>? ?? [])
          .map((e) => CategoryStat.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Categories merged/summed by category_code, in case the API returns
  /// multiple date rows for the same category within a range.
  List<CategoryStat> get merged {
    final Map<String, CategoryStat> map = {};
    for (final row in data) {
      final existing = map[row.categoryCode];
      if (existing == null) {
        map[row.categoryCode] = row;
      } else {
        map[row.categoryCode] = CategoryStat(
          date: existing.date,
          categoryCode: existing.categoryCode,
          categoryName: existing.categoryName,
          qty: existing.qty + row.qty,
          amount: existing.amount + row.amount,
        );
      }
    }
    final list = map.values.toList();
    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list;
  }
}

// ─────────────────────────────────────────────────────────────────────────
// API SERVICE
// ─────────────────────────────────────────────────────────────────────────

class CategorySummaryApi {
  static Future<CategorySummaryResponse> fetch({
    required String clientId,
    String? date,
    String? dateFrom,
    String? dateTo,
    String? categoryCode,
    String? search,
  }) async {
    final params = <String, String>{'client_id': clientId};
    if (date != null) {
      params['date'] = date;
    } else {
      if (dateFrom != null) params['date_from'] = dateFrom;
      if (dateTo != null) params['date_to'] = dateTo;
    }
    if (categoryCode != null && categoryCode.isNotEmpty) {
      params['category_code'] = categoryCode;
    }
    if (search != null && search.isNotEmpty) {
      params['search'] = search;
    }

    final uri = Uri.parse('$_baseUrl/mobile/today-category-summary/')
        .replace(queryParameters: params);

    final response = await http.get(uri).timeout(const Duration(seconds: 20));

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return CategorySummaryResponse.fromJson(body);
    } else {
      String message = 'Request failed (${response.statusCode})';
      try {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['error'] != null) message = body['error'].toString();
      } catch (_) {}
      throw Exception(message);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────
// SCREEN
// ─────────────────────────────────────────────────────────────────────────

enum _Period { today, week, month, custom }

class CategorySummaryScreen extends StatefulWidget {
  const CategorySummaryScreen({super.key});

  @override
  State<CategorySummaryScreen> createState() => _CategorySummaryScreenState();
}

class _CategorySummaryScreenState extends State<CategorySummaryScreen> {
  _Period _period = _Period.today;
  DateTimeRange? _customRange;

  String? _clientId;
  Timer? _debounce;
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';

  Future<CategorySummaryResponse>? _future;

  static const List<Color> _palette = [
    Color(0xFF1B5E20),
    Color(0xFF2E7D32),
    Color(0xFFA8D87B),
    Color(0xFF66BB6A),
    Color(0xFFFFA726),
    Color(0xFF29B6F6),
    Color(0xFFEF5350),
    Color(0xFFAB47BC),
    Color(0xFF26A69A),
    Color(0xFFFFCA28),
    Color(0xFF8D6E63),
    Color(0xFF5C6BC0),
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final id = await LicenseStorage.getClientId(); // ASSUMPTION — see header note
    setState(() => _clientId = id);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  ({String? date, String? from, String? to}) _resolveDates() {
    final now = DateTime.now();
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    switch (_period) {
      case _Period.today:
        return (date: fmt(now), from: null, to: null);
      case _Period.week:
        final from = now.subtract(const Duration(days: 6));
        return (date: null, from: fmt(from), to: fmt(now));
      case _Period.month:
        final from = DateTime(now.year, now.month, 1);
        return (date: null, from: fmt(from), to: fmt(now));
      case _Period.custom:
        if (_customRange == null) return (date: fmt(now), from: null, to: null);
        return (date: null, from: fmt(_customRange!.start), to: fmt(_customRange!.end));
    }
  }

  void _load() {
    if (_clientId == null || _clientId!.isEmpty) {
      setState(() {
        _future = Future.error(Exception('No client ID found. Please re-activate your license.'));
      });
      return;
    }
    final dates = _resolveDates();
    setState(() {
      _future = CategorySummaryApi.fetch(
        clientId: _clientId!,
        date: dates.date,
        dateFrom: dates.from,
        dateTo: dates.to,
        search: _search,
      );
    });
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _search = value.trim();
      _load();
    });
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showModalBottomSheet<DateTimeRange>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DateRangePickerSheet(
        initialRange: _customRange ??
            DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now),
        lastDate: now,
      ),
    );
    if (picked != null) {
      setState(() {
        _customRange = picked;
        _period = _Period.custom;
      });
      _load();
    }
  }

  String _formatMoney(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.green,
              onRefresh: () async => _load(),
              child: FutureBuilder<CategorySummaryResponse>(
                future: _future,
                builder: (context, snapshot) {
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.all(rs(context, 14)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildPeriodToggle(context),
                        SizedBox(height: rs(context, 12)),
                        _buildSearchBar(context),
                        SizedBox(height: rs(context, 14)),
                        _buildBody(context, snapshot),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.green,
      padding: EdgeInsets.fromLTRB(rs(context, 18), MediaQuery.of(context).padding.top + rs(context, 14), rs(context, 18), rs(context, 18)),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: rs(context, 36),
              height: rs(context, 36),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 10))),
              child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
            ),
          ),
          SizedBox(width: rs(context, 12)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Category Summary', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
              Text('KOT sales by category', style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodToggle(BuildContext context) {
    final options = [
      (_Period.today, 'Today'),
      (_Period.week, '7 Days'),
      (_Period.month, 'This Month'),
      (_Period.custom, 'Custom'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 12)),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: options.map((opt) {
          final active = _period == opt.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                if (opt.$1 == _Period.custom) {
                  _pickCustomRange();
                } else {
                  setState(() => _period = opt.$1);
                  _load();
                }
              },
              child: Container(
                color: active ? AppColors.green : Colors.white,
                padding: EdgeInsets.symmetric(vertical: rs(context, 10)),
                alignment: Alignment.center,
                child: Text(
                  opt.$2,
                  style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: active ? Colors.white : const Color(0xFFAAAAAA)),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 12)),
        border: Border.all(color: AppColors.border),
      ),
      padding: EdgeInsets.symmetric(horizontal: rs(context, 12)),
      child: Row(
        children: [
          Icon(Icons.search, size: rs(context, 18), color: const Color(0xFFBBBBBB)),
          SizedBox(width: rs(context, 8)),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              style: TextStyle(fontSize: rs(context, 13), color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: 'Search category...',
                hintStyle: TextStyle(fontSize: rs(context, 13), color: const Color(0xFFBBBBBB)),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: rs(context, 12)),
              ),
            ),
          ),
          if (_searchCtrl.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                _searchCtrl.clear();
                _search = '';
                _load();
              },
              child: Icon(Icons.close, size: rs(context, 16), color: const Color(0xFFBBBBBB)),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, AsyncSnapshot<CategorySummaryResponse> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Padding(
        padding: EdgeInsets.only(top: rs(context, 60)),
        child: Center(child: CircularProgressIndicator(color: AppColors.green)),
      );
    }

    if (snapshot.hasError) {
      return Padding(
        padding: EdgeInsets.only(top: rs(context, 40)),
        child: Column(
          children: [
            Icon(Icons.wifi_off_rounded, size: rs(context, 40), color: const Color(0xFFBBBBBB)),
            SizedBox(height: rs(context, 10)),
            Text(
              snapshot.error.toString().replaceFirst('Exception: ', ''),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: rs(context, 12), color: const Color(0xFF999999)),
            ),
            SizedBox(height: rs(context, 14)),
            GestureDetector(
              onTap: _load,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: rs(context, 20), vertical: rs(context, 10)),
                decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(rs(context, 10))),
                child: Text('Retry', style: TextStyle(fontSize: rs(context, 13), color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      );
    }

    final result = snapshot.data;
    if (result == null || result.data.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: rs(context, 40)),
        child: Column(
          children: [
            Icon(Icons.pie_chart_outline, size: rs(context, 40), color: const Color(0xFFBBBBBB)),
            SizedBox(height: rs(context, 10)),
            Text('No category sales for this period', style: TextStyle(fontSize: rs(context, 13), color: const Color(0xFF999999))),
          ],
        ),
      );
    }

    final categories = result.merged;
    final grandAmount = result.grandAmount ?? categories.fold<double>(0, (s, c) => s + c.amount);
    final grandQty = result.grandQty ?? categories.fold<double>(0, (s, c) => s + c.qty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPieCard(context, categories, grandAmount, grandQty),
        SizedBox(height: rs(context, 14)),
        Text('BREAKDOWN', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 1.2)),
        SizedBox(height: rs(context, 10)),
        ...List.generate(categories.length, (i) {
          return Padding(
            padding: EdgeInsets.only(bottom: rs(context, 10)),
            child: _CategoryCard(
              stat: categories[i],
              color: _palette[i % _palette.length],
              share: grandAmount > 0 ? categories[i].amount / grandAmount : 0,
              formatMoney: _formatMoney,
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPieCard(BuildContext context, List<CategoryStat> categories, double grandAmount, double grandQty) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 16)),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(rs(context, 16)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: rs(context, 120),
                  height: rs(context, 120),
                  child: CustomPaint(
                    size: Size(rs(context, 120), rs(context, 120)),
                    painter: _PieChartPainter(
                      values: categories.map((c) => c.amount).toList(),
                      colors: List.generate(categories.length, (i) => _palette[i % _palette.length]),
                    ),
                  ),
                ),
                SizedBox(width: rs(context, 16)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: categories.take(5).toList().asMap().entries.map((entry) {
                      final i = entry.key;
                      final c = entry.value;
                      final pct = grandAmount > 0 ? (c.amount / grandAmount * 100) : 0;
                      return Padding(
                        padding: EdgeInsets.only(bottom: rs(context, 8)),
                        child: Row(
                          children: [
                            Container(width: rs(context, 9), height: rs(context, 9), decoration: BoxDecoration(color: _palette[i % _palette.length], shape: BoxShape.circle)),
                            SizedBox(width: rs(context, 8)),
                            Expanded(
                              child: Text(c.categoryName, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                            ),
                            Text('${pct.toStringAsFixed(0)}%', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB), fontWeight: FontWeight.w600)),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: const BoxDecoration(color: Color(0xFFFAFAF8), border: Border(top: BorderSide(color: Color(0xFFEEEDE8)))),
            padding: EdgeInsets.symmetric(vertical: rs(context, 10), horizontal: rs(context, 16)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _totalItem(context, 'TOTAL QTY', grandQty.toStringAsFixed(0), AppColors.textPrimary),
                _totalItem(context, 'TOTAL REVENUE', _formatMoney(grandAmount), AppColors.green),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalItem(BuildContext context, String label, String value, Color color) {
    return Row(
      children: [
        Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 0.6)),
        SizedBox(width: rs(context, 6)),
        Text(value, style: headlineFont(fontSize: rs(context, 16), color: color)),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// PIE CHART PAINTER — colorful multi-segment pie
// ─────────────────────────────────────────────────────────────────────────

class _PieChartPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;

  _PieChartPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (s, v) => s + v);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    if (total <= 0) {
      final paint = Paint()..color = const Color(0xFFEEEDE8);
      canvas.drawCircle(center, radius, paint);
      return;
    }

    double startAngle = -math.pi / 2;
    for (int i = 0; i < values.length; i++) {
      final sweep = 2 * math.pi * (values[i] / total);
      final paint = Paint()..color = colors[i % colors.length];
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), startAngle, sweep, true, paint);
      startAngle += sweep;
    }

    // Donut hole for a modern look
    final holePaint = Paint()..color = Colors.white;
    canvas.drawCircle(center, radius * 0.55, holePaint);
  }

  @override
  bool shouldRepaint(covariant _PieChartPainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.colors != colors;
  }
}

// ─────────────────────────────────────────────────────────────────────────
// CATEGORY CARD
// ─────────────────────────────────────────────────────────────────────────

class _CategoryCard extends StatelessWidget {
  final CategoryStat stat;
  final Color color;
  final double share;
  final String Function(double) formatMoney;

  const _CategoryCard({
    required this.stat,
    required this.color,
    required this.share,
    required this.formatMoney,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 16)),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(rs(context, 14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: rs(context, 40),
                  height: rs(context, 40),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(rs(context, 11))),
                  child: Container(width: rs(context, 12), height: rs(context, 12), decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                ),
                SizedBox(width: rs(context, 10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(stat.categoryName, style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                      Text('Code: ${stat.categoryCode}', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                    ],
                  ),
                ),
                Text('${(share * 100).toStringAsFixed(0)}%', style: headlineFont(fontSize: rs(context, 15), color: color)),
              ],
            ),
            SizedBox(height: rs(context, 10)),
            ClipRRect(
              borderRadius: BorderRadius.circular(rs(context, 4)),
              child: LinearProgressIndicator(
                value: share.clamp(0, 1),
                minHeight: rs(context, 6),
                backgroundColor: const Color(0xFFEEEDE8),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
            SizedBox(height: rs(context, 10)),
            Row(
              children: [
                _stat(context, formatMoney(stat.amount), 'REVENUE', color),
                Container(width: 1, height: rs(context, 26), color: AppColors.border),
                _stat(context, stat.qty % 1 == 0 ? stat.qty.toStringAsFixed(0) : stat.qty.toStringAsFixed(1), 'QTY SOLD', color),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(BuildContext context, String value, String label, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: headlineFont(fontSize: rs(context, 16), color: color)),
          SizedBox(height: rs(context, 3)),
          Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 0.6)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// CUSTOM DATE RANGE PICKER — branded bottom sheet, replaces the stock
// Material showDateRangePicker for a look consistent with the rest of the app.
// ─────────────────────────────────────────────────────────────────────────

class _DateRangePickerSheet extends StatefulWidget {
  final DateTimeRange initialRange;
  final DateTime lastDate;

  const _DateRangePickerSheet({required this.initialRange, required this.lastDate});

  @override
  State<_DateRangePickerSheet> createState() => _DateRangePickerSheetState();
}

class _DateRangePickerSheetState extends State<_DateRangePickerSheet> {
  late DateTime _visibleMonth;
  DateTime? _start;
  DateTime? _end;

  static const List<String> _weekdayLabels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
  static const List<String> _monthLabels = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void initState() {
    super.initState();
    _start = _stripTime(widget.initialRange.start);
    _end = _stripTime(widget.initialRange.end);
    _visibleMonth = DateTime(_start!.year, _start!.month, 1);
  }

  DateTime _stripTime(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  bool _isAfterLastDate(DateTime d) => d.isAfter(_stripTime(widget.lastDate));

  void _onDayTap(DateTime day) {
    if (_isAfterLastDate(day)) return;
    setState(() {
      if (_start == null || (_start != null && _end != null)) {
        _start = day;
        _end = null;
      } else if (_start != null && _end == null) {
        if (day.isBefore(_start!)) {
          _end = _start;
          _start = day;
        } else {
          _end = day;
        }
      }
    });
  }

  void _changeMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta, 1);
    });
  }

  List<DateTime?> _buildGridDays() {
    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday % 7; // Sunday-start grid

    final List<DateTime?> cells = List<DateTime?>.filled(leadingBlanks, null, growable: true);
    for (int d = 1; d <= daysInMonth; d++) {
      cells.add(DateTime(_visibleMonth.year, _visibleMonth.month, d));
    }
    return cells;
  }

  String _shortLabel(DateTime? d) {
    if (d == null) return '—';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final cells = _buildGridDays();
    final canGoNext = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 1)
        .isBefore(DateTime(widget.lastDate.year, widget.lastDate.month + 1, 1));

    return SafeArea(
      child: Container(
        margin: EdgeInsets.only(top: rs(context, 60)),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(rs(context, 24))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: rs(context, 10)),
            Container(
              width: rs(context, 36),
              height: rs(context, 4),
              decoration: BoxDecoration(color: const Color(0xFFEEEDE8), borderRadius: BorderRadius.circular(rs(context, 4))),
            ),
            // ── Header ──
            Padding(
              padding: EdgeInsets.fromLTRB(rs(context, 20), rs(context, 16), rs(context, 20), rs(context, 14)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Select date range', style: headlineFont(fontSize: rs(context, 18), color: AppColors.textPrimary)),
                        SizedBox(height: rs(context, 4)),
                        Row(
                          children: [
                            _pill(context, _shortLabel(_start), true),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: rs(context, 6)),
                              child: Icon(Icons.arrow_forward, size: rs(context, 12), color: const Color(0xFFBBBBBB)),
                            ),
                            _pill(context, _shortLabel(_end), _end != null),
                          ],
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: rs(context, 32),
                      height: rs(context, 32),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: const Color(0xFFF4F3EF), borderRadius: BorderRadius.circular(rs(context, 9))),
                      child: Icon(Icons.close, size: rs(context, 16), color: const Color(0xFF999999)),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: const Color(0xFFEEEDE8)),
            // ── Month navigator ──
            Padding(
              padding: EdgeInsets.symmetric(horizontal: rs(context, 12), vertical: rs(context, 10)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _navButton(context, Icons.chevron_left, () => _changeMonth(-1), true),
                  Text(
                    '${_monthLabels[_visibleMonth.month - 1]} ${_visibleMonth.year}',
                    style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                  _navButton(context, Icons.chevron_right, () => _changeMonth(1), canGoNext),
                ],
              ),
            ),
            // ── Weekday labels ──
            Padding(
              padding: EdgeInsets.symmetric(horizontal: rs(context, 16)),
              child: Row(
                children: _weekdayLabels
                    .map((w) => Expanded(
                          child: Center(
                            child: Text(w, style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: const Color(0xFFBBBBBB))),
                          ),
                        ))
                    .toList(),
              ),
            ),
            SizedBox(height: rs(context, 4)),
            // ── Calendar grid ──
            Padding(
              padding: EdgeInsets.symmetric(horizontal: rs(context, 10)),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: cells.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7),
                itemBuilder: (context, i) => _buildDayCell(context, cells[i]),
              ),
            ),
            SizedBox(height: rs(context, 12)),
            Divider(height: 1, color: const Color(0xFFEEEDE8)),
            // ── Actions ──
            Padding(
              padding: EdgeInsets.fromLTRB(rs(context, 16), rs(context, 12), rs(context, 16), rs(context, 16)),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(vertical: rs(context, 13)),
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(rs(context, 12)),
                        ),
                        child: Text('Cancel', style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w600, color: const Color(0xFF999999))),
                      ),
                    ),
                  ),
                  SizedBox(width: rs(context, 12)),
                  Expanded(
                    flex: 2,
                    child: GestureDetector(
                      onTap: (_start != null && _end != null)
                          ? () => Navigator.of(context).pop(DateTimeRange(start: _start!, end: _end!))
                          : null,
                      child: Container(
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(vertical: rs(context, 13)),
                        decoration: BoxDecoration(
                          color: (_start != null && _end != null) ? AppColors.green : const Color(0xFFCFE3C4),
                          borderRadius: BorderRadius.circular(rs(context, 12)),
                        ),
                        child: Text('Apply Range', style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: Colors.white)),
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

  Widget _pill(BuildContext context, String label, bool filled) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: rs(context, 9), vertical: rs(context, 3)),
      decoration: BoxDecoration(
        color: filled ? const Color(0xFFE8F4E0) : const Color(0xFFF4F3EF),
        borderRadius: BorderRadius.circular(rs(context, 7)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w700, color: filled ? AppColors.green : const Color(0xFFBBBBBB)),
      ),
    );
  }

  Widget _navButton(BuildContext context, IconData icon, VoidCallback onTap, bool enabled) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: rs(context, 32),
        height: rs(context, 32),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF4F3EF),
          borderRadius: BorderRadius.circular(rs(context, 9)),
        ),
        child: Icon(icon, size: rs(context, 20), color: enabled ? AppColors.textPrimary : const Color(0xFFDDDDDD)),
      ),
    );
  }

  Widget _buildDayCell(BuildContext context, DateTime? day) {
    if (day == null) return const SizedBox.shrink();

    final disabled = _isAfterLastDate(day);
    final isStart = _start != null && _isSameDay(day, _start!);
    final isEnd = _end != null && _isSameDay(day, _end!);
    final inRange = _start != null && _end != null && day.isAfter(_start!) && day.isBefore(_end!);
    final isEndpoint = isStart || isEnd;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: rs(context, 2)),
      child: GestureDetector(
        onTap: disabled ? null : () => _onDayTap(day),
        child: Container(
          decoration: BoxDecoration(
            color: inRange ? const Color(0xFFE8F4E0) : Colors.transparent,
            borderRadius: isStart
                ? BorderRadius.horizontal(left: Radius.circular(rs(context, 18)))
                : isEnd
                    ? BorderRadius.horizontal(right: Radius.circular(rs(context, 18)))
                    : BorderRadius.zero,
          ),
          child: Center(
            child: Container(
              width: rs(context, 34),
              height: rs(context, 34),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isEndpoint ? AppColors.green : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: rs(context, 13),
                  fontWeight: isEndpoint ? FontWeight.w700 : FontWeight.w500,
                  color: disabled
                      ? const Color(0xFFDDDDDD)
                      : isEndpoint
                          ? Colors.white
                          : AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}