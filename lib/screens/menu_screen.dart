import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../utils/theme.dart';
import '../utils/license_storage.dart';

/// Sort options available for the menu list. Sorting is done client-side
/// on whatever page of data is currently loaded, so it's instant and
/// doesn't require a re-fetch.
enum _SortOption { defaultOrder, priceLowHigh, priceHighLow, nameAZ }

extension on _SortOption {
  String get label {
    switch (this) {
      case _SortOption.defaultOrder:
        return 'Default';
      case _SortOption.priceLowHigh:
        return 'Price: Low to High';
      case _SortOption.priceHighLow:
        return 'Price: High to Low';
      case _SortOption.nameAZ:
        return 'Name: A to Z';
    }
  }

  IconData get icon {
    switch (this) {
      case _SortOption.defaultOrder:
        return Icons.sort;
      case _SortOption.priceLowHigh:
        return Icons.arrow_upward;
      case _SortOption.priceHighLow:
        return Icons.arrow_downward;
      case _SortOption.nameAZ:
        return Icons.sort_by_alpha;
    }
  }
}

class _CategoryMeta {
  final String label;
  final String emoji;
  const _CategoryMeta(this.label, this.emoji);
}

/// Friendly label + emoji for the short category codes the live API
/// actually returns (e.g. "AR", "MA", "SRTS") — verified against
/// GET /api/mobile/menu/. Unknown codes fall back to a keyword guess in
/// [_emojiForCategoryCode] so a new category added on the backend later
/// still renders sensibly without touching this file.
const Map<String, _CategoryMeta> _kCategoryMeta = {
  'AR': _CategoryMeta('Arabian Grill', '🍢'),
  'BI': _CategoryMeta('Biriyani', '🍚'),
  'BR': _CategoryMeta('Naan', '🫓'),
  'BRD': _CategoryMeta('Bread & Roti', '🫓'),
  'FJ': _CategoryMeta('Fresh Juice', '🧃'),
  'FLS': _CategoryMeta('Fresh Lime Soda', '🍋'),
  'General': _CategoryMeta('General', '🍽️'),
  'HB': _CategoryMeta('Hot Beverages', '☕'),
  'HD': _CategoryMeta('Health Drinks', '🥛'),
  'ICE': _CategoryMeta('Ice Cream', '🍨'),
  'M': _CategoryMeta('Mojito', '🍹'),
  'MA': _CategoryMeta('Mandhi', '🍗'),
  'MISH': _CategoryMeta('Milkshakes', '🥤'),
  'SA': _CategoryMeta('Falooda & Salad', '🍮'),
  'SH': _CategoryMeta('Shawaya', '🍗'),
  'SNA': _CategoryMeta('Snacks & Burgers', '🍔'),
  'SPC': _CategoryMeta('Avil Milk Special', '🥛'),
  'SRTS': _CategoryMeta('Starters', '🍤'),
};

String _labelForCategoryCode(String code) => _kCategoryMeta[code]?.label ?? code;

String _emojiForCategoryCode(String code) {
  final known = _kCategoryMeta[code];
  if (known != null) return known.emoji;
  final cat = code.toUpperCase();
  if (cat.contains('BEVERAGE') || cat.contains('DRINK') || cat.contains('TEA') || cat.contains('COFFEE')) return '☕';
  if (cat.contains('STARTER') || cat.contains('APPETIZER')) return '🥗';
  if (cat.contains('BIRYANI') || cat.contains('RICE')) return '🍚';
  if (cat.contains('BREAD') || cat.contains('NAAN') || cat.contains('ROTI') || cat.contains('PAROTTA')) return '🫓';
  if (cat.contains('DESSERT') || cat.contains('SWEET')) return '🍮';
  if (cat.contains('SOUP')) return '🥣';
  if (cat.contains('CHICKEN') || cat.contains('MEAT') || cat.contains('NON VEG') || cat.contains('NON-VEG')) return '🍗';
  if (cat.contains('FISH') || cat.contains('SEAFOOD') || cat.contains('PRAWN')) return '🐟';
  if (cat.contains('MAIN') || cat.contains('CURRY')) return '🍛';
  return '🍽️';
}

