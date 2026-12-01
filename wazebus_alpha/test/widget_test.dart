
import 'package:flutter_test/flutter_test.dart';
import 'package:wazebus_alpha/main.dart';

void main() {
  testWidgets('WazeBus inicia corretamente', (WidgetTester tester) async {
    await tester.pumpWidget(const TelaInicial());

    expect(find.text('WazeBus'), findsOneWidget);
  });
}
