/// Samsung-style T9 search over contacts: typed keypad digits match a name from the
/// start of any word (continuing across later words), the name's initials, or any
/// part of a phone number.
library;

class T9Entry {
  const T9Entry({required this.name, required this.numbers, this.id, this.extraTerms = const []});

  final String? id;
  final String name;
  final List<String> numbers;

  /// Optional searchable tokens (company, nickname, email, notes) encoded on the same T9 keys.
  final List<String> extraTerms;
}

class T9Match {
  const T9Match({required this.entry, required this.number, this.nameRange, this.numberRange});

  final T9Entry entry;

  /// The number to call for this result.
  final String number;

  /// `[start, end)` of matched characters in [T9Entry.name], for highlighting.
  final (int, int)? nameRange;

  /// `[start, end)` of matched characters in [number].
  final (int, int)? numberRange;
}

const _keys = {
  'a': '2',
  'b': '2',
  'c': '2',
  'd': '3',
  'e': '3',
  'f': '3',
  'g': '4',
  'h': '4',
  'i': '4',
  'j': '5',
  'k': '5',
  'l': '5',
  'm': '6',
  'n': '6',
  'o': '6',
  'p': '7',
  'q': '7',
  'r': '7',
  's': '7',
  't': '8',
  'u': '8',
  'v': '8',
  'w': '9',
  'x': '9',
  'y': '9',
  'z': '9',
};

/// Accented Latin letters fold to their base letter's key, and Cyrillic has its own phone
/// keypad layout, both as AOSP Dialer's SmartDial maps do, so "Иван" and "José" are found
/// whatever the app's language.
final _foreignKeys = () {
  const groups = {
    '2': 'àáâãäåāăąæçćĉċč' 'абвг',
    '3': 'ďđèéêëēĕėęě' 'деёжз',
    '4': 'ĝğġģĥħìíîïĩīĭįıİ' 'ийкл',
    '5': 'ĵķĺļľŀł' 'мноп',
    '6': 'ñńņňŉòóôõöøōŏőœ' 'рсту',
    '7': 'ŕŗřśŝşšßș' 'фхцч',
    '8': 'ţťŧțùúûüũūŭůűų' 'шщъы',
    '9': 'ŵýÿŷźżž' 'ьэюя',
  };
  return {
    for (final MapEntry(key: digit, value: letters) in groups.entries)
      for (final ch in letters.split('')) ch: digit,
  };
}();

const _cyrillicKeys = {'2': 'АБВГ', '3': 'ДЕЖЗ', '4': 'ИЙКЛ', '5': 'МНОП', '6': 'РСТУ', '7': 'ФХЦЧ', '8': 'ШЩЪЫ', '9': 'ЬЭЮЯ'};

/// A key's printed letters: [latin], or in Russian the Cyrillic ones, after [latin] only when
/// [showLatin] (Settings › Language › Show ABC on keypad; one line, so the key keeps its height).
String keyLetters(String digit, String latin, String localeName, {bool showLatin = false}) =>
    switch (localeName == 'ru' ? _cyrillicKeys[digit] : null) {
      final cyrillic? => showLatin ? '$latin $cyrillic' : cyrillic,
      null => latin,
    };

// Fast ASCII code-unit checks replace per-character RegExp calls on every keypad digit.
bool _isDigitCode(int c) => c >= 48 && c <= 57;

// Combining accents (a decomposed "é" is "e" + U+0301) belong to the letter before them.
bool _isCombiningCode(int c) => c >= 0x0300 && c <= 0x036F;

bool _isDialCharCode(int c) => _isDigitCode(c) || c == 43 || c == 42 || c == 35; // 0-9 + * #

bool _isAllDigits(String s) {
  if (s.isEmpty) return false;
  for (var i = 0; i < s.length; i++) {
    if (!_isDigitCode(s.codeUnitAt(i))) return false;
  }
  return true;
}

