import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/features/agent/widgets/agent_composer.dart';

/// The composer is stateful on purpose: the draft has to survive the parent
/// rebuilding it (model switch, status bar change, streaming events).
void main() {
  Widget host({
    required ValueChanged<String> onSend,
    String modelLabel = 'big-pickle',
    bool isRunning = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: AgentComposer(
              isRunning: isRunning,
              modelLabel: modelLabel,
              onSend: onSend,
              onStop: () {},
              onPickModel: () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the draft survives a rebuild caused by a model switch',
      (WidgetTester tester) async {
    final List<String> sent = <String>[];

    await tester.pumpWidget(host(onSend: sent.add));
    await tester.enterText(find.byType(TextField), 'explain the parser');
    await tester.pump();

    // Same widget type and position, new model label: this is exactly what a
    // model switch does, and the text must not be lost.
    await tester.pumpWidget(host(onSend: sent.add, modelLabel: 'other-model'));
    await tester.pump();

    expect(find.text('explain the parser'), findsOneWidget);
  });

  testWidgets('sending trims the text, clears the field and reports it',
      (WidgetTester tester) async {
    final List<String> sent = <String>[];

    await tester.pumpWidget(host(onSend: sent.add));
    await tester.enterText(find.byType(TextField), '  hello agent  ');
    await tester.pump();

    await tester.tap(find.ancestor(
      of: find.byIcon(Icons.arrow_upward_rounded),
      matching: find.byType(InkWell),
    ));
    await tester.pump();

    expect(sent, <String>['hello agent']);
    expect(find.text('hello agent'), findsNothing);
  });

  testWidgets('an empty composer does not send', (WidgetTester tester) async {
    final List<String> sent = <String>[];

    await tester.pumpWidget(host(onSend: sent.add));
    await tester.tap(find.ancestor(
      of: find.byIcon(Icons.arrow_upward_rounded),
      matching: find.byType(InkWell),
    ));
    await tester.pump();

    expect(sent, isEmpty);
  });

  testWidgets('the field grows for multiline input', (WidgetTester tester) async {
    await tester.pumpWidget(host(onSend: (_) {}));

    final double oneLine = tester.getSize(find.byType(TextField)).height;
    await tester.enterText(
      find.byType(TextField),
      List<String>.generate(4, (int i) => 'line $i').join('\n'),
    );
    await tester.pump();

    final double fourLines = tester.getSize(find.byType(TextField)).height;
    expect(fourLines, greaterThan(oneLine));
    expect(fourLines, lessThanOrEqualTo(AgentComposer.maxFieldHeight));
  });
}
