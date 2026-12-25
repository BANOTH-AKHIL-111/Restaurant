import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_widgets/shared_widgets.dart';

void main() {
  testWidgets('staff sign-in shows the assigned credential fields', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage(owner: false)));
    expect(find.text('Assigned login ID'), findsOneWidget);
    expect(find.text('Create an owner account'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Required'), findsWidgets);
  });
}
