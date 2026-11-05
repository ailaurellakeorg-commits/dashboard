import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import 'app_card.dart';

class PieSlice {
  const PieSlice({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;
}

/// A donut chart with a legend listing each slice's value and share.
class DistributionPieCard extends StatelessWidget {
  const DistributionPieCard({
    super.key,
    required this.title,
    required this.slices,
    required this.formatValue,
    required this.emptyMessage,
  });

  final String title;
  final List<PieSlice> slices;
  final String Function(double value) formatValue;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final shown = slices.where((slice) => slice.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = shown.fold<double>(0, (sum, slice) => sum + slice.value);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            Text(emptyMessage, style: const TextStyle(color: AppTheme.muted))
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final pie = SizedBox(
                  width: 200,
                  height: 200,
                  child: CustomPaint(
                    painter: _PiePainter(shown, total),
                    child: Center(
                      child: Text(
                        formatValue(total),
                        key: const ValueKey('pie-total'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                    ),
                  ),
                );
                final legend = Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    for (final slice in shown)
                      SizedBox(
                        width: 260,
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: slice.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                slice.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${formatValue(slice.value)} · '
                              '${(slice.value / total * 100).toStringAsFixed(1)}%',
                              style: const TextStyle(color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
                return constraints.maxWidth < 600
                    ? Column(
                        children: [pie, const SizedBox(height: 16), legend],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          pie,
                          const SizedBox(width: 32),
                          Expanded(child: legend),
                        ],
                      );
              },
            ),
        ],
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  const _PiePainter(this.slices, this.total);

  final List<PieSlice> slices;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 34.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep = slice.value / total * 2 * math.pi;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_PiePainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.total != total;
}