/// Marker used to interleave section headers into the flat ListView when
/// grouping items by category (used for the "All" tab with no active
/// search — the only time we have the full, unfiltered item set).
class _SectionHeader {
  final String categoryCode;
  const _SectionHeader(this.categoryCode);
}

class _MenuItem {
  final String itemCode;
  final String itemName;
  final double rate;
  final String category;
  final String? image;

  const _MenuItem({
    required this.itemCode,
    required this.itemName,
    required this.rate,
    required this.category,
    this.image,
  });

  factory _MenuItem.fromJson(Map<String, dynamic> json) {
    final rawRate = json['rate'];
    final parsedRate = rawRate is num ? rawRate.toDouble() : double.tryParse(rawRate?.toString() ?? '') ?? 0.0;
    final rawImage = json['image']?.toString().trim();
    return _MenuItem(
      itemCode: json['item_code']?.toString() ?? '',
      itemName: json['item_name']?.toString() ?? '',
      rate: parsedRate,
      category: json['category']?.toString() ?? '',
      image: (rawImage != null && rawImage.isNotEmpty) ? rawImage : null,
    );
  }
}

class MenuScreen extends StatefulWidget {
  /// Pass `embedded: true` when this screen is hosted inside a bottom-tab
  /// shell (no back button, since there's nothing to pop back to).
  final bool embedded;
  const MenuScreen({super.key, this.embedded = false});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  // NOTE: the live API currently returns `image: null` for every item, so
  // the image path below is speculative — kept in place (with a graceful
  // emoji fallback) for whenever the backend starts populating it.
  static const String _imageBaseUrl = 'https://dineprosyncapi.imcbs.com/media/';
  static const String _baseUrl = 'https://dineprosyncapi.imcbs.com/api';

  List<String> _categories = ['All'];
  List<_MenuItem> _items = [];
  Map<String, int> _categoryCounts = {};
  int _totalFromApi = 0;
  String _selectedCat = 'All';
  String _searchQuery = '';
  _SortOption _sortOption = _SortOption.defaultOrder;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  Timer? _searchDebounce;
  final TextEditingController _searchController = TextEditingController();

  bool get _showGrouped => _selectedCat == 'All' && _searchQuery.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    _fetchMenu();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchMenu({bool isRefresh = false}) async {
    setState(() {
      if (isRefresh) {
        _refreshing = true;
      } else {
        _loading = true;
      }
      _error = null;
    });

    try {
      final clientId = await LicenseStorage.getClientId();
      if (clientId == null || clientId.isEmpty) {
        setState(() {
          _loading = false;
          _refreshing = false;
          _error = 'No active license found. Please activate your license again.';
        });
        return;
      }

      final trimmedSearch = _searchQuery.trim();
      final queryParams = <String, String>{
        'client_id': clientId,
        if (_selectedCat != 'All') 'category': _selectedCat,
        if (trimmedSearch.isNotEmpty) 'search': trimmedSearch,
      };

      final uri = Uri.parse('$_baseUrl/mobile/menu/').replace(queryParameters: queryParams);
      final response = await http.get(uri);

      Map<String, dynamic> body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        body = {};
      }

      if (response.statusCode != 200) {
        final message = body['error']?.toString() ?? 'Failed to load menu. Please try again.';
        setState(() {
          _loading = false;
          _refreshing = false;
          _error = message;
        });
        return;
      }

      final data = (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
      final apiCategories = (body['categories'] as List? ?? []).map((c) => c.toString()).toList();
      final parsedItems = data.map(_MenuItem.fromJson).toList();

      // Only the unfiltered "All" fetch gives us a true per-category count,
      // so that's the only time we refresh the badge counts shown on chips.
      Map<String, int> counts = _categoryCounts;
      if (_selectedCat == 'All' && trimmedSearch.isEmpty) {
        counts = <String, int>{};
        for (final item in parsedItems) {
          counts[item.category] = (counts[item.category] ?? 0) + 1;
        }
      }

      setState(() {
        _loading = false;
        _refreshing = false;
        _items = parsedItems;
        _categories = ['All', ...apiCategories];
        _categoryCounts = counts;
        _totalFromApi = (body['total'] as num?)?.toInt() ?? parsedItems.length;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = 'Unable to connect. Please check your internet connection.';
      });
    }
  }

