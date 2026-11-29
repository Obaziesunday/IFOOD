import 'dart:math' as math;

const _diacritics = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ı': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ş': 's', 'ğ': 'g', 'ẹ': 'e', 'ọ': 'o', 'ṣ': 's', 'ā': 'a', 'ō': 'o',
};

/// Lowercase, strip accents and punctuation, collapse whitespace.
String normalize(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final r in lower.runes) {
    final c = String.fromCharCode(r);
    b.write(_diacritics[c] ?? c);
  }
  return b
      .toString()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r"[^a-z0-9ऀ-ॿ ]+"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String slugify(String s) => normalize(s).replaceAll(' ', '-');

List<String> tokens(String s) => normalize(s).split(' ').where((t) => t.isNotEmpty).toList();

int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// 0..1 similarity used for "closest matches" and fuzzy search.
double similarity(String a, String b) {
  final x = normalize(a), y = normalize(b);
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  if (y.contains(x) || x.contains(y)) return 0.85;
  final lev = 1 - levenshtein(x, y) / math.max(x.length, y.length);
  // Token overlap rewards "banga soup" ~ "egusi soup" a little, more for shared rare words.
  final tx = x.split(' ').toSet(), ty = y.split(' ').toSet();
  final overlap = tx.intersection(ty).length / math.max(tx.length, ty.length);
  // Best per-token edit similarity ("tacos" vs "taco").
  var best = 0.0;
  for (final a in tx) {
    for (final b in ty) {
      if (a.length < 3 || b.length < 3) continue;
      final s = 1 - levenshtein(a, b) / math.max(a.length, b.length);
      if (s > best) best = s;
    }
  }
  return math.max(lev, math.max(overlap * 0.7, best * 0.8));
}

/// Score how well [query] matches [fields] (title first). 0 = no match.
double matchScore(String query, List<String> fields) {
  final q = normalize(query);
  if (q.isEmpty) return 1;
  final qt = q.split(' ');
  var best = 0.0;
  for (var i = 0; i < fields.length; i++) {
    final f = normalize(fields[i]);
    if (f.isEmpty) continue;
    final weight = i == 0 ? 1.0 : 0.8;
    double s;
    if (f == q) {
      s = 1.0;
    } else if (f.startsWith(q)) {
      s = 0.95;
    } else if (f.contains(q)) {
      s = 0.85;
    } else if (qt.every((t) => f.split(' ').any((w) => w.startsWith(t) || (t.length > 4 && w.startsWith(t.substring(0, t.length - 1)))))) {
      s = 0.75;
    } else {
      s = 0;
    }
    if (s * weight > best) best = s * weight;
  }
  return best;
}

String titleCase(String s) => s
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
    .join(' ');
