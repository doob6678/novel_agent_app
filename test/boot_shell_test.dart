import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/main.dart';

void main() {
  testWidgets(
    'boot shell renders a chat-first skeleton instead of a blank spinner',
    (tester) async {
      await tester.pumpWidget(const FastBootApp());

      expect(find.text('Novel Agent'), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byKey(const ValueKey('boot-chat-skeleton')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('boot-composer-skeleton')),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );
}
