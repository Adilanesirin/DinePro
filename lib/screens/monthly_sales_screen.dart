import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';

enum _MonthlyViewMode { financialYear, calendarYear, range }

class _MonthEntry {
  final DateTime date;
  final double amount;
  final String financialYear;

  const _MonthEntry({required this.date, required this.amount, required this.financialYear});

  factory _MonthEntry.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['amount'];
    final parsedAmount = rawAmount is num ? rawAmount.toDouble() : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
    return _MonthEntry(
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime(1970),
      amount: parsedAmount,
      financialYear: json['financial_year']?.toString() ?? '',
    );
  }
}

class MonthlySalesScreen extends StatefulWidget {
  const MonthlySalesScreen({super.key});

  @override
  State<MonthlySalesScreen> createState() => _MonthlySalesScreenState();
}

class _MonthlySalesScreenState extends State<MonthlySalesScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';
  static const Color _accent = AppColors.green;

  _MonthlyViewMode _mode = _MonthlyViewMode.financialYear;

  late final List<String> _fyOptions = _generateFinancialYears();
  late final List<int> _yearOptions = _generateCalendarYears();

  late String _selectedFY = _fyOptions.first;
  late int _selectedYear = _yearOptions.first;
  DateTime? _dateFrom;
  DateTime? _dateTo;

  List<_MonthEntry> _entries = []; // ascending by date, for the selected period
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dateTo = DateTime.now();
    _dateFrom = DateTime(DateTime.now().year, DateTime.now().month - 5, 1);
    _fetchMonthlySales();
  }

  List<String> _generateFinancialYears({int count = 6}) {
    final now = DateTime.now();
    final currentStart = now.month >= 4 ? now.year : now.year - 1;
    return List.generate(count, (i) {
      final start = currentStart - i;
      return '$start-${(start + 1).toString().substring(2)}';
    });
  }

  List<int> _generateCalendarYears({int count = 6}) {
    final currentYear = DateTime.now().year;
    return List.generate(count, (i) => currentYear - i);
  }

  String _apiDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetchMonthlySales() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'No active license found. Please activate your license again.';
        });
        return;
      }

      final params = <String, String>{'client_id': clientId};
      switch (_mode) {
        case _MonthlyViewMode.financialYear:
          params['financial_year'] = _selectedFY;
          break;
        case _MonthlyViewMode.calendarYear:
          params['year'] = '$_selectedYear';
          break;
        case _MonthlyViewMode.range:
          if (_dateFrom == null || _dateTo == null) {
            setState(() {
              _loading = false;
              _error = 'Please select both a start and end date.';
            });
            return;
          }
          if (_dateFrom!.isAfter(_dateTo!)) {
            setState(() {
              _loading = false;
              _error = 'Start date cannot be after end date.';
            });
            return;
          }
          params['date_from'] = _apiDate(_dateFrom!);
          params['date_to'] = _apiDate(_dateTo!);
          break;
      }

      final uri = Uri.parse('$_baseUrl/mobile/monthly-sales/').replace(queryParameters: params);
      final response = await http.get(uri);

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode != 200) {
        final message = body['error']?.toString() ?? 'Failed to load monthly sales. Please try again.';
        setState(() {
          _loading = false;
          _error = message;
        });
        return;
      }

      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final entries = data.map(_MonthEntry.fromJson).toList()..sort((a, b) => a.date.compareTo(b.date));

      setState(() {
        _loading = false;
        _entries = entries;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? (_dateFrom ?? DateTime.now()) : (_dateTo ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(primary: _accent)),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _dateFrom = picked;
      } else {
        _dateTo = picked;
      }
    });
  }

  String _formatRevenue(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  String _formatMonth(DateTime d) {
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return '${months[d.month - 1]} ${d.year}';
  }

  String _formatMonthShort(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.year.toString().substring(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final ascending = _entries; // oldest -> newest
    final descending = _entries.reversed.toList();
    final grandTotal = _entries.fold<double>(0, (s, e) => s + e.amount);
    final maxAmount = _entries.isEmpty ? 1.0 : _entries.map((e) => e.amount).reduce((a, b) => a > b ? a : b);
    final avgPerMonth = _entries.isEmpty ? 0.0 : grandTotal / _entries.length;

    _MonthEntry? bestMonth;
    _MonthEntry? worstMonth;
    if (_entries.isNotEmpty) {
      bestMonth = _entries.reduce((a, b) => a.amount >= b.amount ? a : b);
      worstMonth = _entries.reduce((a, b) => a.amount <= b.amount ? a : b);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _buildError(context, _error!)
                    : RefreshIndicator(
                        onRefresh: _fetchMonthlySales,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.all(rs(context, 14)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildModeSwitch(context),
                              SizedBox(height: rs(context, 12)),
                              _buildModeSelector(context),
                              SizedBox(height: rs(context, 16)),
                              _buildSummaryCard(context, grandTotal, avgPerMonth),
                              SizedBox(height: rs(context, 16)),
                              if (ascending.length >= 2) ...[
                                Text('TREND', style: _sectionLabelStyle(context)),
                                SizedBox(height: rs(context, 10)),
                                _buildChartCard(context, ascending),
                                SizedBox(height: rs(context, 16)),
                              ],
                              if (bestMonth != null && worstMonth != null) ...[
                                Row(
                                  children: [
                                    Expanded(child: _buildHighlightCard(context, 'BEST MONTH', bestMonth, Icons.trending_up, AppColors.green)),
                                    SizedBox(width: rs(context, 10)),
                                    Expanded(child: _buildHighlightCard(context, 'LOWEST MONTH', worstMonth, Icons.trending_down, AppColors.error)),
                                  ],
                                ),
                                SizedBox(height: rs(context, 16)),
                              ],
                              if (_entries.length >= 2) ...[
                                Text('REVENUE SHARE', style: _sectionLabelStyle(context)),
                                SizedBox(height: rs(context, 10)),
                                _buildDonutCard(context, descending, grandTotal),
                                SizedBox(height: rs(context, 16)),
                              ],
                              Text('MONTHLY BREAKDOWN', style: _sectionLabelStyle(context)),
                              SizedBox(height: rs(context, 10)),
                              if (_entries.isEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: rs(context, 30)),
                                  child: Center(child: Text('No monthly data available', style: TextStyle(fontSize: rs(context, 13), color: const Color(0xFFBBBBBB)))),
                                )
                              else
                                ...List.generate(descending.length, (i) {
                                  final e = descending[i];
                                  // Previous chronological month is the *next* item in the descending list.
                                  final prev = i + 1 < descending.length ? descending[i + 1] : null;
                                  final momPct = (prev != null && prev.amount > 0) ? ((e.amount - prev.amount) / prev.amount) * 100 : null;
                                  return _MonthRow(
                                    label: _formatMonth(e.date),
                                    amount: e.amount,
                                    maxAmount: maxAmount,
                                    accent: _accent,
                                    momPct: momPct,
                                    formatRevenue: _formatRevenue,
                                  );
                                }),
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  TextStyle _sectionLabelStyle(BuildContext context) =>
      TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 1.2);

  Widget _buildHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      color: _accent,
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
              Text('Monthly Sales', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
              Text('Financial year overview', style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitch(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(rs(context, 4)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 12)), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          Expanded(child: _modeTab(context, 'Financial Yr', _MonthlyViewMode.financialYear)),
          Expanded(child: _modeTab(context, 'Calendar Yr', _MonthlyViewMode.calendarYear)),
          Expanded(child: _modeTab(context, 'Custom', _MonthlyViewMode.range)),
        ],
      ),
    );
  }

  Widget _modeTab(BuildContext context, String label, _MonthlyViewMode mode) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        if (_mode == mode) return;
        setState(() => _mode = mode);
        if (mode != _MonthlyViewMode.range) _fetchMonthlySales();
      },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: rs(context, 9)),
        decoration: BoxDecoration(color: active ? _accent : Colors.transparent, borderRadius: BorderRadius.circular(rs(context, 9))),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w700, color: active ? Colors.white : const Color(0xFF888888))),
      ),
    );
  }

  Widget _buildModeSelector(BuildContext context) {
    switch (_mode) {
      case _MonthlyViewMode.financialYear:
        return SizedBox(
          height: rs(context, 36),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _fyOptions.length,
            separatorBuilder: (_, __) => SizedBox(width: rs(context, 8)),
            itemBuilder: (context, i) {
              final fy = _fyOptions[i];
              final active = fy == _selectedFY;
              return GestureDetector(
                onTap: () {
                  if (fy == _selectedFY) return;
                  setState(() => _selectedFY = fy);
                  _fetchMonthlySales();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 7)),
                  decoration: BoxDecoration(
                    color: active ? _accent : Colors.white,
                    borderRadius: BorderRadius.circular(rs(context, 20)),
                    border: Border.all(color: active ? _accent : AppColors.border),
                  ),
                  alignment: Alignment.center,
                  child: Text('FY $fy', style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: active ? Colors.white : const Color(0xFF888888))),
                ),
              );
            },
          ),
        );
      case _MonthlyViewMode.calendarYear:
        return SizedBox(
          height: rs(context, 36),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _yearOptions.length,
            separatorBuilder: (_, __) => SizedBox(width: rs(context, 8)),
            itemBuilder: (context, i) {
              final year = _yearOptions[i];
              final active = year == _selectedYear;
              return GestureDetector(
                onTap: () {
                  if (year == _selectedYear) return;
                  setState(() => _selectedYear = year);
                  _fetchMonthlySales();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 7)),
                  decoration: BoxDecoration(
                    color: active ? _accent : Colors.white,
                    borderRadius: BorderRadius.circular(rs(context, 20)),
                    border: Border.all(color: active ? _accent : AppColors.border),
                  ),
                  alignment: Alignment.center,
                  child: Text('$year', style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: active ? Colors.white : const Color(0xFF888888))),
                ),
              );
            },
          ),
        );
      case _MonthlyViewMode.range:
        return Container(
          padding: EdgeInsets.all(rs(context, 14)),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 14)), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _dateField(context, 'FROM', _dateFrom, () => _pickDate(isFrom: true))),
                  SizedBox(width: rs(context, 10)),
                  Expanded(child: _dateField(context, 'TO', _dateTo, () => _pickDate(isFrom: false))),
                ],
              ),
              SizedBox(height: rs(context, 12)),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _fetchMonthlySales,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    padding: EdgeInsets.symmetric(vertical: rs(context, 12)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10))),
                  ),
                  child: Text('Apply Range', style: TextStyle(color: Colors.white, fontSize: rs(context, 13), fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _dateField(BuildContext context, String label, DateTime? value, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: rs(context, 12), vertical: rs(context, 10)),
        decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(rs(context, 10)), border: Border.all(color: AppColors.border)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 0.6)),
            SizedBox(height: rs(context, 3)),
            Text(value == null ? 'Select date' : _formatMonthShort(value), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, double grandTotal, double avgPerMonth) {
    return Container(
      padding: EdgeInsets.all(rs(context, 16)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          _summaryStat(context, 'MONTHS', '${_entries.length}', AppColors.textPrimary),
          Container(width: 1, height: rs(context, 30), color: AppColors.border),
          _summaryStat(context, 'GRAND TOTAL', _formatRevenue(grandTotal), _accent),
          Container(width: 1, height: rs(context, 30), color: AppColors.border),
          _summaryStat(context, 'AVG / MONTH', _entries.isEmpty ? '₹0' : _formatRevenue(avgPerMonth), AppColors.green),
        ],
      ),
    );
  }

  Widget _summaryStat(BuildContext context, String label, String value, Color color) {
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

  Widget _buildHighlightCard(BuildContext context, String label, _MonthEntry entry, IconData icon, Color color) {
    return Container(
      padding: EdgeInsets.all(rs(context, 12)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 14)), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              SizedBox(width: rs(context, 4)),
              Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 0.6)),
            ],
          ),
          SizedBox(height: rs(context, 6)),
          Text(_formatRevenue(entry.amount), style: headlineFont(fontSize: rs(context, 16), color: color)),
          SizedBox(height: rs(context, 2)),
          Text(_formatMonthShort(entry.date), style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFF888888))),
        ],
      ),
    );
  }

  Widget _buildChartCard(BuildContext context, List<_MonthEntry> ascending) {
    return Container(
      padding: EdgeInsets.fromLTRB(rs(context, 14), rs(context, 16), rs(context, 14), rs(context, 10)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: SizedBox(
        height: rs(context, 160),
        width: double.infinity,
        child: _TrendChart(entries: ascending, accent: _accent, formatRevenue: _formatRevenue, formatLabel: _formatMonthShort),
      ),
    );
  }

  Widget _buildDonutCard(BuildContext context, List<_MonthEntry> descendingByDate, double grandTotal) {
    // Top 5 months by revenue, rest grouped into "Others".
    final byAmount = [...descendingByDate]..sort((a, b) => b.amount.compareTo(a.amount));
    final top = byAmount.take(5).toList();
    final othersTotal = byAmount.skip(5).fold<double>(0, (s, e) => s + e.amount);

    final palette = <Color>[
      _accent,
      Color.lerp(_accent, Colors.black, 0.15)!,
      Color.lerp(_accent, Colors.white, 0.35)!,
      Color.lerp(_accent, Colors.black, 0.35)!,
      Color.lerp(_accent, Colors.white, 0.55)!,
    ];

    final slices = <_DonutSlice>[
      for (var i = 0; i < top.length; i++) _DonutSlice(label: _formatMonthShort(top[i].date), value: top[i].amount, color: palette[i % palette.length]),
      if (othersTotal > 0) _DonutSlice(label: 'Others', value: othersTotal, color: const Color(0xFFE0E0DA)),
    ];

    return Container(
      padding: EdgeInsets.all(rs(context, 16)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: rs(context, 110),
            height: rs(context, 110),
            child: CustomPaint(
              painter: _DonutPainter(slices: slices),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('TOTAL', style: TextStyle(fontSize: rs(context, 8), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 0.6)),
                    SizedBox(height: rs(context, 2)),
                    Text(_formatRevenue(grandTotal), style: headlineFont(fontSize: rs(context, 13), color: AppColors.textPrimary)),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: rs(context, 16)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: slices.map((s) {
                final pct = grandTotal == 0 ? 0.0 : (s.value / grandTotal) * 100;
                return Padding(
                  padding: EdgeInsets.only(bottom: rs(context, 8)),
                  child: Row(
                    children: [
                      Container(width: rs(context, 9), height: rs(context, 9), decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                      SizedBox(width: rs(context, 8)),
                      Expanded(child: Text(s.label, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
                      Text('${pct.toStringAsFixed(0)}%', style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: const Color(0xFF888888))),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, String message) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: rs(context, 30)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: rs(context, 32), color: AppColors.error),
            SizedBox(height: rs(context, 10)),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: rs(context, 13), color: AppColors.error, fontWeight: FontWeight.w500)),
            SizedBox(height: rs(context, 14)),
            ElevatedButton(
              onPressed: _fetchMonthlySales,
              style: ElevatedButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10)))),
              child: const Text('Retry', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthRow extends StatelessWidget {
  final String label;
  final double amount;
  final double maxAmount;
  final Color accent;
  final double? momPct;
  final String Function(double) formatRevenue;

  const _MonthRow({
    required this.label,
    required this.amount,
    required this.maxAmount,
    required this.accent,
    required this.momPct,
    required this.formatRevenue,
  });

  @override
  Widget build(BuildContext context) {
    final barWidth = maxAmount == 0 ? 0.0 : amount / maxAmount;
    final hasMom = momPct != null;
    final momUp = hasMom && momPct! >= 0;
    final momColor = momUp ? AppColors.green : AppColors.error;

    return Container(
      margin: EdgeInsets.only(bottom: rs(context, 8)),
      padding: EdgeInsets.symmetric(vertical: rs(context, 12), horizontal: rs(context, 14)),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 14)),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: rs(context, 40),
            height: rs(context, 40),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(rs(context, 11))),
            child: Icon(Icons.calendar_month_outlined, color: accent, size: rs(context, 19)),
          ),
          SizedBox(width: rs(context, 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label, style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary))),
                    if (hasMom)
                      Container(
                        margin: EdgeInsets.only(left: rs(context, 6)),
                        padding: EdgeInsets.symmetric(horizontal: rs(context, 6), vertical: rs(context, 2)),
                        decoration: BoxDecoration(color: momColor.withOpacity(0.1), borderRadius: BorderRadius.circular(rs(context, 6))),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(momUp ? Icons.arrow_upward : Icons.arrow_downward, size: 9, color: momColor),
                            SizedBox(width: rs(context, 2)),
                            Text('${momPct!.abs().toStringAsFixed(0)}%', style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: momColor)),
                          ],
                        ),
                      ),
                  ],
                ),
                SizedBox(height: rs(context, 6)),
                ClipRRect(
                  borderRadius: BorderRadius.circular(rs(context, 2)),
                  child: LinearProgressIndicator(
                    value: barWidth,
                    minHeight: rs(context, 3),
                    backgroundColor: const Color(0xFFF0F0EA),
                    valueColor: AlwaysStoppedAnimation(accent),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: rs(context, 10)),
          Text(formatRevenue(amount), style: headlineFont(fontSize: rs(context, 15), color: accent)),
        ],
      ),
    );
  }
}

