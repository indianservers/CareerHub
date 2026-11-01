import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  test(
    'availability explains each block and respects opening and role deadline',
    () {
      final start = DateTime.utc(2026, 11, 2);
      final item = <String, dynamic>{
        'drive': <String, dynamic>{
          'status': 'published',
          'application_start': start.toIso8601String(),
          'application_end': start
              .add(const Duration(days: 5))
              .toIso8601String(),
        },
        'opening': <String, dynamic>{},
        'eligibility': {'outcome': 'eligible'},
        'application_status': null,
      };
      String? reason(DateTime now, {bool submitting = false}) =>
          app.opportunityApplicationBlockReason(
            item,
            now: now,
            submitting: submitting,
          );
      expect(
        reason(start.subtract(const Duration(seconds: 1))),
        contains('have not opened yet'),
      );
      expect(reason(start), isNull);
      expect(reason(start, submitting: true), contains('being submitted'));
      item['application_status'] = 'submitted';
      expect(reason(start), contains('already applied'));
      item['application_status'] = null;
      item['drive']['status'] = 'applications_closed';
      expect(reason(start), contains('Drive status'));
      item['drive']['status'] = 'published';
      item['eligibility']['outcome'] = 'pending';
      expect(reason(start), contains('pending verification'));
      item['eligibility']['outcome'] = 'ineligible';
      expect(reason(start), contains('do not meet'));
      item['eligibility']['outcome'] = 'eligible';
      item['opening']['application_deadline'] = start
          .add(const Duration(hours: 1))
          .toIso8601String();
      expect(
        reason(start.add(const Duration(hours: 2))),
        contains('deadline has passed'),
      );
      item['drive']['application_start'] = null;
      expect(reason(start), contains('dates are unavailable'));
    },
  );
}

