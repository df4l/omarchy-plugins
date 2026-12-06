// Each base letter lists its accents from most to least common in French, so
// typing "e" then Enter gives é. "b" is the letter the entry is reached from.
function letter(lower, base, name, extra) {
  return [
    { c: lower, b: base, n: name, k: base + " " + name + " minuscule " + (extra || "") },
    { c: lower.toUpperCase(), b: base.toUpperCase(), n: name + " majuscule", k: base + " " + name + " majuscule " + (extra || "") }
  ]
}

function symbol(c, name, keywords, display) {
  return { c: c, b: "", n: name, k: name + " " + (keywords || ""), d: display }
}

var chars = [].concat(
  letter("é", "e", "e accent aigu", "aigu"),
  letter("è", "e", "e accent grave", "grave"),
  letter("ê", "e", "e accent circonflexe", "circonflexe chapeau"),
  letter("ë", "e", "e tréma", "trema"),
  letter("à", "a", "a accent grave", "grave"),
  letter("â", "a", "a accent circonflexe", "circonflexe chapeau"),
  letter("ä", "a", "a tréma", "trema"),
  letter("æ", "a", "a e collé", "ae ligature"),
  letter("ç", "c", "c cédille", "cedille"),
  letter("î", "i", "i accent circonflexe", "circonflexe chapeau"),
  letter("ï", "i", "i tréma", "trema"),
  letter("ô", "o", "o accent circonflexe", "circonflexe chapeau"),
  letter("œ", "o", "o e collé", "oe ligature"),
  letter("ö", "o", "o tréma", "trema"),
  letter("ù", "u", "u accent grave", "grave"),
  letter("û", "u", "u accent circonflexe", "circonflexe chapeau"),
  letter("ü", "u", "u tréma", "trema"),
  letter("ÿ", "y", "y tréma", "trema"),
  [
    symbol("«", "guillemet ouvrant", "citation chevron"),
    symbol("»", "guillemet fermant", "citation chevron"),
    symbol("’", "apostrophe typographique", "guillemet"),
    symbol("…", "points de suspension", "trois ellipse"),
    symbol("–", "tiret demi-cadratin", "moyen"),
    symbol("—", "tiret cadratin", "long dialogue"),
    symbol("·", "point médian", "median inclusif"),
    symbol("€", "euro", "monnaie"),
    symbol("°", "degré", "degre numero"),
    symbol("§", "paragraphe", "section"),
    symbol(" ", "espace insécable", "insecable nbsp", "⍽"),
    symbol(" ", "espace fine insécable", "insecable nnbsp", "⍽")
  ]
)

var unaccented = {
  "à": "a", "â": "a", "ä": "a", "æ": "ae", "ç": "c", "é": "e", "è": "e", "ê": "e", "ë": "e",
  "î": "i", "ï": "i", "ô": "o", "ö": "o", "œ": "oe", "ù": "u", "û": "u", "ü": "u", "ÿ": "y"
}

function plain(text) {
  return String(text || "").toLowerCase().replace(/[àâäæçéèêëîïôöœùûüÿ]/g, function(ch) {
    return unaccented[ch]
  })
}

function words(text) {
  return plain(text).split(/\s+/).filter(function(word) { return word.length > 0 })
}

function matches(item, terms) {
  var itemWords = words(item.k)
  return terms.every(function(term) {
    return itemWords.some(function(word) { return word.indexOf(term) === 0 })
  })
}

// Lower ranks first: the exact character, then the typed letter in the typed
// case, then the same letter in the other case, then anything else.
function rank(item, query) {
  if (item.c === query) return 0
  if (item.b && item.b === query) return 1
  if (item.b && plain(item.b) === plain(query)) return 2
  return 3
}

function filterChars(query) {
  var needle = String(query || "").trim()
  if (!needle) return chars.slice()

  var terms = words(needle)
  var hits = []
  for (var i = 0; i < chars.length; i++) {
    if (chars[i].c === needle || matches(chars[i], terms))
      hits.push({ item: chars[i], order: i, rank: rank(chars[i], needle) })
  }
  hits.sort(function(a, b) { return (a.rank - b.rank) || (a.order - b.order) })
  return hits.map(function(hit) { return hit.item })
}

if (typeof module !== "undefined") {
  module.exports = { chars: chars, filterChars: filterChars }
}
