import 'package:flutter/material.dart';
import '../utils/theme.dart';

/// Fades + slides its [child] in, delayed by [index] * [stagger] ms.
/// Wrap list tiles / cards in this to get a classy staggered entrance.
class StaggeredFadeSlide extends StatefulWidget {
  final Widget child;
  final int index;
  final int stagger;
  final Offset beginOffset;
  const StaggeredFadeSlide({
    super.key,
    required this.child,
    required this.index,
    this.stagger = 60,
    this.beginOffset = const Offset(0, 0.15),
  });

  @override
  State<StaggeredFadeSlide> createState() => _StaggeredFadeSlideState();
}

class _StaggeredFadeSlideState extends State<StaggeredFadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
    Future.delayed(Duration(milliseconds: widget.stagger * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _c,
      child: SlideTransition(
        position: Tween<Offset>(begin: widget.beginOffset, end: Offset.zero)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic)),
        child: widget.child,
      ),
    );
  }
}

/// A single point for the trend chart.
class TrendPoint {
  final String label;
  final double value;
  const TrendPoint(this.label, this.value);
}

/// Animates a number counting up from 0 to [value] whenever [value]
/// changes, formatted with [format]. Used for hero stat headers
/// (e.g. "₹2.9L" ticking up on first load / refresh).
class AnimatedCountUpText extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle style;
  final Duration duration;

  const AnimatedCountUpText({
    super.key,
    required this.value,
    required this.format,
    required this.style,
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

/// An animated X-Y line chart used to show a sales/revenue trend
/// (e.g. last 7 days). Plots each [TrendPoint] as a dot on an X (day) /
/// Y (amount) axis, connects them with a smooth line, fills underneath
/// with a soft gradient, and animates in on first build. Replaces the
/// previous [AnimatedTrendBarChart]. Designed for light card backgrounds.
class AnimatedTrendLineChart extends StatefulWidget {
  final List<TrendPoint> points;
  final Color accent;
  final double height;
  final String Function(double) formatValue;

  const AnimatedTrendLineChart({
    super.key,
    required this.points,
    required this.accent,
    required this.formatValue,
    this.height = 170,
  });

  @override
  State<AnimatedTrendLineChart> createState() => _AnimatedTrendLineChartState();
}

class _AnimatedTrendLineChartState extends State<AnimatedTrendLineChart> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
    _animation = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);
    _c.forward();
  }

  @override
  void didUpdateWidget(covariant AnimatedTrendLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      _c
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text('No data yet', style: TextStyle(fontSize: rs(context, 12), color: const Color(0xFFBBBBBB))),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _LineChartPainter(
              points: widget.points,
              accent: widget.accent,
              progress: _animation.value,
              formatValue: widget.formatValue,
              labelStyle: TextStyle(fontSize: rs(context, 9), color: const Color(0xFF9A9A94)),
              valueLabelStyle: TextStyle(fontSize: rs(context, 8.5), color: const Color(0xFF5F5E5A), fontWeight: FontWeight.w600),
            ),
          ),
        );
      },
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<TrendPoint> points;
  final Color accent;
  final double progress;
  final String Function(double) formatValue;
  final TextStyle labelStyle;
  final TextStyle valueLabelStyle;

  _LineChartPainter({
    required this.points,
    required this.accent,
    required this.progress,
    required this.formatValue,
    required this.labelStyle,
    required this.valueLabelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double leftPad = 4;
    const double rightPad = 4;
    const double topPad = 22; // room for value labels above the highest point
    const double bottomPad = 20; // room for day labels

    final plotWidth = size.width - leftPad - rightPad;
    final plotHeight = size.height - topPad - bottomPad;
    final plotTop = topPad;
    final plotBottom = topPad + plotHeight;

    final values = points.map((p) => p.value).toList();
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final minValue = 0.0; // baseline the Y axis at zero for a true X-Y read
    final range = (maxValue - minValue) == 0 ? 1.0 : (maxValue - minValue);

    // ── Y-axis gridlines (min / mid / max) ──
    final gridPaint = Paint()
      ..color = const Color(0xFFEDEDE8)
      ..strokeWidth = 1;
    for (final frac in [0.0, 0.5, 1.0]) {
      final y = plotBottom - plotHeight * frac;
      canvas.drawLine(Offset(leftPad, y), Offset(size.width - rightPad, y), gridPaint);
      final gridValue = minValue + range * frac;
      final tp = TextPainter(
        text: TextSpan(text: formatValue(gridValue), style: labelStyle.copyWith(fontSize: 8, color: const Color(0xFFC9C9C2))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad, y - tp.height - 2));
    }

    // ── Compute final (target) point positions — no vertical animation here;
    // the animation instead traces the finished line left → right below. ──
    final n = points.length;
    final dx = n > 1 ? plotWidth / (n - 1) : 0.0;
    final positions = <Offset>[];
    for (int i = 0; i < n; i++) {
      final x = leftPad + (n > 1 ? dx * i : plotWidth / 2);
      final normalized = (values[i] - minValue) / range;
      final y = plotBottom - normalized * plotHeight;
      positions.add(Offset(x, y));
    }

    if (positions.length == 1) {
      final p = Paint()..color = accent;
      canvas.drawCircle(positions.first, 4 * Curves.easeOutBack.transform(progress).clamp(0.0, 1.4), p);
      return;
    }

    // ── Smooth line path (Catmull-Rom-ish via quadratic midpoints) ──
    final linePath = Path()..moveTo(positions.first.dx, positions.first.dy);
    for (int i = 0; i < positions.length - 1; i++) {
      final p0 = positions[i];
      final p1 = positions[i + 1];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      linePath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      if (i == positions.length - 2) {
        linePath.quadraticBezierTo(p1.dx, p1.dy, p1.dx, p1.dy);
      }
    }

    // ── Trace the line in left → right as [progress] goes 0 → 1, instead of
    // drawing the whole thing at once. Walk the path's metrics and keep only
    // the leading portion whose length matches the current progress. ──
    final metrics = linePath.computeMetrics().toList();
    final totalLength = metrics.fold<double>(0.0, (a, m) => a + m.length);
    final revealLength = totalLength * progress;

    final visiblePath = Path();
    Offset tipPoint = positions.first;
    double consumed = 0;
    for (final metric in metrics) {
      if (consumed >= revealLength) break;
      final remaining = revealLength - consumed;
      if (remaining >= metric.length) {
        visiblePath.addPath(metric.extractPath(0, metric.length), Offset.zero);
        final tangent = metric.getTangentForOffset(metric.length);
        if (tangent != null) tipPoint = tangent.position;
        consumed += metric.length;
      } else {
        visiblePath.addPath(metric.extractPath(0, remaining), Offset.zero);
        final tangent = metric.getTangentForOffset(remaining);
        if (tangent != null) tipPoint = tangent.position;
        consumed += remaining;
        break;
      }
    }

    // ── Gradient fill under the revealed portion of the line ──
    final fillPath = Path.from(visiblePath)
      ..lineTo(tipPoint.dx, plotBottom)
      ..lineTo(positions.first.dx, plotBottom)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [accent.withOpacity(0.22), accent.withOpacity(0.0)],
      ).createShader(Rect.fromLTWH(0, plotTop, size.width, plotHeight));
    canvas.drawPath(fillPath, fillPaint);

    // ── Line stroke (only the revealed portion) ──
    final linePaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(visiblePath, linePaint);

    // A little glowing tip at the leading edge while the line is still drawing.
    if (progress > 0.01 && progress < 0.999) {
      canvas.drawCircle(tipPoint, 5, Paint()..color = accent.withOpacity(0.18));
      canvas.drawCircle(tipPoint, 2.4, Paint()..color = accent);
    }

    // ── Points, X-axis day labels, and a value label on the peak ──
    // Each dot pops in with an easeOutBack bounce right as the traced line
    // reaches its x position, then its day/value labels fade in after.
    final peakIndex = values.indexOf(maxValue);
    for (int i = 0; i < positions.length; i++) {
      final pos = positions[i];
      final isPeak = i == peakIndex;

      // Reveal window for this point: starts when the line reaches it,
      // finishes a short beat later for a snappy staggered pop.
      final startAt = n > 1 ? i / (n - 1) : 0.0;
      final rawPointProgress = ((progress - startAt) * (n) * 1.6).clamp(0.0, 1.0);
      if (rawPointProgress <= 0) continue;
      final pop = Curves.easeOutBack.transform(rawPointProgress).clamp(0.0, 1.3);

      final baseRadius = isPeak ? 4.2 : 3.2;
      final r = baseRadius * pop;

      canvas.drawCircle(pos, r, Paint()..color = Colors.white);
      canvas.drawCircle(
        pos,
        r,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (isPeak) {
        canvas.drawCircle(pos, r * 0.5, Paint()..color = accent);
      }

      final labelOpacity = rawPointProgress.clamp(0.0, 1.0);

      // Day label under the X axis
      final dayTp = TextPainter(
        text: TextSpan(text: points[i].label, style: labelStyle.copyWith(color: labelStyle.color?.withOpacity(labelOpacity))),
        textDirection: TextDirection.ltr,
      )..layout();
      dayTp.paint(canvas, Offset(pos.dx - dayTp.width / 2, plotBottom + 6));

      // Value label above the peak point only, to avoid clutter
      if (isPeak && rawPointProgress > 0.7) {
        final valTp = TextPainter(
          text: TextSpan(text: formatValue(values[i]), style: valueLabelStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        final labelX = (pos.dx - valTp.width / 2).clamp(0.0, size.width - valTp.width);
        valTp.paint(canvas, Offset(labelX, (pos.dy - valTp.height - 6).clamp(0.0, size.height)));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.accent != accent || oldDelegate.progress != progress;
}

/// A minimal animated line chart built for dark hero headers (e.g. the
/// gradient zone at the top of a hub screen). No gridlines or axis —
/// just a smooth traced line, soft gradient fill, and a highlighted peak
/// point, so it reads well against a dark brand-gradient background.
class AnimatedHeroLineChart extends StatefulWidget {
  final List<TrendPoint> points;
  final Color lineColor;
  final double height;

  const AnimatedHeroLineChart({
    super.key,
    required this.points,
    required this.lineColor,
    this.height = 92,
  });

  @override
  State<AnimatedHeroLineChart> createState() => _AnimatedHeroLineChartState();
}

class _AnimatedHeroLineChartState extends State<AnimatedHeroLineChart> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
    _animation = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);
    _c.forward();
  }

  @override
  void didUpdateWidget(covariant AnimatedHeroLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      _c
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return SizedBox(height: widget.height);
    }

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _HeroLineChartPainter(
              points: widget.points,
              lineColor: widget.lineColor,
              progress: _animation.value,
              labelStyle: TextStyle(fontSize: rs(context, 9), color: Colors.white.withOpacity(0.45)),
              peakLabelStyle: TextStyle(fontSize: rs(context, 9), color: widget.lineColor, fontWeight: FontWeight.w700),
            ),
          ),
        );
      },
    );
  }
}

