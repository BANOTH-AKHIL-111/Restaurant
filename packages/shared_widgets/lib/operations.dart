part of 'shared_widgets.dart';

const tableColors = {
  'available': Color(0xff2f794e),
  'pending': Color(0xff947900),
  'ready': Color(0xff216daa),
  'ongoing': Color(0xffa54c12),
  'cleaning': Color(0xffa63239),
  'unavailable': Color(0xff646863),
};
List<Widget> waiterTiles(BuildContext c, RestaurantStore s) {
  final tables = [...s.rows('restaurant_tables')]
    ..sort((a, b) => (a['number'] as int).compareTo(b['number']));
  return [
    actionButton(
      'New takeaway',
      Icons.takeout_dining,
      () => cartPage(c, s, null, null),
    ),
    LayoutBuilder(
      builder: (c, b) => GridView.count(
        crossAxisCount: b.maxWidth > 640 ? 6 : 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.25,
        children: [
          for (final t in tables)
            Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  final o = s
                      .rows('orders')
                      .where(
                        (r) =>
                            r['table_id'] == t['id'] &&
                            ['pending', 'ongoing'].contains(r['status']),
                      )
                      .firstOrNull;
                  if (o != null) {
                    orderPage(c, s, o['id']);
                  } else if (t['status'] == 'available') {
                    cartPage(c, s, t, null);
                  } else {
                    notice(c, 'Table is ${t['status']}');
                  }
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.table_restaurant,
                      color: tableColors[t['status']],
                    ),
                    Text(
                      'Table ${t['number']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      label(t['status']),
                      style: Theme.of(c).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
    titleBlock(c, 'My orders'),
    ...orderTiles(c, s, s.rows('orders')),
  ];
}

String orderPlace(RowData o) => o['table_number'] == null
    ? 'Takeaway #${o['number']}'
    : 'Table ${o['table_number']}';
List<Widget> orderTiles(
  BuildContext c,
  RestaurantStore s,
  Iterable<RowData> orders,
) {
  final list = orders.toList()
    ..sort((a, b) => b['created_at'].compareTo(a['created_at']));
  return [
    if (list.isEmpty) empty('No orders'),
    for (final o in list)
      tile(
        '#${o['number']} · ${orderPlace(o)}',
        '${label(o['status'])} · ${localTime(o['created_at'])}',
        trailing: Text(money(o['total'])),
        onTap: () => orderPage(c, s, o['id']),
      ),
  ];
}

Future<void> cartPage(
  BuildContext c,
  RestaurantStore s,
  RowData? table,
  RowData? order,
) async {
  await Navigator.push(
    c,
    MaterialPageRoute(
      builder: (_) => Cart(store: s, table: table, order: order),
    ),
  );
}

class Cart extends StatefulWidget {
  const Cart({super.key, required this.store, this.table, this.order});
  final RestaurantStore store;
  final RowData? table, order;
  @override
  State<Cart> createState() => _CartState();
}

class _CartState extends State<Cart> {
  final quantities = <String, int>{};
  final notes = <String, String>{};
  String query = '', cat = '';
  bool busy = false;
  @override
  Widget build(BuildContext c) {
    final s = widget.store;
    final menu = s.rows('menu_items').where((i) => i['available'] == true);
    final total = menu.fold<int>(
      0,
      (v, i) => v + (i['price'] as int) * (quantities[i['id']] ?? 0),
    );
    final rows = menu.where(
      (i) =>
          (cat.isEmpty || i['category_id'] == cat) &&
          i['name'].toString().toLowerCase().contains(query.toLowerCase()),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.order != null
              ? 'Additional items'
              : widget.table == null
              ? 'New takeaway'
              : 'Table ${widget.table!['number']}',
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search menu',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (q) => setState(() => query = q),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in [
                    {'id': '', 'name': 'All'},
                    ...s.rows('menu_categories'),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Text(item['name']),
                        selected: cat == item['id'],
                        onSelected: (_) => setState(() => cat = item['id']),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  if (rows.isEmpty) empty('No matching menu items'),
                  for (final item in rows)
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            leading: item['image_url'] == null
                                ? null
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      item['image_url'],
                                      width: 44,
                                      height: 44,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const Icon(Icons.restaurant_menu),
                                    ),
                                  ),
                            title: Text(item['name']),
                            subtitle: Text(money(item['price'])),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Decrease quantity',
                                  onPressed: (quantities[item['id']] ?? 0) > 0
                                      ? () => setState(
                                          () => quantities[item['id']] =
                                              quantities[item['id']]! - 1,
                                        )
                                      : null,
                                  icon: const Icon(Icons.remove),
                                ),
                                Text('${quantities[item['id']] ?? 0}'),
                                IconButton(
                                  tooltip: 'Increase quantity',
                                  onPressed: () => setState(
                                    () => quantities[item['id']] =
                                        (quantities[item['id']] ?? 0) + 1,
                                  ),
                                  icon: const Icon(Icons.add),
                                ),
                              ],
                            ),
                          ),
                          if ((quantities[item['id']] ?? 0) > 0)
                            TextFormField(
                              key: ValueKey(item['id']),
                              initialValue: notes[item['id']],
                              decoration: const InputDecoration(
                                hintText: 'Preparation instructions',
                              ),
                              onChanged: (v) => notes[item['id']] = v,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton.icon(
                onPressed: busy || quantities.values.every((i) => i == 0)
                    ? null
                    : () async {
                        if (!await confirm(
                          c,
                          'Send to kitchen?',
                          'Selected items total ${money(total)} before tax and discounts.',
                        ))
                          return;
                        setState(() => busy = true);
                        try {
                          final result = await s.act(
                            widget.order == null ? 'order' : 'add',
                            {
                              if (widget.order != null) ...{
                                'order_id': widget.order!['id'],
                                'version': widget.order!['version'],
                              } else ...{
                                'kind': widget.table == null
                                    ? 'takeaway'
                                    : 'dine-in',
                                'table_id': widget.table?['id'],
                              },
                              'lines': [
                                for (final item in menu)
                                  if ((quantities[item['id']] ?? 0) > 0)
                                    {
                                      'id': item['id'],
                                      'price': item['price'],
                                      'quantity': quantities[item['id']],
                                      'instructions': notes[item['id']] ?? '',
                                    },
                              ],
                            },
                          );
                          if (c.mounted) {
                            notice(c, result);
                            Navigator.pop(c);
                          }
                        } catch (e) {
                          if (c.mounted) notice(c, describe(e));
                        } finally {
                          if (mounted) setState(() => busy = false);
                        }
                      },
                icon: const Icon(Icons.send),
                label: Text('Send items · ${money(total)}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> orderPage(
  BuildContext c,
  RestaurantStore s,
  String id,
) => openPage(c, 'Order details', s, (ctx) {
  final o = s.rows('orders').where((r) => r['id'] == id).firstOrNull;
  if (o == null) return empty('Order unavailable');
  final active = ['pending', 'ongoing'].contains(o['status']),
      mine = o['waiter_id'] == s.user && s.role == 'waiter';
  final tickets = s.rows('kitchen_tickets').where((r) => r['order_id'] == id);
  final canPay =
      o['status'] == 'ongoing' &&
      tickets.isNotEmpty &&
      tickets.every((ticket) => ticket['served'] == true);
  return ListView(
    padding: const EdgeInsets.all(16),
    children: [
      titleBlock(
        ctx,
        'Order #${o['number']}',
        '${orderPlace(o)} · ${label(o['status'])} · ${o['waiter_name']}',
      ),
      for (final l in s.rows('order_items').where((r) => r['order_id'] == id))
        tile(
          '${l['quantity']} × ${l['name']}',
          l['instructions'],
          trailing: Text(money(l['quantity'] * l['price'])),
        ),
      tile(
        'Payable',
        'Subtotal ${money(o['subtotal'])} · GST ${money(o['gst'])} · Discount ${money(o['discount'])}',
        trailing: Text(money(o['total'])),
      ),
      for (final k in tickets)
        tile(
          'Kitchen · ${label(k['status'])}',
          k['served'] ? 'Served' : localTime(k['created_at']),
          trailing: mine && active && k['status'] == 'ready' && !k['served']
              ? TextButton(
                  onPressed: () => run(
                    ctx,
                    () =>
                        s.act('serve', {'order_id': id, 'ticket_id': k['id']}),
                  ),
                  child: const Text('Serve'),
                )
              : null,
        ),
      if (s.management &&
          active &&
          s
              .rows('profiles')
              .any((p) => p['id'] == o['waiter_id'] && p['active'] == false))
        actionButton(
          'Assign active waiter',
          Icons.person_add,
          () => run(ctx, () async {
            final choices = {
              for (final p in s.rows('profiles'))
                if (p['role'] == 'waiter' &&
                    p['active'] == true &&
                    p['reset_required'] == false)
                  p['id'].toString(): p['name'].toString(),
            };
            if (choices.isEmpty)
              throw StateError('An active waiter is required');
            final choice = await fields(ctx, 'Assign this order', [
              Field('id', 'Waiter', options: choices),
            ]);
            if (choice != null) {
              await api.rpc(
                'assign_open_order',
                params: {
                  'target': id,
                  'replacement': choice['id'],
                  'expected_version': o['version'],
                },
              );
              await s.refresh();
            }
          }),
        ),
      if (mine && active) ...[
        actionButton('Add items', Icons.add, () => cartPage(ctx, s, null, o)),
        if (canPay)
          actionButton(
            'Collect payment',
            Icons.payments,
            () => run(ctx, () async {
              final f = await fields(ctx, 'Collect ${money(o['total'])}', [
                const Field(
                  'cash',
                  'Cash tendered (₹)',
                  value: '0',
                  numeric: true,
                ),
                const Field(
                  'online',
                  'Online received (₹)',
                  value: '0',
                  numeric: true,
                ),
              ], submit: 'Review');
              if (f == null || !ctx.mounted) return null;
              final cash = paise(f['cash']!),
                  online = paise(f['online']!),
                  change = cash + online - (o['total'] as int);
              if (change < 0 || online > o['total'])
                throw StateError(
                  'Payment must cover the bill. Only cash can include change.',
                );
              if (await confirm(
                ctx,
                'Record payment?',
                'Cash ${money(cash)} · Online ${money(online)} · Return ${money(change)} change.',
              ))
                return await s.act('pay', {
                  'order_id': id,
                  'version': o['version'],
                  'cash': cash,
                  'online': online,
                });
            }),
          ),
        if (!canPay)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Serve all kitchen tickets before collecting payment.'),
          ),
        actionButton(
          'Cancel unpaid order',
          Icons.cancel_outlined,
          () => run(ctx, () async {
            final f = await fields(ctx, 'Cancel this order?', [
              const Field('reason', 'Cancellation reason', optional: true),
            ], submit: 'Cancel order');
            if (f != null)
              return await s.act('cancel', {
                'order_id': id,
                'version': o['version'],
                ...f,
              });
          }),
        ),
      ],
    ],
  );
});
List<Widget> kitchen(BuildContext c, RestaurantStore s) {
  final list = [...s.rows('kitchen_tickets')]
    ..sort((a, b) => a['created_at'].compareTo(b['created_at']));
  Widget ticket(RowData k) {
    final o = s
        .rows('orders')
        .where((o) => o['id'] == k['order_id'])
        .firstOrNull;
    if (o == null) return const SizedBox.shrink();
    final ids = s
        .rows('kitchen_ticket_items')
        .where((t) => t['ticket_id'] == k['id'])
        .map((t) => t['line_id'])
        .toSet();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '#${o['number']} · ${orderPlace(o)}',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            Text(
              '${o['waiter_name']} · ${localTime(k['created_at'])} · ${DateTime.now().difference(DateTime.parse(k['created_at'])).inMinutes} min',
            ),
            const Divider(),
            for (final i
                in s.rows('order_items').where((i) => ids.contains(i['id'])))
              Text(
                '${i['quantity']} × ${i['name']}${i['instructions'] == '' ? '' : ' · ${i['instructions']}'}',
                style: Theme.of(c).textTheme.titleMedium,
              ),
            Text(label(k['status'])),
            if (['pending', 'preparing'].contains(k['status']))
              actionButton(
                k['status'] == 'pending' ? 'Start preparation' : 'Mark ready',
                Icons.restaurant,
                () => run(
                  c,
                  () => s.act(k['status'] == 'pending' ? 'start' : 'ready', {
                    'order_id': o['id'],
                    'ticket_id': k['id'],
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }

  final active = list.where(
    (k) => ['pending', 'preparing'].contains(k['status']),
  );
  return [
    if (active.isEmpty) empty('No tickets waiting'),
    ...active.map(ticket),
    ExpansionTile(
      key: const PageStorageKey('preparation-history'),
      title: const Text('Preparation history'),
      children: list
          .where((k) => !active.contains(k))
          .toList()
          .reversed
          .map(ticket)
          .toList(),
    ),
  ];
}

List<Widget> cleaning(BuildContext c, RestaurantStore s) {
  final tasks = [...s.rows('table_cleaning_tasks')]
    ..sort((a, b) => a['created_at'].compareTo(b['created_at']));
  Widget task(RowData t) {
    final table = s
        .rows('restaurant_tables')
        .where((r) => r['id'] == t['table_id'])
        .firstOrNull;
    return tile(
      'Table ${table?['number'] ?? '—'}',
      '${label(t['status'])} · ${localTime(t['created_at'])} · ${DateTime.parse(t['finished_at'] ?? DateTime.now().toIso8601String()).difference(DateTime.parse(t['created_at'])).inMinutes} min',
      trailing: t['status'] == 'done'
          ? null
          : TextButton(
              onPressed: () => run(
                c,
                () => s.act(
                  t['status'] == 'waiting' ? 'clean_start' : 'clean_done',
                  {'id': t['id']},
                ),
              ),
              child: Text(t['status'] == 'waiting' ? 'Start' : 'Mark clean'),
            ),
    );
  }

  return [
    if (tasks.every((t) => t['status'] == 'done'))
      empty('No tables waiting for cleaning'),
    ...tasks.where((t) => t['status'] != 'done').map(task),
    ExpansionTile(
      key: const PageStorageKey('completed-cleaning'),
      title: const Text('Completed cleaning'),
      children: tasks.where((t) => t['status'] == 'done').map(task).toList(),
    ),
  ];
}
