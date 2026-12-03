import 'package:flutter_test/flutter_test.dart';
import 'package:over_the_air_update/main.dart';

void main() {
  testWidgets('runs on the shipped content without an updater', (tester) async {
    await tester.pumpWidget(const DemoApp());
    await tester.pumpAndSettle();

    expect(find.text('Shipped with the app'), findsOneWidget);
    expect(find.text('Content patch: none'), findsOneWidget);
  });
}
