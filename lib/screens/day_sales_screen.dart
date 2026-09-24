import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';

class _Bill {
  final int billno;
  final double amount;
  final String date;
  final String time;
  final String user;

  const _Bill({
    required this.billno,
    required this.amount,
    required this.date,
    required this.time,
    required this.user,
  });

  factory _Bill.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['amount'];
    final parsedAmount = rawAmount is num ? rawAmount.toDouble() : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
    return _Bill(
      billno: int.tryParse(json['billno']?.toString() ?? '') ?? 0,
      amount: parsedAmount,
      date: json['date']?.toString() ?? '',
      time: json['time']?.toString() ?? '',
      user: json['user']?.toString() ?? '',
    );
  }
}

/// Three filter modes matching what the API supports:
/// - single : ?date=YYYY-MM-DD
/// - range  : ?date_from=..&date_to=..
/// - all    : no date params at all (used with or without `user`)
enum _DateMode { single, range, all }

class DaySalesScreen extends StatefulWidget {
  const DaySalesScreen({super.key});

  @override
  State<DaySalesScreen> createState() => _DaySalesScreenState();
}

class _DaySalesScreenState extends State<DaySalesScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

  // ── All colors sourced from theme.dart — no custom hex greens anywhere ──
  static const Color _accent = AppColors.green; // brand green
  static const Color _accentDark = AppColors.primaryDark; // darker variant for group headers/text
  static final Color _chipBg = AppColors.green.withOpacity(0.08);
  static final Color _chipBorder = AppColors.green.withOpacity(0.25);
  static final Color _dateBannerBg = AppColors.green.withOpacity(0.10);

  _DateMode _mode = _DateMode.single;
  DateTime _selectedDate = DateTime.now();
  DateTime? _rangeFrom;
  DateTime? _rangeTo;

  // ── User filter is now a dropdown backed by real API values, not free text ──
  String? _selectedUser; // null = All Users
  List<String> _availableUsers = [];
  bool _usersLoading = true;

  List<_Bill> _bills = [];
  int _totalBills = 0;
  double _totalAmount = 0;
  bool _loading = true;
  String? _error;
  bool _filterPanelOpen = false;

  @override
  void initState() {
    super.initState();
    _fetchDailySales();
    _fetchAvailableUsers();
  }

  String _fmtQueryDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetchDailySales() async {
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

      final queryParams = <String, String>{'client_id': clientId};

      switch (_mode) {
        case _DateMode.single:
          queryParams['date'] = _fmtQueryDate(_selectedDate);
          break;
        case _DateMode.range:
          if (_rangeFrom != null) queryParams['date_from'] = _fmtQueryDate(_rangeFrom!);
          if (_rangeTo != null) queryParams['date_to'] = _fmtQueryDate(_rangeTo!);
          break;
        case _DateMode.all:
          break; // no date params — matches "Get Sales By User" example
      }

      if (_selectedUser != null && _selectedUser!.trim().isNotEmpty) {
        queryParams['user'] = _selectedUser!.trim();
      }

      final uri = Uri.parse('$_baseUrl/mobile/daily-sales/').replace(queryParameters: queryParams);
      final response = await http.get(uri);

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode != 200) {
        final message = body['error']?.toString() ?? 'Failed to load sales. Please try again.';
        setState(() {
          _loading = false;
          _error = message;
        });
        return;
      }

      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final bills = data.map(_Bill.fromJson).toList()
        ..sort((a, b) {
          final dateCompare = b.date.compareTo(a.date);
          if (dateCompare != 0) return dateCompare;
          return b.time.compareTo(a.time);
        });

      setState(() {
        _loading = false;
        _bills = bills;
        _totalBills = int.tryParse(body['total_bills']?.toString() ?? '') ?? bills.length;
        final rawTotal = body['total_amount'];
        _totalAmount = rawTotal is num
            ? rawTotal.toDouble()
            : double.tryParse(rawTotal?.toString() ?? '') ?? bills.fold<double>(0, (s, b) => s + b.amount);
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
    }
  }

  /// Pulls one unfiltered snapshot from the API (client_id only, no date/user)
  /// purely to build the list of real, exact usernames for the dropdown —
  /// this is what makes the user filter always match, since we only ever
  /// offer values that genuinely exist in `user` from the API's own data.
  Future<void> _fetchAvailableUsers() async {
    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() => _usersLoading = false);
        return;
      }

      final uri = Uri.parse('$_baseUrl/mobile/daily-sales/').replace(queryParameters: {'client_id': clientId});
      final response = await http.get(uri);
      if (response.statusCode != 200) {
        setState(() => _usersLoading = false);
        return;
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final users = data
          .map((j) => j['user']?.toString().trim() ?? '')
          .where((u) => u.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

      setState(() {
        _availableUsers = users;
        _usersLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _usersLoading = false);
    }
  }

  // ── Grouping (used for Range & All modes, which can span multiple dates) ──
  List<MapEntry<String, List<_Bill>>> get _groupedByDate {
    final Map<String, List<_Bill>> groups = {};
    for (final b in _bills) {
      groups.putIfAbsent(b.date, () => []).add(b);
    }
    final entries = groups.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
    return entries;
  }

  bool get _isMultiDateView => _mode != _DateMode.single;

  Future<void> _pickSingleDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(primary: _accent)),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
      _fetchDailySales();
    }
  }

  Future<void> _pickRangeDate({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? _rangeFrom : _rangeTo) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(primary: _accent)),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _rangeFrom = picked;
        if (_rangeTo != null && _rangeTo!.isBefore(picked)) _rangeTo = picked;
      } else {
        _rangeTo = picked;
        if (_rangeFrom != null && _rangeFrom!.isAfter(picked)) _rangeFrom = picked;
      }
    });
    if (_rangeFrom != null && _rangeTo != null) _fetchDailySales();
  }

  void _switchMode(_DateMode mode) {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      if (mode == _DateMode.range) {
        _rangeFrom ??= DateTime.now().subtract(const Duration(days: 6));
        _rangeTo ??= DateTime.now();
      }
    });
    _fetchDailySales();
  }

  void _shiftDate(int days) {
    final next = _selectedDate.add(Duration(days: days));
    if (next.isAfter(DateTime.now())) return;
    setState(() => _selectedDate = next);
    _fetchDailySales();
  }

  /// Opens a bottom sheet listing every real username the API returned,
  /// plus "All Users". Tapping one applies an exact-match filter, so it
  /// always returns bills (no more typed text that silently matches nothing).
  Future<void> _pickUser() async {
    if (_usersLoading) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(rs(context, 20)))),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: rs(context, 10)),
              Container(width: rs(context, 36), height: rs(context, 4), decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: EdgeInsets.fromLTRB(rs(context, 18), rs(context, 14), rs(context, 18), rs(context, 6)),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Cashier / User', style: headlineFont(fontSize: rs(context, 16))),
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.symmetric(vertical: rs(context, 6)),
                  children: [
                    ListTile(
                      title: Text('All Users', style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      trailing: _selectedUser == null ? const Icon(Icons.check, color: _accent) : null,
                      onTap: () => Navigator.pop(ctx, ''),
                    ),
                    if (_availableUsers.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: rs(context, 20)),
                        child: Center(child: Text('No users found in synced data', style: TextStyle(fontSize: rs(context, 12), color: AppColors.textMuted))),
                      )
                    else
                      ..._availableUsers.map((u) => ListTile(
                            title: Text(u, style: TextStyle(fontSize: rs(context, 14), color: AppColors.textPrimary)),
                            trailing: _selectedUser == u ? const Icon(Icons.check, color: _accent) : null,
                            onTap: () => Navigator.pop(ctx, u),
                          )),
                  ],
                ),
              ),
              SizedBox(height: rs(context, 8)),
            ],
          ),
        );
      },
    );

    if (selected == null) return; // dismissed without a choice
    setState(() => _selectedUser = selected.isEmpty ? null : selected);
    _fetchDailySales();
  }

  void _clearUserFilter() {
    setState(() => _selectedUser = null);
    _fetchDailySales();
  }

  String _formatHeaderDate(DateTime d) {
    const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final now = DateTime.now();
    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
    final label = '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';
    return isToday ? 'Today · $label' : label;
  }

  String _formatShortDate(String isoDate) {
    final d = DateTime.tryParse(isoDate);
    if (d == null) return isoDate;
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final now = DateTime.now();
    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
    final label = '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';
    return isToday ? 'Today' : label;
  }

  String _formatTime(String isoTime) {
    final t = DateTime.tryParse(isoTime);
    if (t == null) return isoTime;
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final minute = t.minute.toString().padLeft(2, '0');
    final ampm = t.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $ampm';
  }

  String _fmtShort(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]}';
  }

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year && _selectedDate.month == now.month && _selectedDate.day == now.day;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // ── Header ──
          Container(
            width: double.infinity,
            color: _accent,
            padding: EdgeInsets.fromLTRB(rs(context, 18), MediaQuery.of(context).padding.top + rs(context, 14), rs(context, 18), rs(context, 16)),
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
                          Text('Daily Sales', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
                          Text(
                            _mode == _DateMode.single
                                ? _formatHeaderDate(_selectedDate)
                                : _mode == _DateMode.range
                                    ? (_rangeFrom != null && _rangeTo != null
                                        ? '${_fmtShort(_rangeFrom!)} – ${_fmtShort(_rangeTo!)} ${_rangeTo!.year}'
                                        : 'Select a range')
                                    : 'All dates',
                            style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.65)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _filterPanelOpen = !_filterPanelOpen),
                      child: Container(
                        width: rs(context, 36),
                        height: rs(context, 36),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _filterPanelOpen ? Colors.white : Colors.white.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(rs(context, 10)),
                        ),
                        child: Icon(Icons.tune, color: _filterPanelOpen ? _accent : Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),

                // ── Summary ──
                SizedBox(height: rs(context, 14)),
                Container(
                  padding: EdgeInsets.symmetric(vertical: rs(context, 12)),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(rs(context, 14))),
                  child: Row(
                    children: [
                      _headerStat(context, 'TOTAL BILLS', '$_totalBills', Colors.white),
                      Container(width: 1, height: rs(context, 30), color: Colors.white.withOpacity(0.2)),
                      _headerStat(context, 'TOTAL AMOUNT', '₹${_totalAmount.toStringAsFixed(0)}', const Color.fromARGB(255, 252, 252, 252)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Filter panel (collapsible, advanced) ──
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            child: _filterPanelOpen ? _buildFilterPanel(context) : const SizedBox(width: double.infinity),
          ),

          if (!_filterPanelOpen) _buildActiveFilterChips(context),

          Padding(
            padding: EdgeInsets.fromLTRB(rs(context, 18), rs(context, 8), rs(context, 18), rs(context, 8)),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_loading ? 'Loading...' : '$_totalBills bills', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.2)),
            ),
          ),

          // ── List ──
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _buildError(context, _error!)
                    : _bills.isEmpty
                        ? Center(child: Text('No bills found', style: TextStyle(fontSize: rs(context, 14), color: AppColors.textMuted)))
                        : RefreshIndicator(
                            onRefresh: _fetchDailySales,
                            child: _isMultiDateView ? _buildGroupedList(context) : _buildFlatList(context),
                          ),
          ),
        ],
      ),
    );
  }

  // ── Flat list (Single Date mode) ──
  Widget _buildFlatList(BuildContext context) {
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(rs(context, 14), 0, rs(context, 14), rs(context, 24)),
      itemCount: _bills.length,
      itemBuilder: (context, i) => _BillRow(bill: _bills[i], accent: _accent, chipBg: _chipBg, formatTime: _formatTime),
    );
  }

  // ── Grouped-by-date list (Range & All modes) ──
  Widget _buildGroupedList(BuildContext context) {
    final groups = _groupedByDate;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(rs(context, 14), 0, rs(context, 14), rs(context, 24)),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final entry = groups[i];
        final dayTotal = entry.value.fold<double>(0, (s, b) => s + b.amount);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Date separator banner — light green background so a new day is obvious ──
            Container(
              width: double.infinity,
              margin: EdgeInsets.fromLTRB(0, rs(context, i == 0 ? 0 : 14), 0, rs(context, 8)),
              padding: EdgeInsets.symmetric(horizontal: rs(context, 12), vertical: rs(context, 9)),
              decoration: BoxDecoration(color: _dateBannerBg, borderRadius: BorderRadius.circular(rs(context, 10))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(width: rs(context, 4), height: rs(context, 14), decoration: BoxDecoration(color: _accentDark, borderRadius: BorderRadius.circular(2))),
                      SizedBox(width: rs(context, 8)),
                      Text(_formatShortDate(entry.key), style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w700, color: _accentDark)),
                      SizedBox(width: rs(context, 6)),
                      Text('· ${entry.value.length} bills', style: TextStyle(fontSize: rs(context, 11), color: _accentDark.withOpacity(0.65))),
                    ],
                  ),
                  Text('₹${dayTotal.toStringAsFixed(0)}', style: headlineFont(fontSize: rs(context, 13), color: _accentDark)),
                ],
              ),
            ),
            ...entry.value.map((b) => _BillRow(bill: b, accent: _accent, chipBg: _chipBg, formatTime: _formatTime)),
          ],
        );
      },
    );
  }

  // ── Advanced filter panel ──
  Widget _buildFilterPanel(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.white,
      padding: EdgeInsets.fromLTRB(rs(context, 16), rs(context, 16), rs(context, 16), rs(context, 18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('FILTER BY', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.0)),
          SizedBox(height: rs(context, 10)),

          // Mode segmented control
          Row(
            children: [
              _modeSegment(context, 'Single Date', _DateMode.single),
              SizedBox(width: rs(context, 8)),
              _modeSegment(context, 'Date Range', _DateMode.range),
              SizedBox(width: rs(context, 8)),
              _modeSegment(context, 'All Dates', _DateMode.all),
            ],
          ),
          SizedBox(height: rs(context, 14)),

          // Date controls per mode
          if (_mode == _DateMode.single) ...[
            Row(
              children: [
                _iconGhostButton(context, Icons.chevron_left, () => _shiftDate(-1)),
                SizedBox(width: rs(context, 10)),
                Expanded(
                  child: GestureDetector(
                    onTap: _pickSingleDate,
                    child: Container(
                      padding: EdgeInsets.symmetric(vertical: rs(context, 10), horizontal: rs(context, 12)),
                      decoration: BoxDecoration(color: _chipBg, borderRadius: BorderRadius.circular(rs(context, 10))),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.calendar_today, size: 14, color: _accent),
                          SizedBox(width: rs(context, 8)),
                          Text(_isToday ? 'Today' : _fmtQueryDate(_selectedDate), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w600, color: _accentDark)),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: rs(context, 10)),
                _iconGhostButton(context, Icons.chevron_right, _isToday ? null : () => _shiftDate(1)),
              ],
            ),
          ] else if (_mode == _DateMode.range) ...[
            Row(
              children: [
                Expanded(child: _dateField(context, 'FROM', _rangeFrom, () => _pickRangeDate(isFrom: true))),
                SizedBox(width: rs(context, 10)),
                Expanded(child: _dateField(context, 'TO', _rangeTo, () => _pickRangeDate(isFrom: false))),
              ],
            ),
          ] else ...[
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: rs(context, 12)),
              decoration: BoxDecoration(color: _chipBg, borderRadius: BorderRadius.circular(rs(context, 10))),
              alignment: Alignment.center,
              child: Text('Showing every synced date', style: TextStyle(fontSize: rs(context, 12), color: _accentDark, fontWeight: FontWeight.w600)),
            ),
          ],

          SizedBox(height: rs(context, 16)),
          Text('CASHIER / USER', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.0)),
          SizedBox(height: rs(context, 8)),

          // ── Dropdown sourced from real API usernames — no more free text ──
          GestureDetector(
            onTap: _pickUser,
            child: Container(
              decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(rs(context, 10)), border: Border.all(color: AppColors.border)),
              padding: EdgeInsets.symmetric(horizontal: rs(context, 12), vertical: rs(context, 12)),
              child: Row(
                children: [
                  Icon(Icons.person_outline, size: 16, color: AppColors.textMuted),
                  SizedBox(width: rs(context, 8)),
                  Expanded(
                    child: Text(
                      _usersLoading ? 'Loading users...' : (_selectedUser ?? 'All Users'),
                      style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w600, color: _selectedUser != null ? AppColors.textPrimary : AppColors.textMuted),
                    ),
                  ),
                  if (_selectedUser != null)
                    GestureDetector(onTap: _clearUserFilter, child: Icon(Icons.close, size: 16, color: AppColors.textMuted))
                  else
                    Icon(Icons.expand_more, size: 18, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeSegment(BuildContext context, String label, _DateMode mode) {
    final active = _mode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => _switchMode(mode),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: rs(context, 9)),
          decoration: BoxDecoration(
            color: active ? _accent : _chipBg,
            borderRadius: BorderRadius.circular(rs(context, 10)),
          ),
          alignment: Alignment.center,
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w700, color: active ? Colors.white : _accentDark)),
        ),
      ),
    );
  }

  Widget _dateField(BuildContext context, String label, DateTime? value, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: rs(context, 10), horizontal: rs(context, 12)),
        decoration: BoxDecoration(color: _chipBg, borderRadius: BorderRadius.circular(rs(context, 10))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: rs(context, 9), fontWeight: FontWeight.w700, color: _accentDark.withOpacity(0.6), letterSpacing: 0.6)),
            SizedBox(height: rs(context, 3)),
            Text(value != null ? _fmtQueryDate(value) : 'Select', style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: _accentDark)),
          ],
        ),
      ),
    );
  }

  Widget _iconGhostButton(BuildContext context, IconData icon, VoidCallback? onTap) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: rs(context, 38),
        height: rs(context, 38),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _chipBg.withOpacity(enabled ? 1 : 0.5), borderRadius: BorderRadius.circular(rs(context, 10))),
        child: Icon(icon, color: enabled ? _accentDark : _accentDark.withOpacity(0.3), size: 20),
      ),
    );
  }

  // ── Compact chip row shown when filter panel is collapsed ──
  Widget _buildActiveFilterChips(BuildContext context) {
    final chips = <Widget>[];

    switch (_mode) {
      case _DateMode.single:
        chips.add(_chip(context, Icons.calendar_today, _isToday ? 'Today' : _fmtQueryDate(_selectedDate)));
        break;
      case _DateMode.range:
        if (_rangeFrom != null && _rangeTo != null) {
          chips.add(_chip(context, Icons.date_range, '${_fmtShort(_rangeFrom!)} – ${_fmtShort(_rangeTo!)}'));
        }
        break;
      case _DateMode.all:
        chips.add(_chip(context, Icons.all_inclusive, 'All dates'));
        break;
    }

    if (_selectedUser != null) {
      chips.add(_chip(context, Icons.person_outline, _selectedUser!));
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Container(
      color: AppColors.white,
      padding: EdgeInsets.fromLTRB(rs(context, 14), rs(context, 10), rs(context, 14), 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: chips),
      ),
    );
  }

  Widget _chip(BuildContext context, IconData icon, String label) {
    return Container(
      margin: EdgeInsets.only(right: rs(context, 8)),
      padding: EdgeInsets.symmetric(horizontal: rs(context, 10), vertical: rs(context, 6)),
      decoration: BoxDecoration(color: _chipBg, borderRadius: BorderRadius.circular(rs(context, 20)), border: Border.all(color: _chipBorder)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: _accentDark),
          SizedBox(width: rs(context, 5)),
          Text(label, style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: _accentDark)),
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
              onPressed: _fetchDailySales,
              style: ElevatedButton.styleFrom(backgroundColor: _accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10)))),
              child: const Text('Retry', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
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
}

class _BillRow extends StatelessWidget {
  final _Bill bill;
  final Color accent;
  final Color chipBg;
  final String Function(String) formatTime;
  const _BillRow({required this.bill, required this.accent, required this.chipBg, required this.formatTime});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: rs(context, 8)),
      padding: EdgeInsets.symmetric(vertical: rs(context, 12), horizontal: rs(context, 14)),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(rs(context, 14)),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: rs(context, 40),
            height: rs(context, 40),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(rs(context, 11))),
            child: Icon(Icons.receipt_long, color: accent, size: rs(context, 19)),
          ),
          SizedBox(width: rs(context, 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bill #${bill.billno}', style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                SizedBox(height: rs(context, 3)),
                Text('${formatTime(bill.time)} · ${bill.user}', style: TextStyle(fontSize: rs(context, 11), color: AppColors.textMuted)),
              ],
            ),
          ),
          Text('₹${bill.amount.toStringAsFixed(bill.amount.truncateToDouble() == bill.amount ? 0 : 2)}',
              style: headlineFont(fontSize: rs(context, 16), color: accent)),
        ],
      ),
    );
  }
}