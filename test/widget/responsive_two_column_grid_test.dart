import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/shared/widgets/responsive_two_column_grid.dart';

void main() {
  testWidgets('ResponsiveTwoColumnGrid adapts between 1-column mobile and 2-column desktop',
      (WidgetTester tester) async {
    Widget buildGrid(double width) {
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            child: const ResponsiveTwoColumnGrid(
              breakpoint: 740,
              children: [
                Text('Card 1'),
                Text('Card 2'),
                Text('Card 3'),
              ],
            ),
          ),
        ),
      );
    }

    // Narrow mobile width -> 0 Rows (stacked in Column)
    await tester.pumpWidget(buildGrid(400));
    expect(find.byType(Row), findsNothing);
    expect(find.text('Card 1'), findsOneWidget);
    expect(find.text('Card 3'), findsOneWidget);

    // Wide tablet/desktop width -> 2 Rows (2 items in row 1, 1 item + spacer in row 2)
    await tester.pumpWidget(buildGrid(900));
    expect(find.byType(Row), findsNWidgets(2));
    expect(find.text('Card 1'), findsOneWidget);
    expect(find.text('Card 2'), findsOneWidget);
    expect(find.text('Card 3'), findsOneWidget);
  });
}
