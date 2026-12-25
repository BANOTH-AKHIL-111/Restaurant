part of 'shared_widgets.dart';

const binary = {'yes': 'Yes', 'no': 'No'};
List<Widget> managementLinks(BuildContext c, RestaurantStore s) {
  Widget link(
    String name,
    IconData icon,
    List<Widget> Function(BuildContext) contents,
  ) => tile(
    name,
    '',
    icon: icon,
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openPage(
      c,
      name,
      s,
      (ctx) =>
          ListView(padding: const EdgeInsets.all(16), children: contents(ctx)),
    ),
  );
  return [
    titleBlock(c, 'Management'),
    link(
      'Live orders',
      Icons.restaurant,
      (ctx) => orderTiles(
        ctx,
        s,
        s
            .rows('orders')
            .where((r) => ['pending', 'ongoing'].contains(r['status'])),
      ),
    ),
    link(
      'Order history',
      Icons.history,
      (ctx) => orderTiles(
        ctx,
        s,
        s
            .rows('orders')
            .where((r) => ['cancelled', 'completed'].contains(r['status'])),
      ),
    ),
    link('Menu', Icons.menu_book, (ctx) => menuAdmin(ctx, s)),
    link('Tables', Icons.table_restaurant, (ctx) => tableAdmin(ctx, s)),
    link('Team', Icons.groups, (ctx) => team(ctx, s)),
    link(
      'Payments and bills',
      Icons.receipt_long,
      (ctx) => [
        BillingList(store: s),
        ...s
            .rows('payments')
            .map(
              (p) => tile(
                'Payment · ${money(p['received'])}',
                localTime(p['created_at']),
                trailing: Text(
                  s
                      .rows('payment_splits')
                      .where((r) => r['payment_id'] == p['id'])
                      .map((r) => '${label(r['method'])} ${money(r['amount'])}')
                      .join('\n'),
                ),
              ),
            ),
      ],
    ),
    link('Sales analytics', Icons.insights, (ctx) => [Reports(store: s)]),
    link('Cleaning', Icons.cleaning_services, (ctx) => cleaning(ctx, s)),
    if (s.role == 'owner')
      link('Activity logs', Icons.history_edu, (ctx) {
        final logs = [...s.rows('activity_logs')]
          ..sort((a, b) => b['created_at'].compareTo(a['created_at']));
        return [
          if (logs.isEmpty) empty('No management activity'),
          for (final l in logs)
            ExpansionTile(
              key: PageStorageKey('activity-${l['id']}'),
              title: Text(l['action']),
              subtitle: Text(
                '${l['actor_role']} · ${localTime(l['created_at'])}',
              ),
              children: [
                SelectableText(
                  'Previous: ${l['previous']}\nNew: ${l['current_value']}',
                ),
              ],
            ),
        ];
      }),
    link('Restaurant settings', Icons.settings, (ctx) => settings(ctx, s)),
  ];
}

