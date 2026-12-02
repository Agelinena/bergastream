import '../../data/models/insights.dart';

/// Textos e números das estatísticas e retrospectivas, em pt-BR.

const monthNames = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

const monthShort = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez',
];

/// 1 = segunda ... 7 = domingo (ISO).
const weekdayShort = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

/// 12.345 → "12.345".
String thousands(int n) {
  final s = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write('.');
    out.write(s[i]);
  }
  return out.toString();
}

/// Minutos inteiros (como o Wrapped): "12.345".
String minutesOf(int seconds) => thousands((seconds / 60).round());

/// "4 h 12 min", "38 min".
String hoursAndMinutes(int seconds) {
  final m = (seconds / 60).round();
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// "2026-03-14" → "14 de março".
String dayLabel(String isoDay) {
  final d = DateTime.tryParse(isoDay);
  if (d == null) return isoDay;
  return '${d.day} de ${monthNames[d.month - 1]}';
}

/// "2026-03" → "mar".
String monthKeyShort(String key) {
  final m = int.tryParse(key.split('-').last) ?? 1;
  return monthShort[(m - 1).clamp(0, 11)];
}

/// Variação em relação ao período anterior: "+23%", "−8%", ou nulo.
String? deltaLabel(int now, int before) {
  if (before <= 0) return null;
  final pct = ((now - before) / before * 100).round();
  if (pct == 0) return 'igual ao período anterior';
  return '${pct > 0 ? '+' : '−'}${pct.abs()}% que o período anterior';
}

/// "1 música", "3 músicas".
String plural(int n, String one, String many) =>
    '${thousands(n)} ${n == 1 ? one : many}';

/// Tipo de ouvinte: nome e descrição.
({String name, String detail}) listenerText(ListenerType t) => switch (t.kind) {
  'fiel' => (
    name: 'Fiel',
    detail:
        '${(t.top5Share * 100).round()}% do que você ouviu foi dos seus '
        '5 artistas. Quando você gosta, é pra valer.',
  ),
  'explorador' => (
    name: 'Explorador',
    detail:
        '${(t.discoveryShare * 100).round()}% dos artistas que você ouviu '
        'eram novidade. Sempre atrás do próximo som.',
  ),
  'notivago' => (
    name: 'Notívago',
    detail:
        '${(t.nightShare * 100).round()}% das suas músicas tocaram entre '
        '22h e 5h. A noite é sua.',
  ),
  'madrugador' => (
    name: 'Madrugador',
    detail:
        'Boa parte do seu som toca cedinho, antes das 9h. O dia já começa '
        'com trilha sonora.',
  ),
  'maratonista' => (
    name: 'Maratonista',
    detail:
        'Mais de 3 horas por dia, em média, nos dias em que você ouviu. '
        'Fôlego de sobra.',
  ),
  _ => (
    name: 'Eclético',
    detail:
        'Um pouco de tudo, sem se prender a ninguém: ${t.genres} gêneros '
        'diferentes no seu topo.',
  ),
};

/// "Gênero" do Last.fm em português, quando é dos comuns.
String genreLabel(String tag) {
  const names = {
    'mpb': 'MPB',
    'brazilian': 'música brasileira',
    'samba': 'samba',
    'bossa nova': 'bossa nova',
    'sertanejo': 'sertanejo',
    'forro': 'forró',
    'funk carioca': 'funk carioca',
    'pagode': 'pagode',
    'rock': 'rock',
    'pop': 'pop',
    'indie': 'indie',
    'electronic': 'eletrônica',
    'hip-hop': 'hip-hop',
    'hip hop': 'hip-hop',
    'rap': 'rap',
    'jazz': 'jazz',
    'classical': 'clássica',
    'metal': 'metal',
    'alternative': 'alternativo',
    'soundtrack': 'trilha sonora',
    'reggae': 'reggae',
    'soul': 'soul',
    'r&b': 'R&B',
    'rnb': 'R&B',
    'country': 'country',
    'blues': 'blues',
    'folk': 'folk',
    'punk': 'punk',
    'dance': 'dance',
    'k-pop': 'K-pop',
  };
  return names[tag] ?? tag;
}

/// "Sua música tem cara de 1998": como o Spotify chama "idade musical".
String musicalAgeLine(int medianYear) => switch (medianYear) {
  < 1970 =>
    'Alma vintage: o coração do seu som é dos anos ${medianYear ~/ 10 % 10}0.',
  < 2000 => 'Seu som tem raízes nos anos ${medianYear ~/ 10 % 10}0.',
  < 2015 => 'Seu som mora nos anos 2000 e começo dos 2010.',
  _ => 'Você vive no agora: o meio do seu som é de $medianYear.',
};
