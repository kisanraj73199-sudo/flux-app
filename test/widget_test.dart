import 'package:flutter_test/flutter_test.dart';
import 'package:flux_app/main.dart';

void main() {
  testWidgets('Flux app loads cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const FluxApp());
    expect(find.text('Flux • Chats'), findsOneWidget);
  });
}
