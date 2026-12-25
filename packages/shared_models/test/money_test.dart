import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test('rupee entry preserves every paisa', () {
    expect(paise('620.00'), 62000);
    expect(paise('0.01'), 1);
    expect(paise('3.4'), 340);
    expect(money(12345), '₹123.45');
    for (final invalid in ['1.001', '-1', 'NaN', '1e3', '']) {
      expect(() => paise(invalid), throwsFormatException);
    }
  });
  test('IST crosses UTC calendar boundary', () {
    expect(localTime('2026-01-01T19:00:00Z'), '2026-01-02 00:30');
  });
}