  void _onCategoryTap(String cat) {
    if (cat == _selectedCat) return;
    setState(() => _selectedCat = cat);
    _fetchMenu();
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 450), _fetchMenu);
  }

  void _clearSearch() {
    _searchController.clear();
    _searchDebounce?.cancel();
    setState(() => _searchQuery = '');
    _fetchMenu();
  }

  List<_MenuItem> _applySort(List<_MenuItem> list) {
    final items = [...list];
    switch (_sortOption) {
      case _SortOption.priceLowHigh:
        items.sort((a, b) => a.rate.compareTo(b.rate));
        break;
      case _SortOption.priceHighLow:
        items.sort((a, b) => b.rate.compareTo(a.rate));
        break;
      case _SortOption.nameAZ:
        items.sort((a, b) => a.itemName.compareTo(b.itemName));
        break;
      case _SortOption.defaultOrder:
        break;
    }
    return items;
  }

  /// Builds the flat list fed to ListView.builder. When browsing "All"
  /// with no active search, items are grouped under category section
  /// headers; otherwise (a specific category, or a search) it's a plain
  /// sorted list.
  List<dynamic> _buildRows() {
    if (!_showGrouped) return _applySort(_items);

    final byCategory = <String, List<_MenuItem>>{};
    for (final item in _items) {
      byCategory.putIfAbsent(item.category, () => []).add(item);
    }
    final orderedCodes = byCategory.keys.toList()
      ..sort((a, b) => _labelForCategoryCode(a).compareTo(_labelForCategoryCode(b)));

    final rows = <dynamic>[];
    for (final code in orderedCodes) {
      rows.add(_SectionHeader(code));
      rows.addAll(_applySort(byCategory[code]!));
    }
    return rows;
  }

  void _showItemDetails(_MenuItem item) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.fromLTRB(rs(context, 22), rs(context, 14), rs(context, 22), rs(context, 26) + MediaQuery.of(context).padding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: rs(context, 36),
                  height: 4,
                  margin: EdgeInsets.only(bottom: rs(context, 18)),
                  decoration: BoxDecoration(color: const Color(0xFFE0E0D8), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: rs(context, 52),
                    height: rs(context, 52),
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: const Color(0xFFE8F4E0), borderRadius: BorderRadius.circular(rs(context, 14))),
                    child: item.image != null
                        ? Image.network(
                            '$_imageBaseUrl${item.image}',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Text(_emojiForCategoryCode(item.category), style: TextStyle(fontSize: rs(context, 24))),
                          )
                        : Text(_emojiForCategoryCode(item.category), style: TextStyle(fontSize: rs(context, 24))),
                  ),
                  SizedBox(width: rs(context, 12)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.itemName, style: headlineFont(fontSize: rs(context, 17), color: AppColors.textPrimary)),
                        SizedBox(height: rs(context, 3)),
                        Text('${_labelForCategoryCode(item.category)} · #${item.itemCode}', style: TextStyle(fontSize: rs(context, 12), color: const Color(0xFFBBBBBB))),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: rs(context, 18)),
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: rs(context, 14)),
                decoration: BoxDecoration(color: const Color(0xFFF3F8EF), borderRadius: BorderRadius.circular(rs(context, 12))),
                alignment: Alignment.center,
                child: item.rate > 0
                    ? Text('₹${item.rate.toStringAsFixed(item.rate.truncateToDouble() == item.rate ? 0 : 2)}',
                        style: headlineFont(fontSize: rs(context, 22), color: AppColors.green))
                    : Text('Price on request', style: TextStyle(fontSize: rs(context, 15), fontWeight: FontWeight.w600, color: const Color(0xFFE0932A))),
              ),
            ],
          ),
        );
      },
    );
  }

  void _pickSort() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _SortOption.values.map((opt) {
              final selected = opt == _sortOption;
              return ListTile(
                leading: Icon(opt.icon, color: selected ? AppColors.green : const Color(0xFFBBBBBB)),
                title: Text(opt.label, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? AppColors.green : AppColors.textPrimary)),
                trailing: selected ? Icon(Icons.check, color: AppColors.green, size: 18) : null,
                onTap: () {
                  setState(() => _sortOption = opt);
                  Navigator.of(context).pop();
                },
              );
            }).toList(),
          ),
        );
      },
    );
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
            color: const Color(0xFF3D7A2A),
            padding: EdgeInsets.fromLTRB(rs(context, 18), MediaQuery.of(context).padding.top + rs(context, 14), rs(context, 18), rs(context, 16)),
            child: Column(
              children: [
                Row(
                  children: [
                    if (!widget.embedded) ...[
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
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Menu', style: headlineFont(fontSize: rs(context, 22), color: Colors.white)),
                          Text('${_totalFromApi > 0 ? _totalFromApi : _items.length} items · ${_categories.length - 1} categories',
                              style: TextStyle(fontSize: rs(context, 11), color: Colors.white.withOpacity(0.6))),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: _pickSort,
                      child: Container(
                        width: rs(context, 36),
                        height: rs(context, 36),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 10))),
                        child: Icon(_sortOption.icon, color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: rs(context, 12)),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: rs(context, 12)),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(rs(context, 12))),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: Colors.white.withOpacity(0.7), size: rs(context, 16)),
                      SizedBox(width: rs(context, 8)),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          style: TextStyle(fontSize: rs(context, 14), color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Search items...',
                            hintStyle: TextStyle(color: Colors.white.withOpacity(0.6)),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: rs(context, 10)),
                          ),
                        ),
                      ),
                      if (_searchQuery.isNotEmpty)
                        GestureDetector(
                          onTap: _clearSearch,
                          child: Icon(Icons.close, color: Colors.white.withOpacity(0.7), size: rs(context, 16)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Category pills ──
          Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(vertical: rs(context, 10)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: rs(context, 14)),
              child: Row(
                children: _categories.map((cat) {
                  final active = _selectedCat == cat;
                  final count = cat == 'All' ? null : _categoryCounts[cat];
                  final label = cat == 'All' ? 'All' : _labelForCategoryCode(cat);
                  final emoji = cat == 'All' ? '🍽️' : _emojiForCategoryCode(cat);
                  return Padding(
                    padding: EdgeInsets.only(right: rs(context, 8)),
                    child: GestureDetector(
                      onTap: () => _onCategoryTap(cat),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: rs(context, 14), vertical: rs(context, 7)),
                        decoration: BoxDecoration(
                          color: active ? AppColors.green : Colors.white,
                          borderRadius: BorderRadius.circular(rs(context, 20)),
                          border: Border.all(color: active ? AppColors.green : const Color(0xFFE0E0D8)),
                        ),
                        child: Text(
                          '$emoji $label${count != null ? ' ($count)' : ''}',
                          style: TextStyle(fontSize: rs(context, 12), color: active ? Colors.white : const Color(0xFF888888), fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: rs(context, 18), vertical: rs(context, 8)),
            child: Row(
              children: [
                Expanded(
                  child: Text(_loading ? 'Loading...' : '${_items.length} items', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB), fontWeight: FontWeight.w600, letterSpacing: 0.5)),
                ),
                if (_sortOption != _SortOption.defaultOrder)
                  Text(_sortOption.label, style: TextStyle(fontSize: rs(context, 11), color: AppColors.green, fontWeight: FontWeight.w600)),
              ],
            ),
          ),

          // ── List ──
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _loading
                  ? const Center(key: ValueKey('loading'), child: CircularProgressIndicator())
                  : _error != null
                      ? _buildError(context, _error!)
                      : _items.isEmpty
                          ? Center(
                              key: const ValueKey('empty'),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.restaurant_menu, size: rs(context, 32), color: const Color(0xFFDDDDDD)),
                                  SizedBox(height: rs(context, 10)),
                                  Text('No items found', style: TextStyle(fontSize: rs(context, 14), color: const Color(0xFFBBBBBB))),
                                ],
                              ),
                            )
                          : RefreshIndicator(
                              key: const ValueKey('list'),
                              color: AppColors.green,
                              onRefresh: () => _fetchMenu(isRefresh: true),
                              child: ListView.builder(
                                padding: EdgeInsets.fromLTRB(rs(context, 14), 0, rs(context, 14), rs(context, 24)),
                                itemCount: _buildRows().length,
                                itemBuilder: (context, i) {
                                  final rows = _buildRows();
                                  final row = rows[i];
                                  if (row is _SectionHeader) {
                                    final count = _categoryCounts[row.categoryCode] ?? 0;
                                    return Padding(
                                      padding: EdgeInsets.fromLTRB(rs(context, 4), i == 0 ? rs(context, 4) : rs(context, 16), rs(context, 4), rs(context, 8)),
                                      child: Row(
                                        children: [
                                          Text(_emojiForCategoryCode(row.categoryCode), style: TextStyle(fontSize: rs(context, 14))),
                                          SizedBox(width: rs(context, 6)),
                                          Text(_labelForCategoryCode(row.categoryCode), style: TextStyle(fontSize: rs(context, 13), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                                          SizedBox(width: rs(context, 6)),
                                          Text('· $count', style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                                        ],
                                      ),
                                    );
                                  }
                                  final item = row as _MenuItem;
                                  return _MenuItemRow(
                                    item: item,
                                    imageBaseUrl: _imageBaseUrl,
                                    emojiForCategory: _emojiForCategoryCode,
                                    labelForCategory: _labelForCategoryCode,
                                    onTap: () => _showItemDetails(item),
                                  );
                                },
                              ),
                            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, String message) {
    return Center(
      key: const ValueKey('error'),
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
              onPressed: () => _fetchMenu(),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rs(context, 10)))),
              child: const Text('Retry', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItemRow extends StatelessWidget {
  final _MenuItem item;
  final String imageBaseUrl;
  final String Function(String) emojiForCategory;
  final String Function(String) labelForCategory;
  final VoidCallback? onTap;

  const _MenuItemRow({
    required this.item,
    required this.imageBaseUrl,
    required this.emojiForCategory,
    required this.labelForCategory,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = item.image != null;
    final hasPrice = item.rate > 0;

    return GestureDetector(
      onTap: onTap,
      child: Container(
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
              width: rs(context, 42),
              height: rs(context, 42),
              alignment: Alignment.center,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFFE8F4E0),
                borderRadius: BorderRadius.circular(rs(context, 11)),
              ),
              child: hasImage
                  ? Image.network(
                      '$imageBaseUrl${item.image}',
                      fit: BoxFit.cover,
                      width: rs(context, 42),
                      height: rs(context, 42),
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Center(
                          child: SizedBox(
                            width: rs(context, 16),
                            height: rs(context, 16),
                            child: const CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) =>
                          Text(emojiForCategory(item.category), style: TextStyle(fontSize: rs(context, 20))),
                    )
                  : Text(emojiForCategory(item.category), style: TextStyle(fontSize: rs(context, 20))),
            ),
            SizedBox(width: rs(context, 10)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.itemName, style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w700, color: AppColors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                  SizedBox(height: rs(context, 3)),
                  Text(labelForCategory(item.category), style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                ],
              ),
            ),
            hasPrice
                ? Text('₹${item.rate.toStringAsFixed(item.rate.truncateToDouble() == item.rate ? 0 : 2)}',
                    style: headlineFont(fontSize: rs(context, 16), color: AppColors.green))
                : Text('On request', style: TextStyle(fontSize: rs(context, 11), fontWeight: FontWeight.w600, color: const Color(0xFFE0932A))),
          ],
        ),
      ),
    );
  }
}