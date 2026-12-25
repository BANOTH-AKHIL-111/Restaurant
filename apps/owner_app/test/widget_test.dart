import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_widgets/shared_widgets.dart';

void main() {
  testWidgets('owner sign-in shows the assigned credential fields', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage(owner: true)));
    expect(find.text('Mobile number (+91…)'), findsOneWidget);
    expect(find.text('Create an owner account'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Required'), findsWidgets);
  });
  testWidgets('owner enrollment uses a password form without a code field', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage(owner: true)));
    await tester.tap(find.text('Create an owner account'));
    await tester.pump();
    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
    expect(find.text('SMS verification code'), findsNothing);
    expect(find.text('Forgot password?'), findsNothing);
  });
}
