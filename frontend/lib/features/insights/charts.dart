import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/theme/berga_text.dart';
import '../../data/models/insights.dart';
import 'insights_format.dart';
import 'recap/recap_motion.dart';

/// Barras verticais (por mês, dia da semana, hora). A maior fica em
/// destaque.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.bars,
    required this.color,
    required this.muted,
    required this.labelColor,
    this.height = 120,
    this.showEveryLabel = 1,
  });

  final List<({String label, double value})> bars;
  final Color color;
  final Color muted;
  final Color labelColor;
  final double height;

  /// Mostra 1 a cada N rótulos (as 24 horas não cabem).
  final int showEveryLabel;

  @override
  Widget build(BuildContext context) {
    final top = bars.fold<double>(0, (m, b) => max(m, b.value));
    final style = BergaText.secondary.copyWith(color: labelColor, fontSize: 10);
    return SizedBox(
      height: height + 18,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, b) in bars.indexed)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: top == 0 ? 2 : max(2, height * b.value / top),
                      decoration: BoxDecoration(
                        color: b.value == top && top > 0 ? color : muted,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 14,
                      child: i % showEveryLabel == 0
                          ? Text(b.label, style: style, maxLines: 1)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Barras horizontais com rótulo e valor (gêneros, décadas).
class ShareBars extends StatelessWidget {
  const ShareBars({
    super.key,
    required this.items,
    required this.color,
    required this.track,
    required this.textColor,
    this.valueColor,
  });

  final List<({String label, double share, String value})> items;
  final Color color;
  final Color track;
  final Color textColor;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = BergaText.body.copyWith(color: textColor);
    final value = BergaText.secondary.copyWith(color: valueColor ?? textColor);
    final top = items.fold<double>(0, (m, i) => max(m, i.share));
    // Na retrospectiva as barras crescem; fora dela, já aparecem cheias.
    return Grow(
      builder: (grow) => Column(
        children: [
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          i.label,
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(i.value, style: value),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LayoutBuilder(
                    builder: (context, box) => Stack(
                      children: [
                        Container(
                          height: 8,
                          width: box.maxWidth,
                          decoration: BoxDecoration(
                            color: track,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Container(
                          height: 8,
                          width: top == 0
                              ? 0
                              : box.maxWidth * i.share / top * grow,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Corrida dos artistas: a posição de cada um mês a mês (gráfico de
/// "bump"), com o nome no fim da linha.
class RaceChart extends StatelessWidget {
  const RaceChart({
    super.key,
    required this.steps,
    required this.colors,
    required this.textColor,
    required this.gridColor,
    this.height = 260,
  });

  final List<RaceStep> steps;
  final List<Color> colors;
  final Color textColor;
  final Color gridColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final names = steps.isEmpty
        ? <String>[]
        : [for (final e in steps.last.ranking) e.name];
    return Column(
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: Grow(
            delay: 0.15,
            length: 0.75,
            builder: (progress) => CustomPaint(
              painter: _RacePainter(steps, names, colors, gridColor, progress),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final s in steps)
              Text(
                monthKeyShort(s.month),
                style: BergaText.secondary.copyWith(
                  color: textColor,
                  fontSize: 10,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _RacePainter extends CustomPainter {
  _RacePainter(this.steps, this.names, this.colors, this.grid, this.progress);

  final List<RaceStep> steps;
  final List<String> names;
  final List<Color> colors;
  final Color grid;

  /// 0..1: até onde as linhas já foram desenhadas (da esquerda à direita).
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (steps.isEmpty || names.isEmpty) return;
    final rows = names.length;
    double y(int rank) => rows == 1
        ? size.height / 2
        : 12 + (size.height - 24) * rank / (rows - 1);
    double x(int i) => steps.length == 1
        ? size.width / 2
        : 8 + (size.width - 16) * i / (steps.length - 1);
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var r = 0; r < rows; r++) {
      canvas.drawLine(Offset(0, y(r)), Offset(size.width, y(r)), gridPaint);
    }
    for (final (n, name) in names.indexed) {
      final color = colors[n % colors.length];
      final line = Paint()
        ..color = color
        ..strokeWidth = n == 0 ? 5 : 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final path = Path();
      final reach = progress * (steps.length - 1);
      Offset? last;
      for (final (i, s) in steps.indexed) {
        final rank = s.ranking.indexWhere((e) => e.name == name);
        final point = Offset(x(i), y(rank < 0 ? rows - 1 : rank));
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else if (i <= reach) {
          path.lineTo(point.dx, point.dy);
        } else {
          // O pedaço até onde a linha chegou.
          final f = reach - (i - 1);
          if (f > 0 && last != null) {
            final p = Offset.lerp(last, point, f)!;
            path.lineTo(p.dx, p.dy);
          }
          break;
        }
        canvas.drawCircle(point, n == 0 ? 5 : 3.5, Paint()..color = color);
        last = point;
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _RacePainter old) =>
      old.steps != steps || old.colors != colors || old.progress != progress;
}