String? _digitOfCode(String name, int i) {
  final code = name.codeUnitAt(i);
  if (_isDigitCode(code)) return name[i];
  final lower = code >= 65 && code <= 90 ? code + 32 : code;
  if (lower >= 97 && lower <= 122) {
    if (lower <= 99) return '2'; // abc
    if (lower <= 102) return '3'; // def
    if (lower <= 105) return '4'; // ghi
    if (lower <= 108) return '5'; // jkl
    if (lower <= 111) return '6'; // mno
    if (lower <= 115) return '7'; // pqrs
    if (lower <= 118) return '8'; // tuv
    return '9'; // wxyz
  }
  if (code <= 127) return null;
  final ch = name[i];
  final c = ch.toLowerCase();
  // Raw [ch] too: Turkish İ lowercases to two characters.
  return _keys[c] ?? _foreignKeys[c] ?? _foreignKeys[ch];
}

final _lettersCache = <String, List<(int, String, bool)>>{};
const _maxLettersCache = 2000;

/// Returns matches for [query] (keypad digits, may include `*`, `#`, `+`), best first:
/// names matched at the first word, later words or initials, company/nickname/email/notes,
/// phone numbers, and 1-edit-distance fuzzy typo matches (`query.length >= 3`).
List<T9Match> t9Search(
  String query,
  Iterable<T9Entry> entries, {
  int limit = 50,
  List<String> Function(T9Entry entry)? noteTerms,
}) {
  if (query.isEmpty) return const [];
  final digitsOnly = _isAllDigits(query);
  final first = <T9Match>[];
  final other = <T9Match>[];
  final byExtra = <T9Match>[];
  final byNumber = <T9Match>[];
  final fuzzy = <T9Match>[];

  for (final entry in entries) {
    if (entry.numbers.isEmpty) continue;
    final nameLetters = digitsOnly ? _letters(entry.name) : null;
    final nameMatch = nameLetters != null ? _matchNameLetters(query, nameLetters) : null;
    if (nameMatch != null) {
      (nameMatch.$1 == 0 ? first : other).add(T9Match(entry: entry, number: entry.numbers.first, nameRange: nameMatch));
      continue;
    }
    var matchedExtra = false;
    if (digitsOnly) {
      final notes = noteTerms?.call(entry);
      for (final term in entry.extraTerms) {
        if (term.isNotEmpty && _matchNameLetters(query, _letters(term)) != null) {
          byExtra.add(T9Match(entry: entry, number: entry.numbers.first));
          matchedExtra = true;
          break;
        }
      }
      if (!matchedExtra && notes != null) {
        for (final term in notes) {
          if (term.isNotEmpty && _matchNameLetters(query, _letters(term)) != null) {
            byExtra.add(T9Match(entry: entry, number: entry.numbers.first));
            matchedExtra = true;
            break;
          }
        }
      }
    }
    if (matchedExtra) continue;

    var matchedNumber = false;
    for (final number in entry.numbers) {
      final range = _matchNumber(query, number);
      if (range != null) {
        byNumber.add(T9Match(entry: entry, number: number, numberRange: range));
        matchedNumber = true;
        break;
      }
    }
    if (!matchedNumber && nameLetters != null && query.length >= 4) {
      final fuzzyRange = _fuzzyMatchNameLetters(query, nameLetters);
      if (fuzzyRange != null) {
        fuzzy.add(T9Match(entry: entry, number: entry.numbers.first, nameRange: fuzzyRange));
      }
    }
  }
  final exact = [...first, ...other, ...byExtra, ...byNumber];
  if (exact.isNotEmpty) return exact.take(limit).toList();
  return fuzzy.take(limit).toList();
}

/// Name characters that carry a digit, with their index in the original name and
/// whether they start a word (cached across keystrokes).
List<(int, String, bool)> _letters(String name) {
  final cached = _lettersCache[name];
  if (cached != null) return cached;
  final out = <(int, String, bool)>[];
  var wordStart = true;
  for (var i = 0; i < name.length; i++) {
    final d = _digitOfCode(name, i);
    if (d == null && _isCombiningCode(name.codeUnitAt(i))) continue;
    if (d == null) {
      wordStart = true;
      continue;
    }
    out.add((i, d, wordStart));
    wordStart = false;
  }
  if (_lettersCache.length >= _maxLettersCache) _lettersCache.clear();
  return _lettersCache[name] = out;
}

