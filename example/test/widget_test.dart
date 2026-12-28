import 'package:fast_palette_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FastPaletteExampleApp renders title', (WidgetTester tester) async {
    await tester.pumpWidget(const FastPaletteExampleApp());
    expect(find.text('fast_palette'), findsOneWidget);
  });
}
