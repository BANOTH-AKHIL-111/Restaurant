import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_widgets/shared_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'renders the permanent split-payment bill at both printer widths',
    () async {
      final bill = {
        'number': 7,
        'created_at': '2026-01-01T15:30:00Z',
        'snapshot': {
          'restaurant': 'My Restaurant',
          'order': {
            'number': 5,
            'table_number': 5,
            'waiter_name': 'Test waiter',
            'subtotal': 62000,
            'discount': 0,
            'gst': 0,
            'total': 62000,
            'terms': {
              'address': 'Test address',
              'contact': 'Test contact',
              'gstin': '',
              'gst_bps': 0,
              'inclusive': false,
            },
          },
          'items': [
            {'name': 'Chicken Curry', 'price': 30000, 'quantity': 1},
            {'name': 'Butter Naan', 'price': 5000, 'quantity': 2},
            {'name': 'Chicken 65', 'price': 22000, 'quantity': 1},
          ],
          'payment': {'change': 0},
          'splits': [
            {'method': 'cash', 'amount': 30000},
            {'method': 'online', 'amount': 32000},
          ],
        },
      };
      final lines = receiptLines(bill);
      expect(
        lines,
        containsAll([
          'Bill #7   Order #5',
          'Table 5',
          '2026-01-01 21:00 IST',
          '2 x Rs 50 = Rs 100',
          'Total: Rs 620',
          'Cash: Rs 300',
          'Online: Rs 320',
          'Paid in full',
        ]),
      );
      for (final width in [58, 80]) {
        final bytes = await document('Restaurant bill', lines, width: width);
        expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
        expect(bytes.length, greaterThan(1000));
      }
    },
  );
}
