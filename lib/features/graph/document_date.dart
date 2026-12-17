// The day a document is about, for "By date", as the web client's lib/documents/document-date.ts: a
// letter's date, a receipt's, a payslip's month. The case timeline's date wins; else the latest date
// the document mentions that isn't after it was uploaded; else a date in its file name; else null
// (the caller falls back to the upload day).

const _months = {
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, //
  'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7,
  'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9, 'oct': 10,
  'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
};
const _monthWord =
    r'\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b';
final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String _two(int n) => n.toString().padLeft(2, '0');

/// A calendar day as YYYY-MM-DD.
String isoDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${_two(day.month)}-${_two(day.day)}';

String? _day(int year, int month, int date) {
  if (year < 1900 || year > 2200 || month < 1 || month > 12) return null;
  if (date < 1 || date > 31) return null;
  final at = DateTime.utc(year, month, date);
  // 31 February and the like.
  if (at.month != month) return null;
  return isoDay(at);
}

int? _monthOf(String word) {
  final w = word.toLowerCase();
  return _months[w] ?? _months[w.length > 3 ? w.substring(0, 3) : w];
}

/// A day in written text, as YYYY-MM-DD: "20 March 2026", "March 20, 2026", "2026-03-20",
/// "20/03/2026" (only when the day is over 12), or a month alone ("March 2026", the 1st). Null when
/// there's no clear day.
String? parseDay(String text) {
  final s = text.trim();
  var m = RegExp(r'(\d{4})[-./](\d{1,2})[-./](\d{1,2})').firstMatch(s);
  if (m != null) {
    return _day(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(
    '(\\d{1,2})(?:st|nd|rd|th)?(?:\\s+of)?[\\s\\-]+$_monthWord\\.?,?[\\s\\-]+(\\d{4})',
    caseSensitive: false,
  ).firstMatch(s);
  if (m != null) {
    final month = _monthOf(m[2]!);
    return month == null
        ? null
        : _day(int.parse(m[3]!), month, int.parse(m[1]!));
  }
  m = RegExp(
    '$_monthWord\\.?[\\s\\-]+(\\d{1,2})(?:st|nd|rd|th)?,?[\\s\\-]+(\\d{4})',
    caseSensitive: false,
  ).firstMatch(s);
  if (m != null) {
    final month = _monthOf(m[1]!);
    return month == null
        ? null
        : _day(int.parse(m[3]!), month, int.parse(m[2]!));
  }
  m = RegExp(r'(\d{1,2})[/.](\d{1,2})[/.](\d{4})').firstMatch(s);
  if (m != null) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    final year = int.parse(m[3]!);
    if (a > 12 && b <= 12) return _day(year, b, a);
    if (b > 12 && a <= 12) return _day(year, a, b);
    return null;
  }
  m = RegExp(
    '$_monthWord\\.?[\\s\\-]+(\\d{4})',
    caseSensitive: false,
  ).firstMatch(s);
  if (m != null) {
    final month = _monthOf(m[1]!);
    return month == null ? null : _day(int.parse(m[2]!), month, 1);
  }
  return null;
}

/// A day in a file name: "rent-receipt-03-may-2025.pdf", "payslip_2025-04.pdf", "scan 20250312.jpg".
String? dayInFileName(String name) {
  final base = name
      .replaceFirst(RegExp(r'\.[a-z0-9]{1,5}$', caseSensitive: false), '')
      .replaceAll('_', '-');
  final iso = parseDay(base);
  if (iso != null) return iso;
  final compact = RegExp(
    r'(?:^|\D)(\d{4})(\d{2})(\d{2})(?:\D|$)',
  ).firstMatch(base);
  if (compact != null) {
    final found = _day(
      int.parse(compact[1]!),
      int.parse(compact[2]!),
      int.parse(compact[3]!),
    );
    if (found != null) return found;
  }
  final written = parseDay(base.replaceAll('-', ' '));
  if (written != null) return written;
  final yearMonth = RegExp(r'(?:^|\D)(\d{4})-(\d{2})(?:\D|$)').firstMatch(base);
  return yearMonth == null
      ? null
      : _day(int.parse(yearMonth[1]!), int.parse(yearMonth[2]!), 1);
}

/// The day a document is about, or null when nothing names one (the caller uses its upload day).
String? documentDay({
  required String name,
  required String? uploadedDay,
  String? documentDate,
  Iterable<({String type, String name})> entities = const [],
}) {
  if (documentDate != null && _isoDay.hasMatch(documentDate)) {
    return documentDate;
  }
  final mentioned = [
    for (final e in entities)
      if (e.type == 'DATE')
        if (parseDay(e.name) case final d?)
          if (uploadedDay == null || d.compareTo(uploadedDay) <= 0) d,
  ]..sort();
  if (mentioned.isNotEmpty) return mentioned.last;
  final named = dayInFileName(name);
  return named != null &&
          (uploadedDay == null || named.compareTo(uploadedDay) <= 0)
      ? named
      : null;
}