List<Widget> menuAdmin(BuildContext c, RestaurantStore s) {
  final cats = s.rows('menu_categories'), items = s.rows('menu_items');
  final options = {
    for (final x in cats) x['id'].toString(): x['name'].toString(),
  };
  Future<void> category([RowData? r]) async {
    final v = await fields(c, r == null ? 'Add category' : 'Edit category', [
      Field('name', 'Category name', value: r?['name'] ?? ''),
    ]);
    if (v != null)
      await s.manage('menu_categories', {
        ...v,
        if (r != null) ...{'id': r['id'], 'previous': r},
      });
  }

  Future<void> item([RowData? r]) async {
    final v = await fields(c, r == null ? 'Add menu item' : 'Edit menu item', [
      Field('name', 'Item name', value: r?['name'] ?? ''),
      Field(
        'category_id',
        'Category',
        options: options,
        value: r?['category_id'] ?? options.keys.firstOrNull ?? '',
      ),
      Field(
        'price',
        'Price (₹)',
        value: r == null ? '' : money(r['price']).substring(1),
        numeric: true,
      ),
      Field(
        'available',
        'Available to order',
        value: r?['available'] == false ? 'no' : 'yes',
        options: binary,
      ),
    ]);
    if (v != null)
      await s.manage('menu_items', {
        ...v,
        'available': v['available'] == 'yes',
        'price': paise(v['price']!),
        'image_url': r?['image_url'],
        if (r != null) ...{'id': r['id'], 'previous': r},
      });
  }

  return [
    Wrap(
      children: [
        actionButton('Category', Icons.add, () => run(c, () => category())),
        actionButton('Menu item', Icons.add, () => run(c, () => item())),
      ],
    ),
    for (final cat in cats)
      ExpansionTile(
        key: PageStorageKey('category-${cat['id']}'),
        title: Text(cat['name']),
        initiallyExpanded: cats.length == 1,
        children: [
          TextButton(
            onPressed: () => run(c, () => category(cat)),
            child: const Text('Edit category'),
          ),
          for (final i in items.where((r) => r['category_id'] == cat['id']))
            tile(
              i['name'],
              '${money(i['price'])} · ${i['available'] ? 'Available' : 'Out of stock'}',
              onTap: () => run(c, () => item(i)),
              trailing: IconButton(
                tooltip: 'Upload food photo',
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: () => run(c, () async {
                  final f = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                  );
                  if (f?.files.single.path == null) return;
                  final url = await uploadMenuImage(
                    s.profile!['branch_id'],
                    File(f!.files.single.path!),
                  );
                  await s.manage('menu_items', {
                    ...i,
                    'previous': i,
                    'image_url': url,
                  });
                }),
              ),
            ),
        ],
      ),
  ];
}

List<Widget> tableAdmin(BuildContext c, RestaurantStore s) {
  final list = [...s.rows('restaurant_tables')]
    ..sort((a, b) => a['number'].compareTo(b['number']));
  return [
    actionButton(
      'Add tables',
      Icons.add,
      () => run(c, () async {
        final v = await fields(c, 'Add one or more tables', [
          Field(
            'number',
            'Starting table number',
            value: '${list.isEmpty ? 1 : list.last['number'] + 1}',
            numeric: true,
          ),
          const Field('count', 'Number of tables', value: '1', numeric: true),
          const Field('seats', 'Seats per table', value: '4', numeric: true),
        ]);
        if (v != null) await s.manage('add_tables', v);
      }),
    ),
    for (final t in list)
      tile(
        'Table ${t['number']}',
        '${t['seats']} seats · ${label(t['status'])}',
        icon: Icons.table_restaurant,
        trailing: IconButton(
          tooltip: 'Remove table',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: () => run(c, () async {
            if (await confirm(
              c,
              'Remove table?',
              'Table ${t['number']} will leave the floor plan. Historical orders keep their table number.',
            )) {
              await api.rpc(
                'retire_table',
                params: {'table_id': t['id'], 'expected_number': t['number']},
              );
              await s.refresh();
            }
          }),
        ),
        onTap: () => run(c, () async {
          final v = await fields(c, 'Edit table', [
            Field(
              'number',
              'Table number',
              value: '${t['number']}',
              numeric: true,
            ),
            Field('seats', 'Seats', value: '${t['seats']}', numeric: true),
            Field(
              'available',
              'Enable table',
              value: t['status'] == 'unavailable' ? 'no' : 'yes',
              options: binary,
            ),
          ]);
          if (v != null)
            await s.manage('restaurant_tables', {
              'id': t['id'],
              'previous': t,
              ...v,
              'available': v['available'] == 'yes',
            });
        }),
      ),
  ];
}

