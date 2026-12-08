import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/screens/doctor_portal_screen.dart';

void main() {
  testWidgets('DoctorPortalScreen uses NavigationRail on desktop and BottomNavigationBar on mobile',
      (WidgetTester tester) async {
    // Desktop / laptop viewport
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const MaterialApp(home: DoctorPortalScreen()));
    await tester.pump();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
    expect(find.text('Receive Data'), findsOneWidget);
    expect(find.text('Appointments'), findsOneWidget);
    expect(find.text('Schedule'), findsOneWidget);

    // Mobile viewport
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpWidget(const MaterialApp(home: DoctorPortalScreen()));
    await tester.pump();

    expect(find.byType(BottomNavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });
}
