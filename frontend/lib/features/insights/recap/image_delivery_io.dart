import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<String?> deliverImages(
  List<({String name, Uint8List bytes})> files, {
  String? text,
}) async {
  if (files.isEmpty) return null;
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        files: [
          for (final f in files)
            XFile.fromData(f.bytes, mimeType: 'image/png', name: f.name),
        ],
        fileNameOverrides: [for (final f in files) f.name],
      ),
    );
    return null;
  }
  return _saveToFolder(files);
}

/// Na galeria do celular (álbum Bergastream); no computador, na pasta de
/// imagens.
Future<String?> saveImages(List<({String name, Uint8List bytes})> files) async {
  if (files.isEmpty) return null;
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      if (!await Gal.hasPermission(toAlbum: true) &&
          !await Gal.requestPermission(toAlbum: true)) {
        return 'Sem permissão para salvar na galeria';
      }
      for (final f in files) {
        await Gal.putImageBytes(
          f.bytes,
          album: 'Bergastream',
          name: f.name.replaceAll('.png', ''),
        );
      }
    } on GalException catch (e) {
      return 'Não deu para salvar na galeria (${e.type.message})';
    }
    return files.length == 1
        ? 'Imagem salva na galeria'
        : '${files.length} imagens salvas na galeria';
  }
  return _saveToFolder(files);
}

Future<String?> _saveToFolder(
  List<({String name, Uint8List bytes})> files,
) async {
  final dir = await _picturesDir();
  await dir.create(recursive: true);
  for (final f in files) {
    await File('${dir.path}/${f.name}').writeAsBytes(f.bytes);
  }
  return files.length == 1
      ? 'Imagem salva em ${dir.path}'
      : '${files.length} imagens salvas em ${dir.path}';
}

/// Imagens/Bergastream (XDG_PICTURES_DIR no Linux, Pictures no Windows),
/// senão Downloads.
Future<Directory> _picturesDir() async {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'];
  String? base;
  if (Platform.isLinux) {
    base = env['XDG_PICTURES_DIR'];
    if (base == null && home != null) {
      final dirs = File('$home/.config/user-dirs.dirs');
      if (dirs.existsSync()) {
        final m = RegExp(
          r'XDG_PICTURES_DIR="(.+)"',
        ).firstMatch(dirs.readAsStringSync());
        base = m?.group(1)?.replaceAll(r'$HOME', home);
      }
    }
  } else if (Platform.isWindows && home != null) {
    base = '$home\\Pictures';
  }
  if (base != null && Directory(base).existsSync()) {
    return Directory('$base${Platform.pathSeparator}Bergastream');
  }
  final downloads = await getDownloadsDirectory();
  return Directory(
    '${(downloads ?? await getApplicationDocumentsDirectory()).path}'
    '${Platform.pathSeparator}Bergastream',
  );
}
