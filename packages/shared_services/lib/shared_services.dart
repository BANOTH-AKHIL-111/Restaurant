import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_database/shared_database.dart';
import 'package:shared_models/shared_models.dart';
export 'package:shared_models/shared_models.dart';

const projectUrl = String.fromEnvironment('SUPABASE_URL');
const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
SupabaseClient get api => Supabase.instance.client;

class SessionStorage extends LocalStorage {
  const SessionStorage();
  static const vault = FlutterSecureStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => vault.containsKey(key: 'session');
  @override
  Future<String?> accessToken() => vault.read(key: 'session');
  @override
  Future<void> persistSession(String value) =>
      vault.write(key: 'session', value: value);
  @override
  Future<void> removePersistedSession() => vault.delete(key: 'session');
}

Future<void> initializeBackend() async {
  if (projectUrl.isEmpty || publishableKey.isEmpty) {
    throw StateError(
      'Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in the Flutter build configuration.',
    );
  }

  await Supabase.initialize(
    url: projectUrl,
    anonKey: publishableKey,
    authOptions: const FlutterAuthClientOptions(localStorage: SessionStorage()),
  );
}

String describe(Object e) => e is PostgrestException
    ? e.message
    : e is AuthException
    ? e.message
    : e is FunctionException
    ? '${e.details}'
    : e.toString().replaceFirst('Bad state: ', '');

class RestaurantStore extends ChangeNotifier {
  RestaurantStore(this.user, this.ownerApp);
  final String user;
  final bool ownerApp;
  final local = LocalStore();
  RowData? profile;
  final Map<String, Rows> tables = {};
  bool online = false, loading = true, closed = false;
  String? error;
  List<Map<String, Object?>> pending = [];
  Timer? timer, debounce;
  RealtimeChannel? channel;
  Future<void>? inFlight;
  Rows rows(String name) => tables[name] ?? [];
  String get role => profile?['role'] ?? '';
  bool get management => role == 'owner' || role == 'manager';
  String get restaurantName =>
      rows('restaurants').firstOrNull?['name'] ?? 'My Restaurant';
  void emit() {
    if (!closed) notifyListeners();
  }

