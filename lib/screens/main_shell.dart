import 'package:flutter/material.dart';
import '../utils/theme.dart';
import 'home_screen.dart';
import 'menu_screen.dart';
import 'sales_hub_screen.dart';
import 'summary_hub_screen.dart';

class _TabData {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Color accent;
  const _TabData(this.label, this.icon, this.activeIcon, this.accent);
}

// Not `const` because AppColors.green's constness depends on your theme.dart;
// this keeps the list safe to build either way.
final List<_TabData> _tabs = [
  _TabData('Home', Icons.home_outlined, Icons.home_rounded, AppColors.green),
  _TabData('Menu', Icons.menu_book_outlined, Icons.menu_book_rounded, AppColors.green),
  _TabData('Sales', Icons.point_of_sale_outlined, Icons.point_of_sale_rounded, AppColors.green),
  _TabData('Summary', Icons.insights_outlined, Icons.insights_rounded, AppColors.green),
];

/// Top-level app shell: hosts the bottom tab bar and swaps between
/// Home / Menu / Sales / Summary while keeping each tab's state alive.
class MainShell extends StatefulWidget {
  final String username;
  const MainShell({super.key, required this.username});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  late final List<Widget> _pages = [
    HomeScreen(username: widget.username),
    const MenuScreen(embedded: true),
    const SalesHubScreen(),
    const SummaryHubScreen(),
  ];

  void _onTabTap(int i) {
    if (i == _index) return;
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: _AnimatedBottomBar(
        currentIndex: _index,
        onTap: _onTabTap,
      ),
    );
  }
}

class _AnimatedBottomBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  const _AnimatedBottomBar({required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(rs(context, 10), rs(context, 8), rs(context, 10), bottomInset > 0 ? bottomInset * 0.6 : rs(context, 8)),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, -4))],
      ),
      child: Row(
        children: List.generate(_tabs.length, (i) {
          final tab = _tabs[i];
          final active = i == currentIndex;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                margin: EdgeInsets.symmetric(horizontal: rs(context, 4)),
                padding: EdgeInsets.symmetric(vertical: rs(context, 8)),
                decoration: BoxDecoration(
                  color: active ? tab.accent.withOpacity(0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(rs(context, 14)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedScale(
                      scale: active ? 1.12 : 1.0,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          active ? tab.activeIcon : tab.icon,
                          key: ValueKey(active),
                          color: active ? tab.accent : const Color(0xFFAAAAAA),
                          size: rs(context, 22),
                        ),
                      ),
                    ),
                    SizedBox(height: rs(context, 3)),
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: rs(context, 10),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active ? tab.accent : const Color(0xFFAAAAAA),
                      ),
                      child: Text(tab.label),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
