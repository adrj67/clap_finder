import 'package:flutter_test/flutter_test.dart';
import 'package:clap_finder/main.dart';

void main() {
  testWidgets('La app arranca y muestra el texto inicial', (WidgetTester tester) async {
    await tester.pumpWidget(const ClapFinderApp());
    expect(find.text('Clap Finder - Fase 1'), findsOneWidget);
  });
}