  Future<void> start() async {
    final cached = await local.load(user);
    if (cached != null) {
      profile = cached['profile'];
      for (final e in (cached['tables'] as Map).entries) {
        tables[e.key] = List<RowData>.from(e.value);
      }
    }
    await refresh();
    if (closed) return;
    channel = api
        .channel('desk-$user')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          callback: (event) {
            if (role == 'chef' &&
                event.table == 'notifications' &&
                event.eventType == PostgresChangeEvent.insert) {
              SystemSound.play(SystemSoundType.alert);
            }
            debounce?.cancel();
            debounce = Timer(const Duration(milliseconds: 280), refresh);
          },
        )
        .subscribe();
    timer = Timer.periodic(const Duration(seconds: 20), (_) => refresh());
  }

  Future<Rows> fetch(String table) async {
    final all = <RowData>[];
    for (int i = 0; ; i += 500) {
      final result = await api
          .from(table)
          .select()
          .order('id')
          .range(i, i + 499)
          .timeout(const Duration(seconds: 12));
      all.addAll(result);
      if (result.length < 500) return all;
    }
  }

  Future<void> refresh() {
    return inFlight ??= _refresh().whenComplete(() => inFlight = null);
  }

  Future<void> _refresh() async {
    try {
      if (api.auth.currentUser?.id != user) return;
      profile = await api
          .from('profiles')
          .select()
          .eq('id', user)
          .maybeSingle()
          .timeout(const Duration(seconds: 10));
      online = true;
      error = null;
      if (profile == null ||
          profile!['active'] != true ||
          profile!['reset_required'] == true ||
          ownerApp != (role == 'owner')) {
        tables.clear();
        await local.forget(user);
        return;
      }
      if (!(await api.rpc<bool>('session_active'))) {
        tables.clear();
        await local.forget(user);
        if (!closed && api.auth.currentUser?.id == user) await logout();
        return;
      }
      for (final q in await local.queue(user)) {
        if (closed || api.auth.currentUser?.id != user) return;
        if (q['error'] != null) continue;
        try {
          await api
              .rpc(
                'replay_operation',
                params: {
                  'expected_actor': user,
                  'op': q['op'],
                  'action': q['action'],
                  'data': jsonDecode(q['payload'] as String),
                },
              )
              .timeout(const Duration(seconds: 10));
          await local.acknowledge(user, q['op'] as String);
        } on PostgrestException catch (e) {
          if ((e.code ?? '').startsWith('5') ||
              (e.code ?? '').startsWith('PGRST0'))
            rethrow;
          await local.conflict(user, q['op'] as String, e.message);
        }
      }
      final names = [
        'restaurants',
        'restaurant_tables',
        'menu_categories',
        'menu_items',
        'restaurant_settings',
        'notifications',
        'attendance',
        'profiles',
        if (management) 'employees',
        if (role == 'owner') 'activity_logs',
        if (management || ['waiter', 'cashier', 'chef'].contains(role)) ...[
          'orders',
          'order_items',
          'kitchen_tickets',
          'kitchen_ticket_items',
        ],
        if (management || role == 'cashier' || role == 'waiter') ...[
          'payments',
          'payment_splits',
        ],
        if (management || role == 'cashier') 'bills',
        if (management || role == 'cleaner') 'table_cleaning_tasks',
      ];
      final loaded = await Future.wait(names.map(fetch));
      if (closed) return;
      tables.clear();
      tables.addAll(Map.fromIterables(names, loaded));
      await _clearSatisfiedKitchenConflicts();
      await local.save(user, {
        'profile': profile,
        'tables': {
          for (final key in [
            'restaurants',
            'orders',
            'order_items',
            'kitchen_tickets',
            'kitchen_ticket_items',
            'restaurant_tables',
            'menu_items',
            'menu_categories',
            'restaurant_settings',
          ])
            key: rows(key),
        },
      });
    } catch (e) {
      online = false;
      error = describe(e);
    } finally {
      pending = await local.queue(user);
      loading = false;
      emit();
    }
  }

  Future<void> _clearSatisfiedKitchenConflicts() async {
    if (role != 'chef') return;
    for (final entry in await local.queue(user)) {
      final action = entry['action'];
      final reason = entry['error'];
      if ((action != 'start' && action != 'ready') ||
          (reason != 'Ticket state changed' &&
              reason != 'Order already closed')) {
        continue;
      }
      final data = jsonDecode(entry['payload'] as String) as RowData;
      final order = rows(
        'orders',
      ).where((order) => order['id'] == data['order_id']).firstOrNull;
      final ticket = rows('kitchen_tickets')
          .where(
            (ticket) =>
                ticket['id'] == data['ticket_id'] &&
                ticket['order_id'] == data['order_id'],
          )
          .firstOrNull;
      if (order == null || order['status'] == 'cancelled' || ticket == null)
        continue;
      if (ticket['status'] == 'ready' ||
          (action == 'start' && ticket['status'] == 'preparing')) {
        await local.acknowledge(user, entry['op'] as String);
      }
    }
  }

  Future<String> act(String action, RowData data) async {
    if (api.auth.currentUser?.id != user) throw StateError('Sign in again');
    if (['order', 'add', 'pay', 'ready', 'start'].contains(action)) {
      final op = const Uuid().v4();
      await local.enqueue(user, op, action, data);
      await inFlight;
      await refresh();
      final entry = pending.where((entry) => entry['op'] == op).firstOrNull;
      if (entry == null) return 'Confirmed by server';
      final rejection = entry['error'];
      return rejection == null
          ? 'Saved on device · pending synchronization'
          : 'Could not sync ${label(action).toLowerCase()}: $rejection';
    }
    await api.rpc(
      'operate',
      params: {'op': const Uuid().v4(), 'action': action, 'data': data},
    );
    await refresh();
    return 'Confirmed by server';
  }

  Future<void> manage(String entity, RowData data) async {
    await api.rpc('manage', params: {'entity': entity, 'data': data});
    await refresh();
  }

  Future<void> dismiss(String op) async {
    await local.acknowledge(user, op);
    await refresh();
  }

  @override
  void dispose() {
    closed = true;
    timer?.cancel();
    debounce?.cancel();
    if (channel != null) unawaited(api.removeChannel(channel!));
    super.dispose();
  }
}

Future<dynamic> account(RowData body) async {
  final r = await api.functions.invoke('accounts', body: body);
  return r.data;
}

Future<void> logout() async {
  final id = api.auth.currentUser?.id;
  if (id != null) await LocalStore().forget(id);
  await api.auth.signOut(scope: SignOutScope.local);
}

Future<String> uploadMenuImage(String branch, File file) async {
  final ext = file.path.split('.').last.toLowerCase();
  final name = '$branch/${const Uuid().v4()}.$ext';
  await api.storage.from('menu-images').upload(name, file);
  return api.storage.from('menu-images').getPublicUrl(name);
}

String newOperationId() => const Uuid().v4();
