typedef RowData = Map<String, dynamic>;
typedef Rows = List<RowData>;
String money(int paise) =>
    '₹${paise ~/ 100}${paise % 100 == 0 ? '' : '.${(paise % 100).toString().padLeft(2, '0')}'}';
int paise(String value) {
  final match = RegExp(
    r'^(\d{1,10})(?:\.(\d{1,2}))?$',
  ).firstMatch(value.trim());
  if (match == null)
    throw const FormatException(
      'Enter a positive amount with up to two decimals',
    );
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
}

DateTime kolkata(String iso) =>
    DateTime.parse(iso).toUtc().add(const Duration(hours: 5, minutes: 30));
String localTime(dynamic value) => value == null
    ? '—'
    : kolkata(
        value.toString(),
      ).toIso8601String().substring(0, 16).replaceFirst('T', ' ');
String label(String value) => value
    .split('_')
    .map((s) => s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1))
    .join(' ');
