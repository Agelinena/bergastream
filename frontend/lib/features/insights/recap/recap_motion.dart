import 'dart:math';

import 'package:flutter/widgets.dart';

/// Animação das telas da retrospectiva.
///
/// [enter] vai de 0 a 1 quando a tela entra (as peças aparecem em
/// sequência); [ambient] corre sem parar (fundo flutuando, foto se
/// aproximando). Sem [RecapMotion] acima (exportação, prévia, testes), tudo
/// fica no estado final.
class RecapMotion extends InheritedWidget {
  const RecapMotion({
    super.key,
    required this.enter,
    required this.ambient,
    required super.child,
  });

  final Animation<double> enter;
  final Animation<double> ambient;

  static const _still = AlwaysStoppedAnimation<double>(1);
  static const _rest = AlwaysStoppedAnimation<double>(0);

  static Animation<double> enterOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RecapMotion>()?.enter ??
      _still;

  static Animation<double> ambientOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RecapMotion>()?.ambient ??
      _rest;

  @override
  bool updateShouldNotify(RecapMotion old) =>
      old.enter != enter || old.ambient != ambient;
}

/// Parte de [t] entre [start] e [start] + [length], com curva.
double phase(
  double t,
  double start, [
  double length = 0.35,
  Curve curve = Curves.easeOutCubic,
]) => curve.transform(((t - start) / length).clamp(0.0, 1.0));

/// Aparece subindo (e opcionalmente crescendo) a partir de [delay] (0..1
/// do tempo de entrada).
class Reveal extends StatelessWidget {
  const Reveal({
    super.key,
    required this.child,
    this.delay = 0,
    this.length = 0.35,
    this.dy = 26,
    this.dx = 0,
    this.scale = 1,
  });

  final Widget child;
  final double delay;
  final double length;
  final double dy;
  final double dx;

  /// Tamanho no início (1 = sem crescer).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final enter = RecapMotion.enterOf(context);
    return AnimatedBuilder(
      animation: enter,
      child: child,
      builder: (_, child) {
        final p = phase(enter.value, delay, length, Curves.easeOutBack);
        final o = phase(enter.value, delay, length);
        return Opacity(
          opacity: o,
          child: Transform.translate(
            offset: Offset(dx * (1 - o), dy * (1 - o)),
            child: Transform.scale(
              scale: scale + (1 - scale) * p,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Número que conta de 0 até [value] (com o separador de milhar).
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    required this.style,
    required this.format,
    this.delay = 0.1,
    this.length = 0.6,
  });

  final int value;
  final TextStyle style;
  final String Function(int) format;
  final double delay;
  final double length;

  @override
  Widget build(BuildContext context) {
    final enter = RecapMotion.enterOf(context);
    return AnimatedBuilder(
      animation: enter,
      builder: (_, _) {
        final p = phase(enter.value, delay, length, Curves.easeOutExpo);
        return Text(format((value * p).round()), style: style);
      },
    );
  }
}

/// Fator de crescimento (barras, gráficos): 0 → 1 a partir de [delay].
class Grow extends StatelessWidget {
  const Grow({
    super.key,
    required this.builder,
    this.delay = 0.2,
    this.length = 0.5,
  });

  final Widget Function(double f) builder;
  final double delay;
  final double length;

  @override
  Widget build(BuildContext context) {
    final enter = RecapMotion.enterOf(context);
    return AnimatedBuilder(
      animation: enter,
      builder: (_, _) => builder(phase(enter.value, delay, length)),
    );
  }
}

/// Foto ou capa que se aproxima devagar (efeito Ken Burns).
class Drift extends StatelessWidget {
  const Drift({super.key, required this.child, this.amount = 0.06});

  final Widget child;
  final double amount;

  @override
  Widget build(BuildContext context) {
    final ambient = RecapMotion.ambientOf(context);
    return AnimatedBuilder(
      animation: ambient,
      child: child,
      builder: (_, child) => Transform.scale(
        scale: 1 + amount * (0.5 - 0.5 * cos(ambient.value * 2 * pi)),
        child: child,
      ),
    );
  }
}

/// Deslocamento de cada círculo do fundo, flutuando.
Offset floatOffset(double ambient, int index) {
  final a = ambient * 2 * pi + index * 1.7;
  return Offset(sin(a) * 22, cos(a * 0.8) * 18);
}

/// Coluna em que cada item aparece depois do anterior (os espaços não
/// contam). Mesma API da [Column].
class StaggerColumn extends StatelessWidget {
  const StaggerColumn({
    super.key,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.max,
    this.step = 0.07,
    this.start = 0.04,
  });

  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final double step;
  final double start;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    return Column(
      crossAxisAlignment: crossAxisAlignment,
      mainAxisAlignment: mainAxisAlignment,
      mainAxisSize: mainAxisSize,
      children: [
        for (final c in children)
          if (c is SizedBox && c.child == null || c is Spacer || c is Expanded)
            c
          else
            Reveal(delay: (start + step * i++).clamp(0.0, 0.7), child: c),
      ],
    );
  }
}
