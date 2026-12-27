/// Turns the Pinyin people write into the numbered key the dictionary uses.
library;

const _vowels = 'aeiouü';
const _toneMarks = {'\u0304': 1, '\u0301': 2, '\u030C': 3, '\u0300': 4};
const _accented = {
  'ā': ('a', 1), 'á': ('a', 2), 'ǎ': ('a', 3), 'à': ('a', 4), //
  'ē': ('e', 1), 'é': ('e', 2), 'ě': ('e', 3), 'è': ('e', 4),
  'ī': ('i', 1), 'í': ('i', 2), 'ǐ': ('i', 3), 'ì': ('i', 4),
  'ō': ('o', 1), 'ó': ('o', 2), 'ǒ': ('o', 3), 'ò': ('o', 4),
  'ū': ('u', 1), 'ú': ('u', 2), 'ǔ': ('u', 3), 'ù': ('u', 4),
  'ǖ': ('v', 1), 'ǘ': ('v', 2), 'ǚ': ('v', 3), 'ǜ': ('v', 4),
  'ü': ('v', 0), 'ɡ': ('g', 0),
};

/// Every standard syllable without its tone, ü written as v.
final Set<String> _syllables = {
  for (final entry in const {
    '': 'a ai an ang ao e ei en eng er o ou',
    'b': 'a ai an ang ao ei en eng i ian iao ie in ing o u',
    'p': 'a ai an ang ao ei en eng i ian iao ie in ing o ou u',
    'm': 'a ai an ang ao e ei en eng i ian iao ie in ing iu o ou u',
    'f': 'a an ang ei en eng o ou u',
    'd': 'a ai an ang ao e ei en eng i ia ian iao ie ing iu ong ou u uan ui un uo',
    't': 'a ai an ang ao e ei eng i ian iao ie ing ong ou u uan ui un uo',
    'n': 'a ai an ang ao e ei en eng i ian iang iao ie in ing iu ong ou u uan uo v ve',
    'l': 'a ai an ang ao e ei eng i ia ian iang iao ie in ing iu o ong ou u uan un uo v ve',
    'g': 'a ai an ang ao e ei en eng ong ou u ua uai uan uang ui un uo',
    'k': 'a ai an ang ao e ei en eng ong ou u ua uai uan uang ui un uo',
    'h': 'a ai an ang ao e ei en eng ong ou u ua uai uan uang ui un uo',
    'j': 'i ia ian iang iao ie in ing iong iu u uan ue un',
    'q': 'i ia ian iang iao ie in ing iong iu u uan ue un',
    'x': 'i ia ian iang iao ie in ing iong iu u uan ue un',
    'zh': 'a ai an ang ao e ei en eng i ong ou u ua uai uan uang ui un uo',
    'ch': 'a ai an ang ao e en eng i ong ou u ua uai uan uang ui un uo',
    'sh': 'a ai an ang ao e ei en eng i ou u ua uai uan uang ui un uo',
    'r': 'an ang ao e en eng i ong ou u ua uan ui un uo',
    'z': 'a ai an ang ao e ei en eng i ong ou u uan ui un uo',
    'c': 'a ai an ang ao e en eng i ong ou u uan ui un uo',
    's': 'a ai an ang ao e en eng i ong ou u uan ui un uo',
    'y': 'a an ang ao e i in ing o ong ou u uan ue un',
    'w': 'a ai an ang ei en eng o u',
  }.entries)
    for (final ending in entry.value.split(' ')) '${entry.key}$ending',
};

/// Words that really have no tone; anything else without one was left unfinished.
const _toneless = '吗吧呢啊的了着过们得地子嘛呀啦哇哦喽呗么个头';

typedef PinyinReading = ({String? key, String? problem});
typedef _Letter = ({String letter, int tone, bool start});

/// Reads `ānpái`, `ān pái` or `an1pai2` for [hanzi]. Returns the key, or a
/// message saying what to fix. Never guesses when syllables and characters
/// do not add up.
PinyinReading readPinyin(String pinyin, String hanzi) {
  final letters = <_Letter>[];
  final digits = <int, int>{};
  var start = true;
  for (final rune in pinyin.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    if (_toneMarks[char] case final int tone when letters.isNotEmpty) {
      final last = letters.removeLast();
      letters.add((letter: last.letter, tone: tone, start: last.start));
    } else if ((char == '\u0308' || char == ':') &&
        letters.isNotEmpty &&
        letters.last.letter == 'u') {
      final last = letters.removeLast();
      letters.add((letter: 'v', tone: last.tone, start: last.start));
    } else if (_accented[char] case (final letter, final tone)) {
      letters.add((letter: letter, tone: tone, start: start));
      start = false;
    } else if (RegExp('[a-z]').hasMatch(char)) {
      letters.add((letter: char, tone: 0, start: start));
      start = false;
    } else if (RegExp('[0-5]').hasMatch(char) && letters.isNotEmpty) {
      digits[letters.length] = char == '0' ? 5 : int.parse(char);
      start = true;
    } else {
      start = true;
    }
  }
  if (letters.isEmpty) return (key: null, problem: 'Pinyin chưa đúng');

  final characters = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]')
      .allMatches(hanzi)
      .length;
  // T恤 or 卡拉OK: Latin letters have no fixed number of syllables.
  final counted = characters > 0 && !RegExp('[A-Za-z0-9]').hasMatch(hanzi);

  final best = _split(letters, digits, counted ? characters : null, false);
  final parts =
      best ??
      // 玩儿 may be written wánr, one syllable for two characters.
      (counted && hanzi.contains('儿')
          ? _split(letters, digits, characters - 1, true)
          : null);
  if (parts == null) {
    final any = _split(letters, digits, null, true);
    return (
      key: null,
      problem: any == null
          ? 'Pinyin “$pinyin” có âm tiết không đúng'
          : 'Pinyin “$pinyin” có ${any.length} âm tiết, Hán tự có $characters chữ',
    );
  }
  final silent = parts.every((part) => part.tone == 0);
  if (silent && !(characters == 1 && _toneless.contains(hanzi.trim()))) {
    return (key: null, problem: 'Pinyin “$pinyin” chưa có dấu thanh');
  }
  // No word opens with a neutral tone: xiān for 西安 lacks its apostrophe.
  if (parts.length > 1 && parts.first.tone == 0) {
    return (
      key: null,
      problem: 'Pinyin “$pinyin” thiếu dấu thanh ở âm tiết đầu',
    );
  }
  return (
    key: [
      for (final part in parts) '${part.text}${part.tone == 0 ? 5 : part.tone}',
    ].join(),
    problem: null,
  );
}

