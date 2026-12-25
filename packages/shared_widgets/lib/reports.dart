part of 'shared_widgets.dart';

class Reports extends StatefulWidget {
  const Reports({super.key, required this.store});
  final RestaurantStore store;
  @override
  State<Reports> createState() => _ReportsState();
}

class _ReportsState extends State<Reports> {
  String period = 'Today';
  DateTimeRange? custom;
  @override
  Widget build(BuildContext c) {
    final s = widget.store;
    final now = kolkata(DateTime.now().toIso8601String());
    final day = DateTime.utc(now.year, now.month, now.day);
    final length =
        {'Last 7 days': 7, 'Last 30 days': 30, 'Last 90 days': 90}[period] ?? 1;
    final last = period == 'Custom' && custom != null
        ? DateTime.utc(custom!.end.year, custom!.end.month, custom!.end.day)
        : day.subtract(Duration(days: period == 'Yesterday' ? 1 : 0));
    final first = period == 'Custom' && custom != null
        ? DateTime.utc(
            custom!.start.year,
            custom!.start.month,
            custom!.start.day,
          )
        : last.subtract(Duration(days: length - 1));
    final end = last.add(const Duration(days: 1));
    final previous = first.subtract(end.difference(first));
    bool within(dynamic iso, DateTime from, DateTime to) {
      if (iso == null) return false;
      final t = kolkata(iso);
      return !t.isBefore(from) && t.isBefore(to);
    }

    final orders = s
        .rows('orders')
        .where((r) => within(r['created_at'], first, end))
        .toList();
    final paid = s
            .rows('payments')
            .where((r) => within(r['created_at'], first, end))
            .toList(),
        ids = paid.map((r) => r['id']).toSet(),
        soldOrders = paid.map((r) => r['order_id']).toSet();
    final splits = s
        .rows('payment_splits')
        .where((r) => ids.contains(r['payment_id']));
    final revenue = sum(paid, 'received'),
        prior = sum(
          s
              .rows('payments')
              .where((r) => within(r['created_at'], previous, first)),
          'received',
        );
    final statuses = <String, int>{
      for (final key in ['pending', 'ongoing', 'completed', 'cancelled'])
        key: orders.where((r) => r['status'] == key).length,
    };
    final methods = {
      for (final k in ['cash', 'online'])
        k: sum(splits.where((r) => r['method'] == k), 'amount'),
    };
    final items = {
      for (final i in s.rows('menu_items')) i['name'].toString(): 0,
    };
    final category = <String, int>{},
        hours = <String, int>{},
        staff = <String, int>{},
        reasons = <String, int>{};
    for (final l
        in s
            .rows('order_items')
            .where((r) => soldOrders.contains(r['order_id']))) {
      final name = l['name'] as String, cat = l['category'] as String;
      items[name] = (items[name] ?? 0) + (l['quantity'] as int);
      category[cat] =
          (category[cat] ?? 0) + (l['quantity'] as int) * (l['price'] as int);
    }
    for (final o in orders) {
      final h =
          '${kolkata(o['created_at']).hour.toString().padLeft(2, '0')}:00';
      hours[h] = (hours[h] ?? 0) + 1;
      final n = o['waiter_name'] as String;
      staff[n] = (staff[n] ?? 0) + 1;
      if (o['status'] == 'cancelled') {
        final reason = o['reason']?.toString() ?? '';
        reasons[reason.isEmpty ? 'Unspecified' : reason] =
            (reasons[reason.isEmpty ? 'Unspecified' : reason] ?? 0) + 1;
      }
    }
    List<MapEntry<String, int>> rank(Map<String, int> m, {bool asc = false}) =>
        m.entries.toList()..sort(
          (a, b) =>
              asc ? a.value.compareTo(b.value) : b.value.compareTo(a.value),
        );
    final days = [
      for (var d = first; d.isBefore(end); d = d.add(const Duration(days: 1)))
        d.toIso8601String().substring(0, 10),
    ];
    final salesByDay = {for (final d in days) d: 0},
        ordersByDay = {for (final d in days) d: 0};
    for (final p in paid) {
      final d = localTime(p['created_at']).substring(0, 10);
      salesByDay[d] = salesByDay[d]! + (p['received'] as int);
    }
    for (final o in orders) {
      final d = localTime(o['created_at']).substring(0, 10);
      ordersByDay[d] = ordersByDay[d]! + 1;
    }
    final tableMinutes = <String, int>{};
    for (final o
        in s
            .rows('orders')
            .where(
              (r) => r['table_number'] != null && r['status'] != 'cancelled',
            )) {
      final from = kolkata(o['created_at']),
          to = o['closed_at'] == null ? now : kolkata(o['closed_at']);
      final minutes = (to.isBefore(end) ? to : end)
          .difference(from.isAfter(first) ? from : first)
          .inMinutes;
      if (minutes > 0) {
        final key = 'Table ${o['table_number']}';
        tableMinutes[key] = (tableMinutes[key] ?? 0) + minutes;
      }
    }
    final groups = <String, Map<String, String>>{
      'Sales': {
        'Revenue': money(revenue),
        'Previous period': money(prior),
        'Average order value': money(
          paid.isEmpty ? 0 : (revenue + paid.length ~/ 2) ~/ paid.length,
        ),
      },
      'Payments': methods.map((k, v) => MapEntry(label(k), money(v))),
      'Order status': statuses.map((k, v) => MapEntry(label(k), '$v')),
      'Top selling items': {
        for (final x in rank(items).where((x) => x.value > 0).take(10))
          x.key: '${x.value}',
      },
      'Least selling items': {
        for (final x in rank(items, asc: true).take(10)) x.key: '${x.value}',
      },
      'Category sales before tax and discounts': {
        for (final x in rank(category)) x.key: money(x.value),
      },
      'Peak hours (IST)': {
        for (final x in rank(hours)) x.key: '${x.value} orders',
      },
      'Employee orders': {for (final x in rank(staff)) x.key: '${x.value}'},
      'Cancellation reasons': {
        for (final x in rank(reasons)) x.key: '${x.value}',
      },
      'Table utilization': {
        for (final x in rank(tableMinutes))
          x.key: '${x.value} occupied minutes',
      },
    };
    final lines = [
      ['Section', 'Metric', 'Value'],
      for (final g in groups.entries)
        for (final e in g.value.entries) [g.key, e.key, e.value],
      for (final d in days) ...[
        ['Daily revenue', d, money(salesByDay[d]!)],
        ['Daily orders', d, '${ordersByDay[d]}'],
      ],
    ];
    Future<void> export(bool pdf) async {
      final body = pdf
          ? await document(
              'Sales · ${days.first} to ${days.last}',
              lines.skip(1).map((l) => l.join('  ·  ')).toList(),
            )
          : Uint8List.fromList(
              utf8.encode(
                lines
                    .map(
                      (l) => l
                          .map((x) => '"${x.replaceAll('"', '""')}"')
                          .join(','),
                    )
                    .join('\r\n'),
              ),
            );
      await FilePicker.platform.saveFile(
        fileName: 'Sales-${days.first}-${days.last}.${pdf ? 'pdf' : 'csv'}',
        bytes: body,
      );
    }

    final colors = [Colors.teal, Colors.orange, Colors.blue, Colors.red];
    Widget pie(Map<String, int> values) {
      final entries = values.entries.where((e) => e.value > 0).toList();
      if (entries.isEmpty) return empty('No data in this period');
      return Column(
        children: [
          SizedBox(
            height: 120,
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 25,
                sections: [
                  for (int i = 0; i < entries.length; i++)
                    PieChartSectionData(
                      value: entries[i].value.toDouble(),
                      color: colors[i % 4],
                      radius: 28,
                      showTitle: false,
                    ),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 12,
            children: [
              for (int i = 0; i < entries.length; i++)
                Text(
                  '● ${label(entries[i].key)}',
                  style: TextStyle(color: colors[i % 4]),
                ),
            ],
          ),
        ],
      );
    }

    final axes = FlTitlesData(show: false);
    final bars = ordersByDay.values.toList(),
        sales = salesByDay.values.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: period,
          items: [
            for (final p in [
              'Today',
              'Yesterday',
              'Last 7 days',
              'Last 30 days',
              'Last 90 days',
              'Custom',
            ])
              DropdownMenuItem(value: p, child: Text(p)),
          ],
          onChanged: (p) async {
            if (p == 'Custom') {
              final r = await showDateRangePicker(
                context: c,
                firstDate: DateTime(2000),
                lastDate: DateTime(now.year, now.month, now.day),
              );
              if (r == null) return;
              custom = r;
            }
            setState(() => period = p!);
          },
        ),
        Text('${days.first} to ${days.last} · IST'),
        Wrap(
          children: [
            actionButton(
              'PDF report',
              Icons.picture_as_pdf,
              () => run(c, () => export(true)),
            ),
            actionButton(
              'CSV report',
              Icons.download,
              () => run(c, () => export(false)),
            ),
          ],
        ),
        titleBlock(c, 'Daily revenue', money(revenue)),
        SizedBox(
          height: 140,
          child: LineChart(
            LineChartData(
              minY: 0,
              maxY: math.max(1, sales.reduce(math.max) / 100 * 1.1),
              titlesData: axes,
              borderData: FlBorderData(show: false),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    for (int i = 0; i < sales.length; i++)
                      FlSpot(i.toDouble(), sales[i] / 100),
                  ],
                  color: Colors.teal,
                  barWidth: 3,
                ),
              ],
            ),
          ),
        ),
        titleBlock(c, 'Daily orders', '${orders.length} orders'),
        SizedBox(
          height: 110,
          child: BarChart(
            BarChartData(
              minY: 0,
              maxY: math.max(1, bars.reduce(math.max) * 1.1),
              titlesData: axes,
              borderData: FlBorderData(show: false),
              barGroups: [
                for (int i = 0; i < bars.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: bars[i].toDouble(),
                        color: Colors.orange,
                        width: math.max(2, math.min(20, 200 / bars.length)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        titleBlock(c, 'Order status'),
        pie(statuses),
        titleBlock(c, 'Payment methods'),
        pie(methods),
        for (final g in groups.entries)
          ExpansionTile(
            key: PageStorageKey('report-${g.key}'),
            title: Text(g.key),
            children: [
              if (g.value.isEmpty) empty('No records'),
              for (final e in g.value.entries)
                ListTile(title: Text(e.key), trailing: Text(e.value)),
            ],
          ),
      ],
    );
  }
}
