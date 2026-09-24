import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';
import 'animated_charts.dart';
import 'item_summary_screen.dart';
import 'type_summary_screen.dart';

/// Summary tab — landing hub for all analytical summaries.
/// Light, editorial layout: a single green hero card surfaces today's
/// top-selling item (live from the item-summary API) with its share of
/// today's total, then a plain module list sits below.
class SummaryHubScreen extends StatefulWidget {
  const SummaryHubScreen({super.key});

  @override
  State<SummaryHubScreen> createState() => _SummaryHubScreenState();
}

class _SummaryHubScreenState extends State<SummaryHubScreen> {
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

  bool _loading = true;
  String? _topItemName;
  double _topItemQty = 0;
  double _topItemAmount = 0;
  double _totalItemsSold = 0;
  int _distinctItems = 0;

  double get _topItemSharePercent => _totalItemsSold > 0 ? (_topItemQty / _totalItemsSold) * 100 : 0;

  @override
  void initState() {
    super.initState();
    _fetchTodaySummary();
  }

  Future<void> _fetchTodaySummary() async {
    setState(() => _loading = true);
    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      // NOTE: mirrors the same client_id query pattern used by the sales
      // endpoints. If ItemSummaryScreen already calls a different path or
      // returns different field names, point this at that same endpoint /
      // fields instead — this just needs a list of {name, quantity, amount}.
      final uri = Uri.parse('$_baseUrl/mobile/item-summary/').replace(queryParameters: {
        'client_id': clientId,
      });
      final response = await http.get(uri);
      if (response.statusCode != 200) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();

      double parseNum(dynamic raw) => raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '') ?? 0.0;

      if (items.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _topItemName = null;
          _topItemQty = 0;
          _topItemAmount = 0;
          _totalItemsSold = 0;
          _distinctItems = 0;
        });
        return;
      }

      Map<String, dynamic> topItem = items.first;
      double topQty = parseNum(topItem['quantity'] ?? topItem['qty'] ?? topItem['count']);
      double totalQty = 0;

      for (final item in items) {
        final qty = parseNum(item['quantity'] ?? item['qty'] ?? item['count']);
        totalQty += qty;
        if (qty > topQty) {
          topQty = qty;
          topItem = item;
        }
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _topItemName = topItem['item_name']?.toString() ?? topItem['name']?.toString() ?? '—';
        _topItemQty = topQty;
        _topItemAmount = parseNum(topItem['amount'] ?? topItem['total']);
        _totalItemsSold = totalQty;
        _distinctItems = items.length;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatAmount(double v) {
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _fetchTodaySummary,
          color: AppColors.green,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Plain editorial header ──
                Padding(
                  padding: EdgeInsets.fromLTRB(rs(context, 20), rs(context, 20), rs(context, 20), rs(context, 4)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ANALYTICS', style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: AppColors.primaryLight, letterSpacing: 2)),
                      SizedBox(height: rs(context, 4)),
                      Text('Summary', style: headlineFont(fontSize: rs(context, 26), color: AppColors.green)),
                    ],
                  ),
                ),

                // ── Hero card: top item today ──
                Padding(
                  padding: EdgeInsets.fromLTRB(rs(context, 20), rs(context, 16), rs(context, 20), rs(context, 4)),
                  child: StaggeredFadeSlide(
                    index: 0,
                    child: Container(
                      padding: EdgeInsets.all(rs(context, 18)),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primaryDark, AppColors.green],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(rs(context, 18)),
                      ),
                      child: _loading
                          ? SizedBox(
                              height: rs(context, 90),
                              child: const Center(child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2)),
                            )
                          : (_topItemName == null
                              ? SizedBox(
                                  height: rs(context, 60),
                                  child: Center(
                                    child: Text('No sales yet today', style: TextStyle(fontSize: rs(context, 13), color: Colors.white.withOpacity(0.75))),
                                  ),
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    AnimatedDonut(
                                      percent: _topItemSharePercent.clamp(0, 100),
                                      primaryColor: AppColors.primaryLight,
                                      secondaryColor: Colors.white,
                                      size: rs(context, 82),
                                      strokeWidth: rs(context, 9),
                                      center: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('${_topItemSharePercent.toStringAsFixed(0)}%', style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w700, color: AppColors.white)),
                                          Text('share', style: TextStyle(fontSize: rs(context, 8), color: Colors.white.withOpacity(0.7))),
                                        ],
                                      ),
                                    ),
                                    SizedBox(width: rs(context, 18)),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('TOP ITEM TODAY', style: TextStyle(fontSize: rs(context, 9.5), fontWeight: FontWeight.w600, color: AppColors.primaryLight, letterSpacing: 0.8)),
                                          SizedBox(height: rs(context, 4)),
                                          Text(
                                            _topItemName!,
                                            style: headlineFont(fontSize: rs(context, 17), color: AppColors.white),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          SizedBox(height: rs(context, 3)),
                                          Text(
                                            '${_topItemQty.toStringAsFixed(0)} sold · ${_formatAmount(_topItemAmount)}',
                                            style: TextStyle(fontSize: rs(context, 12), fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.85)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                )),
                    ),
                  ),
                ),

                // ── Two quiet stat tiles ──
                if (!_loading && _topItemName != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(rs(context, 20), rs(context, 12), rs(context, 20), 0),
                    child: Row(
                      children: [
                        Expanded(child: _StatTile(label: 'ITEMS SOLD', value: _totalItemsSold.toStringAsFixed(0))),
                        SizedBox(width: rs(context, 10)),
                        Expanded(child: _StatTile(label: 'DISTINCT ITEMS', value: _distinctItems.toString())),
                      ],
                    ),
                  ),

                // ── Module list ──
                Padding(
                  padding: EdgeInsets.fromLTRB(rs(context, 20), rs(context, 22), rs(context, 20), rs(context, 24)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('EXPLORE', style: TextStyle(fontSize: rs(context, 10), fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.2)),
                      SizedBox(height: rs(context, 12)),
                      StaggeredFadeSlide(
                        index: 1,
                        child: HubModuleCard(
                          title: 'Item summary',
                          subtitle: 'Best selling items, ranked',
                          icon: Icons.inventory_2_outlined,
                          iconColor: AppColors.green,
                          iconBg: AppColors.green.withOpacity(0.12),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ItemSummaryScreen())),
                        ),
                      ),
                      SizedBox(height: rs(context, 14)),
                      StaggeredFadeSlide(
                        index: 2,
                        child: HubModuleCard(
                          title: 'Type summary',
                          subtitle: 'Order type breakdown',
                          icon: Icons.schedule_outlined,
                          iconColor: AppColors.green,
                          iconBg: AppColors.green.withOpacity(0.12),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CategorySummaryScreen())),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet stat tile — muted label above, bold value below. Used for the
/// small supporting numbers under the hero card.
class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(rs(context, 14)),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(rs(context, 12)),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: rs(context, 9.5), fontWeight: FontWeight.w600, color: AppColors.textMuted, letterSpacing: 0.5)),
          SizedBox(height: rs(context, 3)),
          Text(value, style: TextStyle(fontSize: rs(context, 19), fontWeight: FontWeight.w700, color: AppColors.green)),
        ],
      ),
    );
  }
}