(int, int)? _matchNameLetters(String query, List<(int, String, bool)> letters) {
  // From the start of any word, continuing through the rest of the name.
  for (var s = 0; s < letters.length; s++) {
    if (!letters[s].$3 || s + query.length > letters.length) continue;
    var ok = true;
    for (var k = 0; k < query.length && ok; k++) {
      ok = letters[s + k].$2 == query[k];
    }
    if (ok) return (letters[s].$1, letters[s + query.length - 1].$1 + 1);
  }
  // Initials: "53" finds "John Doe". Highlight covers first to last matched initial.
  if (query.length > 1) {
    final initials = [
      for (final l in letters)
        if (l.$3) l,
    ];
    if (query.length <= initials.length) {
      for (var s = 0; s + query.length <= initials.length; s++) {
        var ok = true;
        for (var k = 0; k < query.length && ok; k++) {
          ok = initials[s + k].$2 == query[k];
        }
        if (ok) return (initials[s].$1, initials[s + query.length - 1].$1 + 1);
      }
    }
  }
  return null;
}

/// 1-edit-distance fuzzy fallback over any word prefix of [letters] (handles one missed/swapped digit).
(int, int)? _fuzzyMatchNameLetters(String query, List<(int, String, bool)> letters) {
  final qLen = query.length;
  for (var s = 0; s < letters.length; s++) {
    if (!letters[s].$3) continue;
    for (final candLen in [qLen, qLen - 1, qLen + 1]) {
      if (candLen < 2 || s + candLen > letters.length) continue;
      if (_withinOneEdit(query, letters, s, candLen)) {
        return (letters[s].$1, letters[s + candLen - 1].$1 + 1);
      }
    }
  }
  return null;
}

bool _withinOneEdit(String query, List<(int, String, bool)> letters, int start, int candLen) {
  final qLen = query.length;
  if ((qLen - candLen).abs() > 1) return false;
  var i = 0;
  var j = 0;
  var edits = 0;
  while (i < qLen && j < candLen) {
    if (query[i] == letters[start + j].$2) {
      i++;
      j++;
      continue;
    }
    if (++edits > 1) return false;
    if (qLen > candLen) {
      i++;
    } else if (candLen > qLen) {
      j++;
    } else {
      i++;
      j++;
    }
  }
  if (i < qLen || j < candLen) edits++;
  return edits <= 1;
}

/// Matches [query] inside [number], ignoring spaces, dashes and brackets in the number.
(int, int)? _matchNumber(String query, String number) {
  final kept = <int>[]; // index in number of each kept char
  final buf = StringBuffer();
  for (var i = 0; i < number.length; i++) {
    if (_isDialCharCode(number.codeUnitAt(i))) {
      kept.add(i);
      buf.write(number[i]);
    }
  }
  final digits = buf.toString();
  var at = digits.indexOf(query);
  var length = query.length;
  // Typed national form against a saved international one: "0370…" finds "+92 370…",
  // the leading 0 standing in for a 1–3 digit country code. "0092…" is the same as "+92…".
  final intl = digits.startsWith('+') ? 1 : (digits.startsWith('00') ? 2 : 0);
  if (at < 0 && query.length >= 4 && query.startsWith('0') && intl > 0) {
    final rest = query.substring(1);
    // A short saved number ("+92") can't hold a longer code; startsWith throws past its end.
    for (var code = 1; code <= 3 && at < 0 && intl + code <= digits.length; code++) {
      if (digits.startsWith(rest, intl + code)) {
        at = intl + code;
        length = rest.length;
      }
    }
  }
  if (at < 0) return null;
  return (kept[at], kept[at + length - 1] + 1);
}
