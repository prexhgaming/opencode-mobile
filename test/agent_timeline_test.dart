import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/features/agent/widgets/agent_timeline.dart';
import 'package:opencode/models/agent_event.dart';

/// A failure that a previous session reported must not look like a live alert
/// when the chat is reopened, so the timeline labels restored ones as history.
void main() {
  AgentEvent failure({required bool historical}) => AgentEvent(
        id: historical ? 'past' : 'live',
        kind: AgentEventKind.error,
        createdAt: DateTime(2024, 1, 1),
        text: 'The engine is unreachable.',
        detail: 'ZynApiException(503)',
        status: AgentEventStatus.failed,
        historical: historical,
      );

  Widget host(List<AgentEvent> events, ScrollController controller) {
    return MaterialApp(
      home: Scaffold(
        body: AgentTimeline(events: events, controller: controller),
      ),
    );
  }

  testWidgets('a live failure is shown as an alert', (WidgetTester tester) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(host(<AgentEvent>[failure(historical: false)], controller));

    expect(find.text('The engine is unreachable.'), findsOneWidget);
    expect(find.text('Previous attempt'), findsNothing);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.history_rounded), findsNothing);
  });

  testWidgets('a restored failure is labelled as a previous attempt',
      (WidgetTester tester) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(host(<AgentEvent>[failure(historical: true)], controller));

    // The message is still readable, it just no longer reads as breaking news.
    expect(find.text('The engine is unreachable.'), findsOneWidget);
    expect(find.text('Previous attempt'), findsOneWidget);
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
  });
}