typedef _Part = ({String text, int tone});

/// Splits into syllables, preferring the ones Pinyin spelling allows: inside a
/// word a syllable starting with a, o or e needs an apostrophe before it.
List<_Part>? _split(
  List<_Letter> letters,
  Map<int, int> digits,
  int? count,
  bool allowR,
) {
  final memo = <(int, int), (int, List<_Part>)?>{};
  (int, List<_Part>)? from(int at, int used) {
    if (at == letters.length) {
      return count == null || count == used ? (0, const []) : null;
    }
    if (count != null && used >= count) return null;
    final cached = (at, count == null ? 0 : used);
    if (memo.containsKey(cached)) return memo[cached];
    (int, List<_Part>)? best;
    var text = '';
    var tone = 0;
    for (var end = at; end < letters.length && end - at < 7; end++) {
      final letter = letters[end];
      if (end > at && letter.start) break;
      if (letter.tone > 0 && tone > 0) break;
      text += letter.letter;
      if (letter.tone > 0) tone = letter.tone;
      final digit = digits[end + 1];
      final plain = RegExp(r'^[jqxy]v').hasMatch(text)
          ? text.replaceFirst('v', 'u')
          : text;
      final known =
          _syllables.contains(plain) ||
          allowR &&
              plain.length > 2 &&
              plain.endsWith('r') &&
              _syllables.contains(plain.substring(0, plain.length - 1));
      if (known) {
        final rest = from(end + 1, used + 1);
        if (rest != null) {
          final penalty = !letters[at].start && 'aoe'.contains(text[0])
              ? 10
              : 0;
          final score = rest.$1 + penalty + 1;
          if (best == null || score < best.$1) {
            best = (score, [(text: plain, tone: digit ?? tone), ...rest.$2]);
          }
        }
      }
      if (digit != null) break;
    }
    return memo[cached] = best;
  }

  return from(0, 0)?.$2;
}

/// `an1pai2` as `ānpái`, for people typing on a keyboard without tone marks.
/// Text that already has marks is returned unchanged.
String accentPinyin(String pinyin) {
  if (!RegExp(r'[A-Za-zÜü:][1-5]').hasMatch(pinyin)) return pinyin;
  return pinyin.replaceAllMapped(RegExp(r'([A-Za-zÜü:]+)([0-5])'), (match) {
    final text = match[1]!
        .replaceAll('u:', 'ü')
        .replaceAll('v', 'ü')
        .replaceAll('V', 'Ü');
    final tone = int.parse(match[2]!);
    if (tone == 0 || tone == 5) return text;
    final lower = text.toLowerCase();
    var at = lower.indexOf(RegExp('[ae]'));
    if (at < 0) at = lower.indexOf('ou');
    if (at < 0) at = lower.lastIndexOf(RegExp('[$_vowels]'));
    if (at < 0) return text;
    final base = lower[at] == 'ü' ? 'v' : lower[at];
    final marked = _accented.entries
        .firstWhere((entry) => entry.value == (base, tone))
        .key;
    return text.replaceRange(
      at,
      at + 1,
      text[at] == lower[at] ? marked : marked.toUpperCase(),
    );
  });
}

const _vietnamese = {
  'a': 'àáạảãâầấậẩẫăằắặẳẵ',
  'e': 'èéẹẻẽêềếệểễ',
  'i': 'ìíịỉĩ',
  'o': 'òóọỏõôồốộổỗơờớợởỡ',
  'u': 'ùúụủũưừứựửữ',
  'y': 'ỳýỵỷỹ',
  'd': 'đ',
};

/// Lower-case Vietnamese without its marks.
String plainLatin(String text) {
  var plain = text;
  for (final entry in _vietnamese.entries) {
    plain = plain.replaceAll(RegExp('[${entry.value}]'), entry.key);
  }
  return plain;
}
