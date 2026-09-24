import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';

enum _ItemViewMode { date, range }

/// The API returns one row per transaction line, NOT pre-aggregated per item —
/// the same item_code repeats across multiple bills/lines. _ItemStat is the
/// aggregated (summed) view for a single item_code, built by _aggregate().
class _ItemStat {
  final String code, name;
  double qty;
  double amount;
  int orderCount; // number of separate line entries this item appeared in

  _ItemStat({required this.code, required this.name, required this.qty, required this.amount, required this.orderCount});

  double get avgRate => qty == 0 ? 0 : amount / qty;

  static double _toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0.0;
  }

  static List<_ItemStat> aggregate(List<Map<String, dynamic>> rows) {
    final map = <String, _ItemStat>{};
    for (final row in rows) {
      final code = row['item_code']?.toString() ?? '';
      final name = row['item_name']?.toString() ?? 'Unknown Item';
      final qty = _toDouble(row['qty']);
      final amount = _toDouble(row['amount']);
      final existing = map[code];
      if (existing == null) {
        map[code] = _ItemStat(code: code, name: name, qty: qty, amount: amount, orderCount: 1);
      } else {
        existing.qty += qty;
        existing.amount += amount;
        existing.orderCount += 1;
      }
    }
    return map.values.toList();
  }
}

class ItemSummaryScreen extends StatefulWidget {
  const ItemSummaryScreen({super.key});

  @override
  State<ItemSummaryScreen> createState() => _ItemSummaryScreenState();
}

