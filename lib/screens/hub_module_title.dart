import 'package:flutter/material.dart';
import '../utils/theme.dart';

/// A tappable row used inside the Sales / Summary hub screens.
/// Has a press-scale animation for a "classy" tactile feel.
class HubModuleTile extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Color iconBg;
  final VoidCallback onTap;

  const HubModuleTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.iconBg,
    required this.onTap,
  });

  @override
  State<HubModuleTile> createState() => _HubModuleTileState();
}

class _HubModuleTileState extends State<HubModuleTile> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapUp: (_) => setState(() => _scale = 1.0),
      onTapCancel: () => setState(() => _scale = 1.0),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 100),
        child: Container(
          margin: EdgeInsets.only(bottom: rs(context, 10)),
          padding: EdgeInsets.all(rs(context, 14)),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(rs(context, 16)),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 3)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: rs(context, 46),
                height: rs(context, 46),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: widget.iconBg, borderRadius: BorderRadius.circular(rs(context, 13))),
                child: Icon(widget.icon, color: widget.accent, size: rs(context, 22)),
              ),
              SizedBox(width: rs(context, 12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, style: TextStyle(fontSize: rs(context, 14), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    SizedBox(height: rs(context, 2)),
                    Text(widget.subtitle, style: TextStyle(fontSize: rs(context, 11), color: const Color(0xFFBBBBBB))),
                  ],
                ),
              ),
              Container(
                width: rs(context, 28),
                height: rs(context, 28),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: widget.iconBg, shape: BoxShape.circle),
                child: Icon(Icons.arrow_forward_ios_rounded, color: widget.accent, size: rs(context, 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}