/// Tappable trend chart. No external chart package required — pure CustomPainter.
class _TrendChart extends StatefulWidget {
  final List<_MonthEntry> entries; // chronological order (oldest -> newest)
  final Color accent;
  final String Function(double) formatRevenue;
  final String Function(DateTime) formatLabel;

  const _TrendChart({
    required this.entries,
    required this.accent,
    required this.formatRevenue,
    required this.formatLabel,
  });

  @override
  State<_TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<_TrendChart> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) return const SizedBox.shrink();
    final maxAmount = entries.map((e) => e.amount).reduce((a, b) => a > b ? a : b);
    final selected = _selectedIndex != null && _selectedIndex! < entries.length ? entries[_selectedIndex!] : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: rs(context, 18),
          child: selected == null
              ? null
              : Text(
                  '${widget.formatLabel(selected.date)} · ${widget.formatRevenue(selected.amount)}',
                  style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: widget.accent),
                ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                onTapDown: (details) {
                  final barSlot = constraints.maxWidth / entries.length;
                  final idx = (details.localPosition.dx / barSlot).floor().clamp(0, entries.length - 1);
                  setState(() => _selectedIndex = idx);
                },
                child: CustomPaint(
                  size: Size(constraints.maxWidth, constraints.maxHeight),
                  painter: _BarChartPainter(
                    entries: entries,
                    maxAmount: maxAmount == 0 ? 1 : maxAmount,
                    accent: widget.accent,
                    selectedIndex: _selectedIndex,
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: rs(context, 6)),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(widget.formatLabel(entries.first.date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
            if (entries.length > 2)
              Text(widget.formatLabel(entries[entries.length ~/ 2].date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
            Text(widget.formatLabel(entries.last.date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
          ],
        ),
      ],
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<_MonthEntry> entries;
  final double maxAmount;
  final Color accent;
  final int? selectedIndex;

  _BarChartPainter({
    required this.entries,
    required this.maxAmount,
    required this.accent,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final barCount = entries.length;
    if (barCount == 0) return;
    final gap = barCount > 20 ? 1.5 : 6.0;
    final slot = size.width / barCount;
    final barWidth = (slot - gap).clamp(2.0, slot);

    for (var i = 0; i < barCount; i++) {
      final amount = entries[i].amount;
      final ratio = maxAmount == 0 ? 0.0 : amount / maxAmount;
      final barHeight = math.max(2.0, ratio * (size.height - 4));
      final left = i * slot + (slot - barWidth) / 2;
      final top = size.height - barHeight;
      final isSelected = selectedIndex == i;

      final paint = Paint()
        ..color = isSelected ? accent : accent.withOpacity(0.28)
        ..style = PaintingStyle.fill;

      final radius = barWidth / 2 > 4 ? 4.0 : barWidth / 2;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, barWidth, barHeight), Radius.circular(radius));
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) {
    return oldDelegate.entries != entries || oldDelegate.selectedIndex != selectedIndex || oldDelegate.maxAmount != maxAmount;
  }
}

class _DonutSlice {
  final String label;
  final double value;
  final Color color;
  const _DonutSlice({required this.label, required this.value, required this.color});
}

class _DonutPainter extends CustomPainter {
  final List<_DonutSlice> slices;
  _DonutPainter({required this.slices});

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    const strokeWidth = 16.0;
    final rect = Rect.fromCircle(center: center, radius: radius - strokeWidth / 2);

    var startAngle = -math.pi / 2;
    const gap = 0.035; // radians of separation between slices

    for (final slice in slices) {
      final sweep = (slice.value / total) * (2 * math.pi) - gap;
      final paint = Paint()
        ..color = slice.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, math.max(sweep, 0.001), false, paint);
      startAngle += (slice.value / total) * (2 * math.pi);
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => oldDelegate.slices != slices;
}