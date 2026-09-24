import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';

enum _SalesViewMode { preset, range }

class _DayEntry {
  final DateTime date;
  final double amount;
  const _DayEntry({required this.date, required this.amount});

  factory _DayEntry.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['amount'];
    final parsedAmount = rawAmount is num ? rawAmount.toDouble() : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
    return _DayEntry(
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime(1970),
      amount: parsedAmount,
    );
  }
}

class DaywiseSalesScreen extends StatefulWidget {
  const DaywiseSalesScreen({super.key});

  @override
  State<DaywiseSalesScreen> createState() => _DaywiseSalesScreenState();
}

class _DaywiseSalesScreenState extends State<DaywiseSalesScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';
  static const Color _accent = AppColors.green;
  static const List<int> _limitOptions = [7, 30, 90];

  _SalesViewMode _mode = _SalesViewMode.preset;
  int _limit = 7;
  DateTime? _dateFrom;
  DateTime? _dateTo;

  List<_DayEntry> _entries = []; // most-recent-first, as returned by API
  int _totalDays = 0;
  double _grandTotal = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dateTo = DateTime.now();
    _dateFrom = DateTime.now().subtract(const Duration(days: 6));
    _fetchDaywiseSales();
  }

  String _apiDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetchDaywiseSales() async {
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
      if (_mode == _SalesViewMode.preset) {
        params['limit'] = '$_limit';
      } else {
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
      }

      final uri = Uri.parse('$_baseUrl/mobile/daywise-sales/').replace(queryParameters: params);
      final response = await http.get(uri);

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode != 200) {
        final message = body['error']?.toString() ?? 'Failed to load daywise sales. Please try again.';
        setState(() {
          _loading = false;
          _error = message;
        });
        return;
      }

      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final entries = data.map(_DayEntry.fromJson).toList(); // API returns most-recent first

      final rawGrand = body['grand_total'];
      final grandTotal = rawGrand is num
          ? rawGrand.toDouble()
          : double.tryParse(rawGrand?.toString() ?? '') ?? entries.fold<double>(0, (s, e) => s + e.amount);

      setState(() {
        _loading = false;
        _entries = entries;
        _totalDays = int.tryParse(body['total_days']?.toString() ?? '') ?? entries.length;
        _grandTotal = grandTotal;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
    }
  }

  void _onLimitTap(int limit) {
    if (_mode == _SalesViewMode.preset && limit == _limit) return;
    setState(() {
      _mode = _SalesViewMode.preset;
      _limit = limit;
    });
    _fetchDaywiseSales();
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

  void _applyRange() {
    setState(() => _mode = _SalesViewMode.range);
    _fetchDaywiseSales();
  }

  String _formatRevenue(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  String _formatDate(DateTime d) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final now = DateTime.now();
    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
    final label = '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';
    return isToday ? 'Today' : label;
  }

  String _formatShortDate(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final chronological = _entries.reversed.toList(); // oldest -> newest, for chart & trend maths
    final maxAmount = _entries.isEmpty ? 1.0 : _entries.map((e) => e.amount).reduce((a, b) => a > b ? a : b);
    final avgPerDay = _entries.isEmpty ? 0.0 : _grandTotal / _entries.length;

    _DayEntry? bestDay;
    _DayEntry? worstDay;
    double? trendPct;

    if (_entries.isNotEmpty) {
      bestDay = _entries.reduce((a, b) => a.amount >= b.amount ? a : b);
      worstDay = _entries.reduce((a, b) => a.amount <= b.amount ? a : b);

      if (chronological.length >= 4) {
        final half = chronological.length ~/ 2;
        final firstHalf = chronological.sublist(0, half);
        final secondHalf = chronological.sublist(half);
        final firstAvg = firstHalf.fold<double>(0, (s, e) => s + e.amount) / firstHalf.length;
        final secondAvg = secondHalf.fold<double>(0, (s, e) => s + e.amount) / secondHalf.length;
        if (firstAvg > 0) trendPct = ((secondAvg - firstAvg) / firstAvg) * 100;
      }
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
                        onRefresh: _fetchDaywiseSales,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.all(rs(context, 14)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildModeSwitch(context),
                              SizedBox(height: rs(context, 12)),
                              if (_mode == _SalesViewMode.preset) _buildLimitPills(context) else _buildRangePicker(context),
                              SizedBox(height: rs(context, 16)),
                              _buildSummaryCard(context, avgPerDay),
                              if (trendPct != null) ...[
                                SizedBox(height: rs(context, 10)),
                                _buildTrendBanner(context, trendPct),
                              ],
                              SizedBox(height: rs(context, 16)),
                              if (chronological.isNotEmpty) ...[
                                Text('TREND', style: _sectionLabelStyle(context)),
                                SizedBox(height: rs(context, 10)),
                                _buildChartCard(context, chronological),
                                SizedBox(height: rs(context, 16)),
                              ],
                              if (bestDay != null && worstDay != null) ...[
                                Row(
                                  children: [
                                    Expanded(child: _buildHighlightCard(context, 'BEST DAY', bestDay, Icons.trending_up, AppColors.green)),
                                    SizedBox(width: rs(context, 10)),
                                    Expanded(child: _buildHighlightCard(context, 'LOWEST DAY', worstDay, Icons.trending_down, AppColors.error)),
                                  ],
                                ),
                                SizedBox(height: rs(context, 16)),
                              ],
                              Text('DAILY BREAKDOWN', style: _sectionLabelStyle(context)),
                              SizedBox(height: rs(context, 10)),
                              if (_entries.isEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: rs(context, 30)),
                                  child: Center(child: Text('No sales data available', style: TextStyle(fontSize: rs(context, 13), color: const Color(0xFFBBBBBB)))),
                                )
                              else
                                ..._entries.map((e) => _DayRow(
                                      label: _formatDate(e.date),
                                      amount: e.amount,
                                      maxAmount: maxAmount,
                                      accent: _accent,
                                      formatRevenue: _formatRevenue,
                                    )),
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
              Text('Daywise Sales', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
              Text('Sales grouped by day', style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6))),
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
          Expanded(child: _modeTab(context, 'Quick Range', _SalesViewMode.preset)),
          Expanded(child: _modeTab(context, 'Custom Dates', _SalesViewMode.range)),
        ],
      ),
    );
  }

  Widget _modeTab(BuildContext context, String label, _SalesViewMode mode) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        if (_mode == mode) return;
        setState(() => _mode = mode);
        if (mode == _SalesViewMode.preset) _fetchDaywiseSales();
      },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: rs(context, 9)),
        decoration: BoxDecoration(color: active ? _accent : Colors.transparent, borderRadius: BorderRadius.circular(rs(context, 9))),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: active ? Colors.white : const Color(0xFF888888))),
      ),
    );
  }

  Widget _buildLimitPills(BuildContext context) {
    return Row(
      children: _limitOptions.map((limit) {
        final active = _mode == _SalesViewMode.preset && limit == _limit;
        return Padding(
          padding: EdgeInsets.only(right: rs(context, 8)),
          child: GestureDetector(
            onTap: () => _onLimitTap(limit),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: rs(context, 16), vertical: rs(context, 7)),
              decoration: BoxDecoration(
                color: active ? _accent : Colors.white,
                borderRadius: BorderRadius.circular(rs(context, 20)),
                border: Border.all(color: active ? _accent : AppColors.border),
              ),
              child: Text('$limit Days', style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: active ? Colors.white : const Color(0xFF888888))),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildRangePicker(BuildContext context) {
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
              onPressed: _applyRange,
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
            Text(value == null ? 'Select date' : _formatShortDate(value), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, double avgPerDay) {
    return Container(
      padding: EdgeInsets.all(rs(context, 16)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          _summaryStat(context, 'DAYS', '$_totalDays', AppColors.textPrimary),
          Container(width: 1, height: rs(context, 30), color: AppColors.border),
          _summaryStat(context, 'TOTAL', _formatRevenue(_grandTotal), _accent),
          Container(width: 1, height: rs(context, 30), color: AppColors.border),
          _summaryStat(context, 'AVG / DAY', _formatRevenue(avgPerDay), AppColors.green),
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

  Widget _buildTrendBanner(BuildContext context, double trendPct) {
    final up = trendPct >= 0;
    final color = up ? AppColors.green : AppColors.error;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 10)),
      decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(rs(context, 12))),
      child: Row(
        children: [
          Icon(up ? Icons.arrow_upward : Icons.arrow_downward, color: color, size: 16),
          SizedBox(width: rs(context, 8)),
          Expanded(
            child: Text(
              '${up ? 'Up' : 'Down'} ${trendPct.abs().toStringAsFixed(1)}% vs first half of this period',
              style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHighlightCard(BuildContext context, String label, _DayEntry entry, IconData icon, Color color) {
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
          Text(_formatShortDate(entry.date), style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFF888888))),
        ],
      ),
    );
  }

  Widget _buildChartCard(BuildContext context, List<_DayEntry> chronological) {
    return Container(
      padding: EdgeInsets.fromLTRB(rs(context, 14), rs(context, 16), rs(context, 14), rs(context, 10)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: SizedBox(
        height: rs(context, 160),
        width: double.infinity,
        child: _TrendChart(entries: chronological, accent: _accent, formatRevenue: _formatRevenue, formatDate: _formatShortDate),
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
              onPressed: _fetchDaywiseSales,
              style: ElevatedButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10)))),
              child: const Text('Retry', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final String label;
  final double amount;
  final double maxAmount;
  final Color accent;
  final String Function(double) formatRevenue;

  const _DayRow({
    required this.label,
    required this.amount,
    required this.maxAmount,
    required this.accent,
    required this.formatRevenue,
  });

  @override
  Widget build(BuildContext context) {
    final barWidth = maxAmount == 0 ? 0.0 : amount / maxAmount;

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
            child: Icon(Icons.bar_chart, color: accent, size: rs(context, 19)),
          ),
          SizedBox(width: rs(context, 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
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
  final List<_DayEntry> entries; // chronological order (oldest -> newest)
  final Color accent;
  final String Function(double) formatRevenue;
  final String Function(DateTime) formatDate;

  const _TrendChart({
    required this.entries,
    required this.accent,
    required this.formatRevenue,
    required this.formatDate,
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
                  '${widget.formatDate(selected.date)} · ${widget.formatRevenue(selected.amount)}',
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
            Text(widget.formatDate(entries.first.date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
            if (entries.length > 2)
              Text(widget.formatDate(entries[entries.length ~/ 2].date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
            Text(widget.formatDate(entries.last.date), style: TextStyle(fontSize: rs(context, 9), color: const Color(0xFFBBBBBB))),
          ],
        ),
      ],
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<_DayEntry> entries;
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
    final gap = barCount > 20 ? 1.5 : 4.0;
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