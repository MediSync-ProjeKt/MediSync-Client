import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/models/report_model.dart';
import 'package:medisync_flutter/services/api_result.dart';

void main() {
  group('AppointmentStatus', () {
    test('fromString parses API status strings and computes isActive', () {
      expect(AppointmentStatus.fromString('Confirmed'), AppointmentStatus.confirmed);
      expect(
        AppointmentStatus.fromString('Cancellation Requested'),
        AppointmentStatus.cancellationRequested,
      );
      expect(AppointmentStatus.fromString('Cancelled').isActive, isFalse);
      expect(AppointmentStatus.fromString('Completed').isActive, isFalse);
      expect(AppointmentStatus.fromString('Confirmed').isActive, isTrue);
      expect(AppointmentStatus.fromString('Cancellation Requested').isActive, isTrue);
    });
  });

  group('ApiResult', () {
    test('ok and err constructors expose state cleanly', () {
      const ok = ApiResult.ok(<String>['a']);
      expect(ok.isOk, isTrue);
      expect(ok.data, ['a']);
      expect(ok.error, isNull);

      const err = ApiResult<List<String>>.err('Unauthorized', statusCode: 401);
      expect(err.isOk, isFalse);
      expect(err.isUnauthorized, isTrue);
      expect(err.data, isNull);
    });
  });
}
