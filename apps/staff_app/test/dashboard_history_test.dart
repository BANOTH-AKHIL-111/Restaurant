import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_services/shared_services.dart';
import 'package:shared_widgets/shared_widgets.dart';

void main() {
  for (final chef in [true, false]) {
    testWidgets(
      '${chef ? 'Kitchen' : 'Cleaning'} history ignores saved scroll offset',
      (tester) async {
        final store = RestaurantStore('test', false);
        addTearDown(store.dispose);
        final bucket = PageStorageBucket();
        const listKey = PageStorageKey('dashboard');
        final displayHistory = ValueNotifier(false);
        addTearDown(displayHistory.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PageStorage(
                bucket: bucket,
                child: ValueListenableBuilder(
                  valueListenable: displayHistory,
                  builder: (context, display, child) => ListView(
                    key: listKey,
                    children: display
                        ? (chef
                              ? kitchen(context, store)
                              : cleaning(context, store))
                        : [const SizedBox(height: 1200)],
                  ),
                ),
              ),
            ),
          ),
        );

        bucket.writeState(tester.element(find.byKey(listKey)), 200.0);
        displayHistory.value = true;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final title = find.text(
          chef ? 'Preparation history' : 'Completed cleaning',
        );
        expect(title, findsOneWidget);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          bucket.readState(tester.element(find.byKey(listKey))),
          isA<double>(),
        );
      },
    );
  }
}