class _ItemSummaryScreenState extends State<ItemSummaryScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';
  static const Color _accent = AppColors.green;

  _ItemViewMode _mode = _ItemViewMode.date;
  DateTime _selectedDate = DateTime.now();
  DateTime? _dateFrom;
  DateTime? _dateTo;

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  List<_ItemStat> _entries = [];
  int _totalTransactions = 0; // API "total" — count of raw line entries, not distinct items
  double _grandQty = 0;
  double _grandAmount = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dateTo = DateTime.now();
    _dateFrom = DateTime.now().subtract(const Duration(days: 6));
    _fetchItemSummary();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 450), _fetchItemSummary);
  }

  String _apiDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetchItemSummary() async {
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

      if (_mode == _ItemViewMode.date) {
        params['date'] = _apiDate(_selectedDate);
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

      final query = _searchController.text.trim();
      if (query.isNotEmpty) params['search'] = query;

      final uri = Uri.parse('$_baseUrl/mobile/today-item-summary/').replace(queryParameters: params);
      final response = await http.get(uri);

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode != 200) {
        final message = body['error']?.toString() ?? 'Failed to load item summary. Please try again.';
        setState(() {
          _loading = false;
          _error = message;
        });
        return;
      }

      final rawRows = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final entries = _ItemStat.aggregate(rawRows)..sort((a, b) => b.qty.compareTo(a.qty));

      setState(() {
        _loading = false;
        _entries = entries;
        _totalTransactions = _ItemStat._toDouble(body['total']).round();
        _grandQty = _ItemStat._toDouble(body['grand_qty']);
        _grandAmount = _ItemStat._toDouble(body['grand_amount']);
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
    }
  }

  Future<void> _pickSingleDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(primary: _accent)),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() => _selectedDate = picked);
    _fetchItemSummary();
  }

  Future<void> _pickRangeDate({required bool isFrom}) async {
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

  String _formatDateLabel(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final now = DateTime.now();
    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
    return isToday ? 'Today' : '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final distinctItems = _entries.length;
    final maxQty = _entries.isEmpty ? 1.0 : _entries.map((i) => i.qty).reduce((a, b) => a > b ? a : b);
    final topByFrequency = [..._entries]..sort((a, b) => b.orderCount.compareTo(a.orderCount));
    final maxOrderCount = topByFrequency.isEmpty ? 1 : topByFrequency.first.orderCount;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildHeader(context, distinctItems),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _buildError(context, _error!)
                    : RefreshIndicator(
                        onRefresh: _fetchItemSummary,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(rs(context, 14), rs(context, 14), rs(context, 14), rs(context, 24)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildSearchBar(context),
                              SizedBox(height: rs(context, 10)),
                              _buildModeSwitch(context),
                              SizedBox(height: rs(context, 10)),
                              if (_mode == _ItemViewMode.date) _buildDateSelector(context) else _buildRangeSelector(context),
                              SizedBox(height: rs(context, 18)),
                              if (_entries.isNotEmpty) ...[
                                Text('REVENUE SHARE BY ITEM', style: _sectionLabelStyle(context)),
                                SizedBox(height: rs(context, 10)),
                                _buildRevenueDonutCard(context),
                                SizedBox(height: rs(context, 16)),
                                if (topByFrequency.length >= 2) ...[
                                  Text('MOST FREQUENTLY ORDERED', style: _sectionLabelStyle(context)),
                                  SizedBox(height: rs(context, 10)),
                                  _buildFrequencyCard(context, topByFrequency.take(5).toList(), maxOrderCount),
                                  SizedBox(height: rs(context, 16)),
                                ],
                              ],
                              Text('TOP ITEMS BY ORDERS', style: _sectionLabelStyle(context)),
                              SizedBox(height: rs(context, 10)),
                              if (_entries.isEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: rs(context, 30)),
                                  child: Center(child: Text('No item data available', style: TextStyle(fontSize: rs(context, 13), color: const Color(0xFFBBBBBB)))),
                                )
                              else
                                ...List.generate(
                                  _entries.length,
                                  (i) => _ItemRow(item: _entries[i], rank: i + 1, maxQty: maxQty),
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

  TextStyle _sectionLabelStyle(BuildContext context) =>
      TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: const Color(0xFFBBBBBB), letterSpacing: 1.2);

  Widget _buildHeader(BuildContext context, int distinctItems) {
    return Container(
      width: double.infinity,
      color: AppColors.green,
      padding: EdgeInsets.fromLTRB(rs(context, 18), MediaQuery.of(context).padding.top + rs(context, 14), rs(context, 18), rs(context, 18)),
      child: Column(
        children: [
          Row(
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Item Summary', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
                    Text(
                      _mode == _ItemViewMode.date ? _formatDateLabel(_selectedDate) : 'Custom range',
                      style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: rs(context, 16)),
          Container(
            padding: EdgeInsets.symmetric(vertical: rs(context, 12)),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(rs(context, 14))),
            child: Row(
              children: [
                _headerStat(context, 'TRANSACTIONS', '$_totalTransactions', Colors.white),
                Container(width: 1, height: rs(context, 30), color: Colors.white.withOpacity(0.2)),
                _headerStat(context, 'REVENUE', '₹${(_grandAmount / 1000).toStringAsFixed(1)}K', const Color(0xFFA8D87B)),
                Container(width: 1, height: rs(context, 30), color: Colors.white.withOpacity(0.2)),
                _headerStat(context, 'ITEMS', '$distinctItems', Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerStat(BuildContext context, String label, String value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.55), letterSpacing: 0.6)),
          SizedBox(height: rs(context, 4)),
          Text(value, style: headlineFont(fontSize: rs(context, 18), color: color)),
        ],
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 12)), border: Border.all(color: AppColors.border)),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: 'Search item name…',
          hintStyle: TextStyle(fontSize: rs(context, 13), color: const Color(0xFFBBBBBB)),
          prefixIcon: Icon(Icons.search, size: rs(context, 20), color: const Color(0xFFBBBBBB)),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : GestureDetector(
                  onTap: () {
                    _searchController.clear();
                    _fetchItemSummary();
                  },
                  child: Icon(Icons.close, size: rs(context, 18), color: const Color(0xFFBBBBBB)),
                ),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 12)),
        ),
        style: TextStyle(fontSize: rs(context, 13), color: AppColors.textPrimary),
      ),
    );
  }

  Widget _buildModeSwitch(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(rs(context, 4)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 12)), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          Expanded(child: _modeTab(context, 'Single Date', _ItemViewMode.date)),
          Expanded(child: _modeTab(context, 'Date Range', _ItemViewMode.range)),
        ],
      ),
    );
  }

  Widget _modeTab(BuildContext context, String label, _ItemViewMode mode) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        if (_mode == mode) return;
        setState(() => _mode = mode);
        _fetchItemSummary();
      },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: rs(context, 9)),
        decoration: BoxDecoration(color: active ? _accent : Colors.transparent, borderRadius: BorderRadius.circular(rs(context, 9))),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: active ? Colors.white : const Color(0xFF888888))),
      ),
    );
  }

  Widget _buildDateSelector(BuildContext context) {
    return GestureDetector(
      onTap: _pickSingleDate,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 12)),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 12)), border: Border.all(color: AppColors.border)),
        child: Row(
          children: [
            Icon(Icons.calendar_today_outlined, size: rs(context, 16), color: _accent),
            SizedBox(width: rs(context, 8)),
            Expanded(
              child: Text(_formatDateLabel(_selectedDate), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ),
            Icon(Icons.keyboard_arrow_down, size: rs(context, 18), color: const Color(0xFFBBBBBB)),
          ],
        ),
      ),
    );
  }

  Widget _buildRangeSelector(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(rs(context, 14)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 14)), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _dateField(context, 'FROM', _dateFrom, () => _pickRangeDate(isFrom: true))),
              SizedBox(width: rs(context, 10)),
              Expanded(child: _dateField(context, 'TO', _dateTo, () => _pickRangeDate(isFrom: false))),
            ],
          ),
          SizedBox(height: rs(context, 12)),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _fetchItemSummary,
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
            Text(value == null ? 'Select date' : _formatDateLabel(value), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildRevenueDonutCard(BuildContext context) {
    final byAmount = [..._entries]..sort((a, b) => b.amount.compareTo(a.amount));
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
      for (var i = 0; i < top.length; i++) _DonutSlice(label: top[i].name, value: top[i].amount, color: palette[i % palette.length]),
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
                    Text('₹${(_grandAmount / 1000).toStringAsFixed(1)}K', style: headlineFont(fontSize: rs(context, 13), color: AppColors.textPrimary)),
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
                final pct = _grandAmount == 0 ? 0.0 : (s.value / _grandAmount) * 100;
                return Padding(
                  padding: EdgeInsets.only(bottom: rs(context, 8)),
                  child: Row(
                    children: [
                      Container(width: rs(context, 9), height: rs(context, 9), decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                      SizedBox(width: rs(context, 8)),
                      Expanded(child: Text(s.label, style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis)),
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

  /// How many separate transaction lines each item appeared in — a proxy for
  /// repeat/frequent ordering, independent of bulk quantity in any single order.
  Widget _buildFrequencyCard(BuildContext context, List<_ItemStat> topByFrequency, int maxOrderCount) {
    return Container(
      padding: EdgeInsets.all(rs(context, 16)),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(rs(context, 16)), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: topByFrequency.map((item) {
          final ratio = maxOrderCount == 0 ? 0.0 : item.orderCount / maxOrderCount;
          return Padding(
            padding: EdgeInsets.only(bottom: rs(context, 10)),
            child: Row(
              children: [
                SizedBox(
                  width: rs(context, 90),
                  child: Text(item.name, style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                SizedBox(width: rs(context, 8)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(rs(context, 2)),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: rs(context, 8),
                      backgroundColor: const Color(0xFFF0F0EA),
                      valueColor: const AlwaysStoppedAnimation(AppColors.green),
                    ),
                  ),
                ),
                SizedBox(width: rs(context, 8)),
                Text('${item.orderCount}×', style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w700, color: AppColors.green)),
              ],
            ),
          );
        }).toList(),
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
              onPressed: _fetchItemSummary,
              style: ElevatedButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10)))),
              child: const Text('Retry', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final _ItemStat item;
  final int rank;
  final double maxQty;
  const _ItemRow({required this.item, required this.rank, required this.maxQty});

  @override
  Widget build(BuildContext context) {
    final barWidth = maxQty == 0 ? 0.0 : item.qty / maxQty;
    final isTop = rank <= 3;

    return Container(
      margin: EdgeInsets.only(bottom: rs(context, 8)),
      padding: EdgeInsets.symmetric(vertical: rs(context, 12), horizontal: rs(context, 14)),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(rs(context, 14)),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: rs(context, 26),
            height: rs(context, 26),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: isTop ? AppColors.green : const Color(0xFFE8F5E9), shape: BoxShape.circle),
            child: Text('$rank', style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: isTop ? Colors.white : AppColors.green)),
          ),
          SizedBox(width: rs(context, 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(item.name, style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
                Text('Code: ${item.code} · Avg ₹${item.avgRate.toStringAsFixed(0)}', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                SizedBox(height: rs(context, 6)),
                ClipRRect(
                  borderRadius: BorderRadius.circular(rs(context, 2)),
                  child: LinearProgressIndicator(
                    value: barWidth,
                    minHeight: rs(context, 3),
                    backgroundColor: const Color(0xFFF0F0EA),
                    valueColor: const AlwaysStoppedAnimation(AppColors.green),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: rs(context, 10)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${item.qty} qty', style: headlineFont(fontSize: rs(context, 15), color: AppColors.textPrimary)),
              Text('₹${item.amount.toStringAsFixed(0)}', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
            ],
          ),
        ],
      ),
    );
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
    const gap = 0.035;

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
