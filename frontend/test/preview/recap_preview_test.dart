// Gera a prévia em imagem da retrospectiva e das estatísticas (não é um
// teste de verdade: só roda com RECAP_PREVIEW_DIR apontando para uma pasta
// com recap.json, no formato do servidor).
//
//   RECAP_PREVIEW_DIR=/caminho flutter test test/preview/recap_preview_test.dart
//
// Saída em <pasta>/out: uma imagem 1080×1920 por tela, o painel com todas
// (painel.png) e a tela de estatísticas (estatisticas.png).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bergastream/app/routes.dart';
import 'package:bergastream/core/storage/key_value_store.dart';
import 'package:bergastream/core/theme/berga_theme.dart';
import 'package:bergastream/data/models/insights.dart';
import 'package:bergastream/data/repositories/insights_repository.dart';
import 'package:bergastream/features/insights/recap/recap_motion.dart';
import 'package:bergastream/features/insights/recap/recap_slides.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_harness.dart';

final _dir = Platform.environment['RECAP_PREVIEW_DIR'];

Future<void> _loadFonts() async {
  final bricolage = FontLoader('BricolageGrotesque');
  for (final w in ['Regular', 'SemiBold', 'ExtraBold']) {
    bricolage.addFont(
      rootBundle.load('assets/fonts/BricolageGrotesque-$w.ttf'),
    );
  }
  await bricolage.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

/// As imagens locais (file://) usadas pela prévia, já decodificadas.
Future<void> _precache(WidgetTester tester, Set<String> urls) async {
  final context = tester.element(find.byType(MaterialApp).first);
  await tester.runAsync(() async {
    for (final u in urls) {
      await precacheImage(FileImage(File(Uri.parse(u).toFilePath())), context);
    }
  });
  await tester.pump();
}

Set<String> _fileUrls(Object? json) {
  final out = <String>{};
  void walk(Object? v) {
    if (v is Map) v.values.forEach(walk);
    if (v is List) v.forEach(walk);
    if (v is String && v.startsWith('file://')) out.add(v);
  }

  walk(json);
  return out;
}

Future<void> _save(
  WidgetTester tester,
  RenderRepaintBoundary box,
  String path,
  double ratio,
) async {
  await tester.runAsync(() async {
    final image = await box.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('prévia da retrospectiva', (tester) async {
    final dir = _dir;
    if (dir == null) return;
    await _loadFonts();
    final raw = jsonDecode(File('$dir/recap.json').readAsStringSync());
    final recap = Recap.fromJson(raw as Map<String, dynamic>);
    final urls = _fileUrls(raw);
    Directory('$dir/out').createSync(recursive: true);
    final slides = buildSlides(recap);

    tester.view.physicalSize = slideSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget app(Widget child) => ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: BergaTheme.dark,
        home: Material(child: child),
      ),
    );

    for (final (i, s) in slides.indexed) {
      final key = GlobalKey();
      await tester.pumpWidget(
        app(RepaintBoundary(key: key, child: s.builder())),
      );
      await _precache(tester, urls);
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _save(
        tester,
        box,
        '$dir/out/${(i + 1).toString().padLeft(2, '0')}-${s.id}.png',
        3,
      );
    }

    // Painel com todas as telas, lado a lado.
    const cols = 5;
    final rows = (slides.length / cols).ceil();
    const scale = 0.5;
    final w = slideSize.width * scale;
    final h = slideSize.height * scale;
    tester.view.physicalSize = Size(cols * (w + 12) + 12, rows * (h + 12) + 12);
    final sheet = GlobalKey();
    await tester.pumpWidget(
      app(
        RepaintBoundary(
          key: sheet,
          child: Container(
            color: const Color(0xFF222220),
            padding: const EdgeInsets.all(6),
            child: Wrap(
              children: [
                for (final s in slides)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: FittedBox(child: s.builder()),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await _precache(tester, urls);
    await _save(
      tester,
      sheet.currentContext!.findRenderObject()! as RenderRepaintBoundary,
      '$dir/out/painel.png',
      2,
    );
  });

  testWidgets('prévia das animações (quadros)', (tester) async {
    final dir = _dir;
    if (dir == null) return;
    await _loadFonts();
    final raw = jsonDecode(File('$dir/recap.json').readAsStringSync());
    final recap = Recap.fromJson(raw as Map<String, dynamic>);
    final urls = _fileUrls(raw);
    final frames = Directory('$dir/out/quadros')..createSync(recursive: true);
    tester.view.physicalSize = slideSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const show = [
      'intro',
      'tempo',
      'artista',
      'corrida',
      'musica',
      'decadas',
      'resumo',
    ];
    const fps = 20;
    const enterFrames = 36; // 1,8 s de entrada
    const holdFrames = 24; // 1,2 s parado
    var n = 0;
    for (final s in buildSlides(recap).where((s) => show.contains(s.id))) {
      final key = GlobalKey();
      for (var f = 0; f < enterFrames + holdFrames; f++) {
        final t = (f / enterFrames).clamp(0.0, 1.0);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: BergaTheme.dark,
              home: Material(
                child: RepaintBoundary(
                  key: key,
                  child: RecapMotion(
                    enter: AlwaysStoppedAnimation(t),
                    ambient: AlwaysStoppedAnimation((n / fps) / 12 % 1),
                    child: s.builder(),
                  ),
                ),
              ),
            ),
          ),
        );
        if (f == 0) await _precache(tester, urls);
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await _save(
          tester,
          box,
          '${frames.path}/${(n++).toString().padLeft(4, '0')}.png',
          1.5,
        );
      }
    }
  });

  testWidgets('prévia das estatísticas', (tester) async {
    final dir = _dir;
    if (dir == null) return;
    await _loadFonts();
    final raw = jsonDecode(File('$dir/recap.json').readAsStringSync());
    final recap = Recap.fromJson(raw as Map<String, dynamic>);
    await pumpBergastream(
      tester,
      insights: FakeInsightsRepository(
        summary: recap.summary,
        available: const [
          RecapInfo(
            kind: 'year',
            year: 2026,
            title: 'Seu 2026',
            isFinal: false,
          ),
          RecapInfo(
            kind: 'month',
            year: 2026,
            month: 11,
            title: 'Novembro de 2026',
          ),
          RecapInfo(
            kind: 'month',
            year: 2026,
            month: 10,
            title: 'Outubro de 2026',
          ),
        ],
      ),
      initialLocation: AppRoutes.insights,
      size: const Size(400, 3000),
    );
    await tester.pumpAndSettle();
    await _precache(tester, _fileUrls(raw));
    await tester.pumpAndSettle();
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(
        const Offset(0, 0) & const Size(400, 3000),
        pixelRatio: 2,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(
        '$dir/out/estatisticas.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