class _HeroLineChartPainter extends CustomPainter {
  final List<TrendPoint> points;
  final Color lineColor;
  final double progress;
  final TextStyle labelStyle;
  final TextStyle peakLabelStyle;

  _HeroLineChartPainter({
    required this.points,
    required this.lineColor,
    required this.progress,
    required this.labelStyle,
    required this.peakLabelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double leftPad = 4;
    const double rightPad = 4;
    const double topPad = 16;
    const double bottomPad = 18;

    final plotWidth = size.width - leftPad - rightPad;
    final plotHeight = size.height - topPad - bottomPad;
    final plotBottom = topPad + plotHeight;

    final values = points.map((p) => p.value).toList();
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    const minValue = 0.0;
    final range = (maxValue - minValue) == 0 ? 1.0 : (maxValue - minValue);

    final n = points.length;
    final dx = n > 1 ? plotWidth / (n - 1) : 0.0;
    final positions = <Offset>[];
    for (int i = 0; i < n; i++) {
      final x = leftPad + (n > 1 ? dx * i : plotWidth / 2);
      final normalized = (values[i] - minValue) / range;
      final y = plotBottom - normalized * plotHeight;
      positions.add(Offset(x, y));
    }

    if (positions.length == 1) {
      canvas.drawCircle(positions.first, 4, Paint()..color = lineColor);
      return;
    }

    // ── Smooth line path ──
    final linePath = Path()..moveTo(positions.first.dx, positions.first.dy);
    for (int i = 0; i < positions.length - 1; i++) {
      final p0 = positions[i];
      final p1 = positions[i + 1];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      linePath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      if (i == positions.length - 2) {
        linePath.quadraticBezierTo(p1.dx, p1.dy, p1.dx, p1.dy);
      }
    }

    // ── Trace left → right as progress goes 0 → 1 ──
    final metrics = linePath.computeMetrics().toList();
    final totalLength = metrics.fold<double>(0.0, (a, m) => a + m.length);
    final revealLength = totalLength * progress;

    final visiblePath = Path();
    Offset tipPoint = positions.first;
    double consumed = 0;
    for (final metric in metrics) {
      if (consumed >= revealLength) break;
      final remaining = revealLength - consumed;
      if (remaining >= metric.length) {
        visiblePath.addPath(metric.extractPath(0, metric.length), Offset.zero);
        final tangent = metric.getTangentForOffset(metric.length);
        if (tangent != null) tipPoint = tangent.position;
        consumed += metric.length;
      } else {
        visiblePath.addPath(metric.extractPath(0, remaining), Offset.zero);
        final tangent = metric.getTangentForOffset(remaining);
        if (tangent != null) tipPoint = tangent.position;
        consumed += remaining;
        break;
      }
    }

    // ── Soft gradient fill under the revealed line ──
    final fillPath = Path.from(visiblePath)
      ..lineTo(tipPoint.dx, plotBottom)
      ..lineTo(positions.first.dx, plotBottom)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [lineColor.withOpacity(0.35), lineColor.withOpacity(0.0)],
      ).createShader(Rect.fromLTWH(0, topPad, size.width, plotHeight));
    canvas.drawPath(fillPath, fillPaint);

    // ── Line stroke ──
    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(visiblePath, linePaint);

    // Glowing tip while the line is still drawing in.
    if (progress > 0.01 && progress < 0.999) {
      canvas.drawCircle(tipPoint, 5, Paint()..color = lineColor.withOpacity(0.25));
      canvas.drawCircle(tipPoint, 2.6, Paint()..color = lineColor);
    }

    // ── Peak point + day labels ──
    final peakIndex = values.indexOf(maxValue);
    for (int i = 0; i < positions.length; i++) {
      final pos = positions[i];
      final isPeak = i == peakIndex;

      final startAt = n > 1 ? i / (n - 1) : 0.0;
      final rawPointProgress = ((progress - startAt) * n * 1.6).clamp(0.0, 1.0);
      if (rawPointProgress <= 0) continue;
      final pop = Curves.easeOutBack.transform(rawPointProgress).clamp(0.0, 1.3);

      if (isPeak) {
        final r = 4.5 * pop;
        canvas.drawCircle(pos, r, Paint()..color = Colors.white);
        canvas.drawCircle(pos, r * 0.55, Paint()..color = lineColor);
      }

      final labelOpacity = rawPointProgress.clamp(0.0, 1.0);
      final style = isPeak ? peakLabelStyle : labelStyle;
      final baseOpacity = style.color?.opacity ?? 1.0;
      final dayTp = TextPainter(
        text: TextSpan(
          text: points[i].label,
          style: style.copyWith(color: style.color?.withOpacity(baseOpacity * labelOpacity)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      dayTp.paint(canvas, Offset(pos.dx - dayTp.width / 2, plotBottom + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _HeroLineChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor || oldDelegate.progress != progress;
}

/// A bigger, well-spaced module card for hub screens — replaces the
/// compact [HubModuleRow] where modules need more visual weight and
/// breathing room. Each card stands alone with its own border + soft
/// shadow rather than being packed into a single bordered list.
class HubModuleCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final VoidCallback onTap;

  const HubModuleCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(rs(context, 18)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(rs(context, 18)),
        child: Container(
          padding: EdgeInsets.all(rs(context, 16)),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rs(context, 18)),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(color: iconColor.withOpacity(0.06), blurRadius: 14, offset: const Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: rs(context, 52),
                height: rs(context, 52),
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(rs(context, 15))),
                alignment: Alignment.center,
                child: Icon(icon, size: 24, color: iconColor),
              ),
              SizedBox(width: rs(context, 14)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: rs(context, 15.5), fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    SizedBox(height: rs(context, 3)),
                    Text(subtitle, style: TextStyle(fontSize: rs(context, 12), color: AppColors.textMuted), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              SizedBox(width: rs(context, 8)),
              Container(
                width: rs(context, 30),
                height: rs(context, 30),
                decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(Icons.chevron_right_rounded, size: 18, color: iconColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain, card-free module row shared by the hub screens: icon chip,
/// title, subtitle, chevron, with a hairline divider underneath (skipped
/// on the last row in a list). Colors are passed in by the caller so this
/// stays theme-agnostic — callers should pass AppColors values only.
class HubModuleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final VoidCallback onTap;
  final bool isLast;

  const HubModuleRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.onTap,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: rs(context, 12), horizontal: rs(context, 2)),
        decoration: BoxDecoration(
          border: isLast ? null : Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: Row(
          children: [
            Container(
              width: rs(context, 40),
              height: rs(context, 40),
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(rs(context, 12))),
              alignment: Alignment.center,
              child: Icon(icon, size: 18, color: iconColor),
            ),
            SizedBox(width: rs(context, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: rs(context, 14.5), fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  SizedBox(height: rs(context, 2)),
                  Text(subtitle, style: TextStyle(fontSize: rs(context, 11.5), color: AppColors.textMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}

/// A generic animated donut / ring chart for two-way splits
/// (e.g. dine-in vs takeaway, veg vs non-veg).
class AnimatedDonut extends StatefulWidget {
  final double percent; // 0-100, the first segment
  final Color primaryColor;
  final Color secondaryColor;
  final double size;
  final double strokeWidth;
  final Widget? center;

  const AnimatedDonut({
    super.key,
    required this.percent,
    required this.primaryColor,
    required this.secondaryColor,
    this.size = 100,
    this.strokeWidth = 12,
    this.center,
  });

  @override
  State<AnimatedDonut> createState() => _AnimatedDonutState();
}

class _AnimatedDonutState extends State<AnimatedDonut> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _c.forward();
  }

  @override
  void didUpdateWidget(covariant AnimatedDonut oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.percent != widget.percent) {
      _c
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final animatedPercent = widget.percent * Curves.easeOutCubic.transform(_c.value);
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size(widget.size, widget.size),
                painter: _DonutPainter(
                  percent: animatedPercent,
                  primaryColor: widget.primaryColor,
                  secondaryColor: widget.secondaryColor,
                  strokeWidth: widget.strokeWidth,
                ),
              ),
              if (widget.center != null) widget.center!,
            ],
          ),
        );
      },
    );
  }
}

class _DonutPainter extends CustomPainter {
  final double percent;
  final Color primaryColor;
  final Color secondaryColor;
  final double strokeWidth;

  _DonutPainter({
    required this.percent,
    required this.primaryColor,
    required this.secondaryColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - strokeWidth / 2;

    final trackPaint = Paint()
      ..color = secondaryColor.withOpacity(0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = 2 * 3.14159265359 * (percent / 100);
    final primaryPaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -3.14159265359 / 2, sweep, false, primaryPaint);
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.percent != percent || oldDelegate.primaryColor != primaryColor;
}