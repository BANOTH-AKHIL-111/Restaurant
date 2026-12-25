import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_services/shared_services.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'dart:convert';
part 'auth.dart';
part 'home.dart';
part 'operations.dart';
part 'management.dart';
part 'reports.dart';
part 'billing.dart';

final storeProvider = ChangeNotifierProvider.autoDispose
    .family<RestaurantStore, (String, bool)>((ref, key) {
      final store = RestaurantStore(key.$1, key.$2);
      unawaited(store.start());
      return store;
    });
Future<void> launchRestaurant({required bool owner}) async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeBackend();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => SessionGate(owner: owner),
      ),
    ],
  );
  runApp(
    ProviderScope(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: 'My Restaurant ${owner ? 'Owner' : 'Staff'}',
        theme: restaurantTheme(Brightness.light),
        darkTheme: restaurantTheme(Brightness.dark),
        routerConfig: router,
      ),
    ),
  );
}

void notice(BuildContext c, String text) {
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));
}

Future<void> run(BuildContext c, Future<dynamic> Function() work) async {
  try {
    final msg = await work();
    if (c.mounted && msg is String) notice(c, msg);
  } catch (e) {
    if (c.mounted) notice(c, describe(e));
  }
}

class Field {
  const Field(
    this.key,
    this.title, {
    this.value = '',
    this.options = const {},
    this.secret = false,
    this.optional = false,
    this.numeric = false,
  });
  final String key, title, value;
  final Map<String, String> options;
  final bool secret, optional, numeric;
}

Future<Map<String, String>?> fields(
  BuildContext c,
  String title,
  List<Field> specs, {
  String submit = 'Save',
}) async {
  final values = {for (final f in specs) f.key: f.value};
  final key = GlobalKey<FormState>();
  return showDialog<Map<String, String>>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in specs)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: f.options.isNotEmpty
                        ? DropdownButtonFormField<String>(
                            initialValue: f.options.containsKey(f.value)
                                ? f.value
                                : null,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: f.title),
                            items: f.options.entries
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e.key,
                                    child: Text(e.value),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => values[f.key] = v ?? '',
                            validator: (v) =>
                                v == null ? 'Choose an option' : null,
                          )
                        : TextFormField(
                            initialValue: f.value,
                            decoration: InputDecoration(labelText: f.title),
                            obscureText: f.secret,
                            keyboardType: f.numeric
                                ? const TextInputType.numberWithOptions(
                                    decimal: true,
                                  )
                                : null,
                            onChanged: (v) => values[f.key] = v,
                            validator: (v) =>
                                !f.optional && (v ?? '').trim().isEmpty
                                ? 'Required'
                                : null,
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) Navigator.pop(ctx, values);
          },
          child: Text(submit),
        ),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext c, String title, String body) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;
Widget titleBlock(BuildContext c, String title, [String? sub]) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 18, 4, 12),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          c,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      if (sub != null) Text(sub, style: Theme.of(c).textTheme.bodyMedium),
    ],
  ),
);
Widget tile(
  String title,
  String sub, {
  IconData? icon,
  Widget? trailing,
  VoidCallback? onTap,
}) => Card(
  child: ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    leading: icon == null ? null : Icon(icon),
    title: Text(title),
    subtitle: sub.isEmpty ? null : Text(sub),
    trailing: trailing,
    onTap: onTap,
  ),
);
Widget empty(String message) => Padding(
  padding: const EdgeInsets.all(24),
  child: Center(child: Text(message, textAlign: TextAlign.center)),
);
Widget actionButton(String text, IconData icon, VoidCallback onTap) => Padding(
  padding: const EdgeInsets.all(3),
  child: FilledButton.tonalIcon(
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(text),
  ),
);
Future<void> openPage(
  BuildContext c,
  String title,
  RestaurantStore s,
  Widget Function(BuildContext) build,
) async {
  await Navigator.of(c).push(
    MaterialPageRoute(
      builder: (ctx) => ListenableBuilder(
        listenable: s,
        builder: (ctx, _) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: !s.closed && s.profile?['active'] == true
                ? build(ctx)
                : empty('Session ended'),
          ),
        ),
      ),
    ),
  );
}

class SessionGate extends StatelessWidget {
  const SessionGate({super.key, required this.owner});
  final bool owner;
  @override
  Widget build(BuildContext c) => StreamBuilder(
    stream: api.auth.onAuthStateChange,
    builder: (c, s) {
      final u = api.auth.currentUser;
      return u == null
          ? LoginPage(owner: owner)
          : Desk(key: ValueKey(u.id), uid: u.id, owner: owner);
    },
  );
}
