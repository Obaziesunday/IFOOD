import '../core/text_utils.dart';

/// Parses natural questions like "Where do I find Scotch Bonnet in London?".
class PantryQuery {
  const PantryQuery(this.ingredient, this.location, this.place);
  final String ingredient;
  final String? location;
  final String? place;

  static const _places = {
    'london': 'uk', 'manchester': 'uk', 'birmingham': 'uk', 'leeds': 'uk', 'glasgow': 'uk', 'peckham': 'uk',
    'liverpool': 'uk', 'bristol': 'uk', 'uk': 'uk', 'england': 'uk', 'britain': 'uk', 'scotland': 'uk', 'wales': 'uk',
    'new york': 'us', 'houston': 'us', 'atlanta': 'us', 'chicago': 'us', 'los angeles': 'us', 'texas': 'us',
    'dallas': 'us', 'usa': 'us', 'us': 'us', 'america': 'us', 'washington': 'us', 'maryland': 'us', 'new jersey': 'us',
    'lagos': 'ng', 'abuja': 'ng', 'nigeria': 'ng', 'port harcourt': 'ng', 'ibadan': 'ng', 'enugu': 'ng', 'kano': 'ng',
    'accra': 'gh', 'kumasi': 'gh', 'ghana': 'gh', 'tamale': 'gh', 'takoradi': 'gh',
  };

  static const _stop = {
    'where', 'do', 'does', 'can', 'i', 'find', 'buy', 'get', 'in', 'at', 'near', 'me', 'the', 'a', 'an', 'to', 'for',
    'what', 'is', 'substitute', 'swap', 'replace', 'replacement', 'instead', 'of', 'use', 'shop', 'store', 'supermarket',
    'which', 'sell', 'sells', 'how', 'about', 'alternative', 'with', 'my', 'local', 'whats',
  };

  static PantryQuery parse(String raw) {
    var q = normalize(raw);
    String? loc, place;
    final sorted = _places.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final p in sorted) {
      final re = RegExp('(^| )${RegExp.escape(p)}( |\$)');
      if (re.hasMatch(q)) {
        loc = _places[p];
        place = titleCase(p);
        q = q.replaceAll(re, ' ');
        break;
      }
    }
    final words = q.split(' ').where((w) => w.isNotEmpty && !_stop.contains(w)).toList();
    return PantryQuery(words.join(' '), loc, place);
  }
}