List<Widget> team(BuildContext c, RestaurantStore s) {
  final jobs = {
    for (final j in [
      'waiter',
      'chef',
      'cashier',
      'cleaner',
      'other',
      if (s.role == 'owner') 'manager',
    ])
      j: label(j),
  };
  Future<void> edit([RowData? e]) async {
    final p = s
        .rows('profiles')
        .where((r) => r['id'] == e?['profile_id'])
        .firstOrNull;
    final v = await fields(
      c,
      e == null ? 'New team member' : 'Edit team member',
      [
        Field('name', 'Full name', value: p?['name'] ?? ''),
        if (e == null) ...[
          const Field('phone', 'Mobile (+country code)'),
          const Field(
            'password',
            'Temporary password (10+ characters)',
            secret: true,
          ),
        ],
        Field(
          'role',
          'Access role',
          options: jobs,
          value: p?['role'] ?? 'other',
        ),
        Field('designation', 'Designation', value: e?['designation'] ?? ''),
        Field(
          'joining_date',
          'Joining date (YYYY-MM-DD)',
          value:
              e?['joining_date'] ??
              localTime(DateTime.now().toIso8601String()).substring(0, 10),
        ),
        Field(
          'active',
          'Active account',
          options: binary,
          value: p?['active'] == false ? 'no' : 'yes',
        ),
      ],
    );
    if (v == null) return;
    final data = {...v, 'active': v['active'] == 'yes'};
    if (e == null) {
      final result = await account({'action': 'invite', ...data});
      await s.refresh();
      if (c.mounted)
        await showDialog(
          context: c,
          builder: (ctx) => AlertDialog(
            title: const Text('Assigned login ID'),
            content: SelectableText(result['login_id']),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
    } else {
      await s.manage('employees', {'id': e['id'], 'previous': e, ...data});
    }
  }

  return [
    actionButton(
      'Add team member',
      Icons.person_add,
      () => run(c, () => edit()),
    ),
    for (final e in s.rows('employees'))
      Builder(
        builder: (ctx) {
          final p = s
              .rows('profiles')
              .where((p) => p['id'] == e['profile_id'])
              .firstOrNull;
          return tile(
            p?['name'] ?? e['login_id'],
            '${e['login_id']} · ${e['designation']} · ${p?['active'] == true ? 'Active' : 'Inactive'}',
            icon: Icons.person_outline,
            onTap: s.role == 'manager' && p?['role'] == 'manager'
                ? null
                : () => run(ctx, () => edit(e)),
          );
        },
      ),
  ];
}

List<Widget> settings(BuildContext c, RestaurantStore s) {
  final r = s.rows('restaurant_settings').firstOrNull;
  if (r == null) return [empty('Settings unavailable')];
  return [
    if (s.role == 'owner')
      tile(
        s.restaurantName,
        'Restaurant name',
        trailing: const Icon(Icons.edit),
        onTap: () => run(c, () async {
          final v = await fields(c, 'Rename restaurant', [
            Field('name', 'Restaurant name', value: s.restaurantName),
          ]);
          if (v != null) await s.manage('restaurant', v);
        }),
      ),
    tile(
      'Address and billing',
      '${r['address']}\nGST ${r['gst_bps'] / 100}% · Discount ${r['discount_bps'] / 100}% + ${money(r['fixed_discount'])}',
      trailing: const Icon(Icons.edit),
      onTap: () => run(c, () async {
        final v = await fields(c, 'Billing settings', [
          for (final k in ['address', 'contact', 'gstin'])
            Field(
              k,
              k == 'gstin' ? 'GST identification number' : label(k),
              value: r[k],
              optional: true,
            ),
          Field(
            'gst',
            'GST % (0 disables)',
            value: '${r['gst_bps'] / 100}',
            numeric: true,
          ),
          Field(
            'inclusive',
            'Prices include GST',
            options: binary,
            value: r['inclusive'] ? 'yes' : 'no',
          ),
          Field(
            'discount',
            'Discount % (0 disables)',
            value: '${r['discount_bps'] / 100}',
            numeric: true,
          ),
          Field(
            'fixed',
            'Fixed discount ₹ (0 disables)',
            value: money(r['fixed_discount']).substring(1),
            numeric: true,
          ),
        ]);
        if (v != null)
          await s.manage('restaurant_settings', {
            'id': r['id'],
            'previous': r,
            ...v,
            'gst_bps': paise(v['gst']!),
            'discount_bps': paise(v['discount']!),
            'fixed_discount': paise(v['fixed']!),
            'inclusive': v['inclusive'] == 'yes',
          });
      }),
    ),
    tile('India · INR', 'Timezone Asia/Kolkata'),
  ];
}
