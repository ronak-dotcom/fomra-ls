import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/competitor_project.dart';
import 'package:fomra_ls/models/employee_profile.dart';
import 'package:fomra_ls/services/app_store.dart';
import 'package:fomra_ls/services/competitor_service.dart';
import 'package:fomra_ls/services/team_hierarchy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

EmployeeProfile _emp(String email, {String reportsTo = ''}) => EmployeeProfile(
      id: email,
      fullName: email.split('@').first,
      email: email,
      joinedOn: DateTime(2026),
      reportsTo: reportsTo,
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://example.invalid', publishableKey: 'x');
    Supabase.instance.client.auth.stopAutoRefresh();
  });

  setUp(() => AppStore.instance.setEmployees([
        _emp('head@x.in'),
        _emp('rm@x.in', reportsTo: 'head@x.in'),
        _emp('devaraj@x.in', reportsTo: 'RM@x.in'),
        _emp('saurabh@x.in', reportsTo: 'rm@x.in'),
        // A loop in the data must not hang the check.
        _emp('a@x.in', reportsTo: 'b@x.in'),
        _emp('b@x.in', reportsTo: 'a@x.in'),
      ]));

  test("the owner's RM and Head are above them; a teammate is not", () {
    expect(TeamHierarchy.isAbove('rm@x.in', 'devaraj@x.in'), isTrue);
    expect(TeamHierarchy.isAbove('head@x.in', 'devaraj@x.in'), isTrue);
    expect(TeamHierarchy.isAbove('saurabh@x.in', 'devaraj@x.in'), isFalse);
    expect(TeamHierarchy.isAbove('devaraj@x.in', 'devaraj@x.in'), isFalse);
    expect(TeamHierarchy.isAbove('devaraj@x.in', 'rm@x.in'), isFalse);
    expect(TeamHierarchy.isAbove('c@x.in', 'a@x.in'), isFalse);
  });

  test('nobody signed in cannot edit', () {
    final p = CompetitorProject(
      id: 'p1',
      code: 'C1',
      name: 'Canvas',
      ownerName: 'Devaraj',
      ownerEmail: 'devaraj@x.in',
    );
    expect(CompetitorService.canEdit(p), isFalse);
  });
}
