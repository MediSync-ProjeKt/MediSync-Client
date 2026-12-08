import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/shared/widgets/share_qr_dialog.dart';

void main() {
  testWidgets('showShareQrDialog renders QR pass without IntrinsicWidth/LayoutBuilder error',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showShareQrDialog(
                context,
                title: 'Share Medical Data',
                subtitle: 'Valid for 15 minutes',
                qrPayload: 'medisync://share?jwt=header.payload.signature',
                shareToken: 'header.payload.signature',
              ),
              child: const Text('Open QR'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open QR'));
    await tester.pumpAndSettle();

    expect(find.text('Share Medical Data'), findsOneWidget);
    expect(find.text('Copy JWT Token'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });
}
