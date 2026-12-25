part of 'shared_widgets.dart';

class Desk extends ConsumerStatefulWidget {
  const Desk({super.key, required this.uid, required this.owner});
  final String uid;
  final bool owner;
  @override
  ConsumerState<Desk> createState() => _DeskState();
}

class _DeskState extends ConsumerState<Desk> {
  int tab = 0;
  @override
  Widget build(BuildContext c) {
    final s = ref.watch(storeProvider((widget.uid, widget.owner)));
    final p = s.profile;
    if (s.loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (p == null ||
        p['active'] != true ||
        p['reset_required'] == true ||
        widget.owner != (s.role == 'owner')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account access')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                titleBlock(
                  c,
                  p == null && widget.owner
                      ? 'Set up your restaurant'
                      : p?['reset_required'] == true
                      ? 'Choose your permanent password'
                      : 'Account unavailable',
                ),
                if (s.error != null) Text(s.error!),
                if (p == null && widget.owner && s.online)
                  FilledButton(
                    onPressed: () => run(c, () async {
                      final meta = api.auth.currentUser?.userMetadata ?? {};
                      final v = await fields(c, 'Restaurant details', [
                        Field(
                          'full_name',
                          'Full name',
                          value: meta['full_name'] ?? '',
                        ),
                        Field(
                          'restaurant_name',
                          'Restaurant name',
                          value: meta['restaurant_name'] ?? 'My Restaurant',
                        ),
                        Field(
                          'contact_email',
                          'Email address',
                          value: meta['contact_email'] ?? '',
                        ),
                      ]);
                      if (v != null) {
                        await api.rpc('open_restaurant', params: v);
                        await s.refresh();
                      }
                    }),
                    child: const Text('Create my restaurant'),
                  ),
                if (p?['reset_required'] == true)
                  FilledButton(
                    onPressed: () => changePassword(c),
                    child: const Text('Change temporary password'),
                  ),
                if (p != null && widget.owner != (s.role == 'owner'))
                  const Text('Use the application assigned to your role.'),
                TextButton(onPressed: s.refresh, child: const Text('Refresh')),
                TextButton(onPressed: logout, child: const Text('Sign out')),
              ],
            ),
          ),
        ),
      );
    }
    final widgets = <Widget>[];
    if (tab == 0) {
      widgets.add(
        titleBlock(
          c,
          s.management
              ? 'Service overview'
              : switch (s.role) {
                  'waiter' => 'Table service',
                  'chef' => 'Kitchen display',
                  'cleaner' => 'Cleaning tasks',
                  'cashier' => 'Billing counter',
                  _ => 'My shift',
                },
          '${label(s.role)} · ${p['name']}',
        ),
      );
      if (s.management) {
        widgets.addAll(kpis(c, s));
        widgets.addAll(managementLinks(c, s));
      } else if (s.role == 'waiter') {
        widgets.addAll(waiterTiles(c, s));
      } else if (s.role == 'chef') {
        widgets.addAll(kitchen(c, s));
      } else if (s.role == 'cleaner') {
        widgets.addAll(cleaning(c, s));
      } else if (s.role == 'cashier') {
        widgets.add(BillingList(store: s));
      } else {
        widgets.addAll(attendance(c, s));
      }
    } else if (tab == 1) {
      widgets.add(titleBlock(c, 'Attendance'));
      widgets.addAll(attendance(c, s));
    } else if (tab == 2) {
      widgets.add(titleBlock(c, 'Notifications'));
      final notes = [...s.rows('notifications')]
        ..sort((a, b) => b['created_at'].compareTo(a['created_at']));
      if (notes.isEmpty) widgets.add(empty('No notifications yet'));
      for (final n in notes) {
        widgets.add(
          tile(
            n['message'],
            localTime(n['created_at']),
            icon: n['read_at'] == null ? Icons.mark_email_unread : Icons.drafts,
            onTap: () => run(c, () => s.act('read', {'id': n['id']})),
          ),
        );
      }
    } else {
      widgets.addAll([
        titleBlock(c, 'My account'),
        tile(
          p['name'],
          '${label(s.role)} · ${p['phone']}',
          icon: Icons.person_outline,
        ),
        actionButton(
          'Edit profile',
          Icons.edit,
          () => run(c, () async {
            final v = await fields(c, 'Edit profile', [
              Field('name', 'Full name', value: p['name']),
              Field(
                'email',
                'Email address',
                value: p['email'] ?? '',
                optional: true,
              ),
            ]);
            if (v != null) await s.manage('profile', v);
          }),
        ),
        actionButton(
          'Change password',
          Icons.lock_outline,
          () => changePassword(c),
        ),
        actionButton(
          'Sign out',
          Icons.logout,
          () => run(c, () async {
            if (await confirm(
              c,
              'Sign out?',
              'Pending operations remain on this device for your next sign-in.',
            ))
              await logout();
          }),
        ),
      ]);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(s.restaurantName),
        actions: [
          TextButton.icon(
            onPressed: () => openPage(
              c,
              'Synchronization',
              s,
              (ctx) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  titleBlock(ctx, s.online ? 'Online' : 'Offline'),
                  if (s.error != null) Text(s.error!),
                  Text(
                    'Pending operations are confirmed when the server accepts them.',
                  ),
                  actionButton('Sync now', Icons.sync, s.refresh),
                  if (s.pending.isEmpty) empty('All operations synchronized'),
                  for (final q in s.pending)
                    tile(
                      label(q['action'] as String),
                      q['error']?.toString() ?? 'Pending synchronization',
                      trailing: q['error'] != null
                          ? IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => run(ctx, () async {
                                if (await confirm(
                                  ctx,
                                  'Discard conflicting operation?',
                                  q['error'].toString(),
                                ))
                                  await s.dismiss(q['op'] as String);
                              }),
                            )
                          : null,
                    ),
                ],
              ),
            ),
            icon: Icon(
              s.online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
            ),
            label: Text(
              s.pending.isNotEmpty
                  ? '${s.pending.length} pending'
                  : s.online
                  ? 'Online'
                  : 'Offline',
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: s.refresh,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: ListView(
              key: PageStorageKey('desk-${s.user}-$tab'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: widgets,
            ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.schedule),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            label: 'Inbox',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

List<Widget> attendance(BuildContext c, RestaurantStore s) {
  final records = [...s.rows('attendance')]
    ..sort((a, b) => b['checked_in'].compareTo(a['checked_in']));
  final mine = records.where((a) => a['profile_id'] == s.user);
  final open = mine.any((a) => a['checked_out'] == null);
  final month = localTime(
    DateTime.now().toUtc().toIso8601String(),
  ).substring(0, 7);
  final minutes = mine
      .where(
        (e) =>
            localTime(e['checked_in']).startsWith(month) &&
            e['checked_out'] != null,
      )
      .fold<int>(
        0,
        (a, e) =>
            a +
            DateTime.parse(
              e['checked_out'],
            ).difference(DateTime.parse(e['checked_in'])).inMinutes,
      );
  return [
    if (s.role != 'owner')
      actionButton(
        open ? 'Check out' : 'Check in',
        Icons.punch_clock,
        () => run(c, () => s.act(open ? 'check_out' : 'check_in', {})),
      ),
    if (s.role != 'owner')
      tile('My month · $month', '${minutes ~/ 60}h ${minutes % 60}m recorded'),
    if (records.isEmpty) empty('No attendance recorded'),
    for (final a in records)
      tile(
        s
                .rows('profiles')
                .where((p) => p['id'] == a['profile_id'])
                .firstOrNull?['name'] ??
            'My shift',
        '${localTime(a['checked_in'])} → ${localTime(a['checked_out'])}',
        trailing: Text(
          a['checked_out'] == null
              ? 'Present'
              : '${DateTime.parse(a['checked_out']).difference(DateTime.parse(a['checked_in'])).inMinutes} min',
        ),
      ),
  ];
}

List<Widget> kpis(BuildContext c, RestaurantStore s) {
  final o = s.rows('orders'),
      t = s.rows('restaurant_tables'),
      p = s.rows('payments'),
      splits = s.rows('payment_splits');
  final day = localTime(
    DateTime.now().toUtc().toIso8601String(),
  ).substring(0, 10);
  final metrics = <String, String>{
    'Total orders': '${o.length}',
    for (final status in ['pending', 'ongoing', 'completed', 'cancelled'])
      label(status): '${o.where((r) => r['status'] == status).length}',
    'Received': money(sum(p, 'received')),
    for (final m in ['cash', 'online'])
      label(m): money(sum(splits.where((r) => r['method'] == m), 'amount')),
    'Tables': '${t.length}',
    'Available': '${t.where((r) => r['status'] == 'available').length}',
    'Occupied':
        '${t.where((r) => ['ready', 'pending', 'ongoing'].contains(r['status'])).length}',
    'Cleaning': '${t.where((r) => r['status'] == 'cleaning').length}',
    'Employees':
        '${s.rows('profiles').where((r) => r['role'] != 'owner' && r['active'] == true).length}',
    'Present today':
        '${s.rows('attendance').where((r) => localTime(r['checked_in']).startsWith(day)).map((r) => r['profile_id']).toSet().length}',
  };
  return [
    LayoutBuilder(
      builder: (c, b) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: b.maxWidth > 650 ? 5 : 3,
        childAspectRatio: b.maxWidth > 650 ? 1.9 : 1.15,
        children: [
          for (final e in metrics.entries)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      child: Text(
                        e.value,
                        style: Theme.of(c).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(e.key, maxLines: 2),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  ];
}

int sum(Iterable<RowData> rows, String field) =>
    rows.fold<int>(0, (n, v) => n + (v[field] as int));
