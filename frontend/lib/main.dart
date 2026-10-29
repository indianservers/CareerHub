import 'dart:convert';
import 'dart:typed_data';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';

import 'core/api/client.dart';
import 'core/api/platform.dart';

part 'core/widgets/widgets.dart';
part 'features/auth/login_page.dart';
part 'app/shell.dart';
part 'features/dashboard/dashboard.dart';
part 'features/students/directory_page.dart';
part 'shared/editor.dart';
part 'features/students/detail_page.dart';
part 'features/students/student360_page.dart';
part 'features/students/student360_tools.dart';
part 'features/settings/settings_page.dart';
part 'features/reports/reports_page.dart';
part 'features/placement/upcoming_page.dart';
part 'features/placement/company_operations.dart';
part 'features/placement/drive_operations.dart';
part 'features/placement/eligibility_builder.dart';
part 'features/placement/calendar_page.dart';
part 'features/placement/opportunities_page.dart';

const navy = Color(0xFF101F3D),
    blue = Color(0xFF245BE8),
    muted = Color(0xFF718096);
final sessionProvider = Provider((ref) => SessionController());
late SessionController api;
void main() => runApp(const ProviderScope(child: PlacementApp()));

class PlacementApp extends ConsumerStatefulWidget {
  const PlacementApp({super.key});
  @override
  ConsumerState<PlacementApp> createState() => _PlacementAppState();
}

class _PlacementAppState extends ConsumerState<PlacementApp> {
  late GoRouter router;
  @override
  void initState() {
    super.initState();
    api = ref.read(sessionProvider);
    router = GoRouter(
      refreshListenable: api,
      redirect: (_, state) {
        if (!api.ready) {
          return state.matchedLocation == '/loading' ? null : '/loading';
        }
        if (api.user == null) {
          return state.matchedLocation == '/login' ? null : '/login';
        }
        if (['/login', '/loading'].contains(state.matchedLocation)) {
          return '/';
        }
        return null;
      },
      routes: [
        GoRoute(
          path: '/loading',
          builder: (_, _) =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
        GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
        ShellRoute(
          builder: (_, state, child) =>
              AppShell(path: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Dashboard()),
            GoRoute(
              path: '/students',
              builder: (_, _) => const DirectoryPage(student: true),
            ),
            GoRoute(
              path: '/academics',
              builder: (_, _) => const AcademicReviewPage(),
            ),
            GoRoute(
              path: '/students/:id',
              builder: (_, state) => Student360Page(
                id: state.pathParameters['id']!,
                initialSection:
                    state.uri.queryParameters['section'] ?? 'master',
              ),
            ),
            GoRoute(
              path: '/companies',
              builder: (_, _) => const CompanyDirectoryPage(),
            ),
            GoRoute(
              path: '/companies/:id',
              builder: (_, state) =>
                  Company360Page(id: state.pathParameters['id']!),
            ),
            GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
            GoRoute(
              path: '/settings/student360',
              builder: (_, _) => const Student360Tools(),
            ),
            GoRoute(path: '/reports', builder: (_, _) => const ReportsPage()),
            GoRoute(path: '/jobs', builder: (_, _) => const JobsPage()),
            GoRoute(path: '/contacts', builder: (_, _) => const ContactsPage()),
            GoRoute(path: '/drives', builder: (_, _) => const DrivesPage()),
            GoRoute(
              path: '/drives/new',
              builder: (_, _) => const DriveWizard(),
            ),
            GoRoute(
              path: '/drives/:id',
              builder: (_, s) =>
                  DriveOperationsPage(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/criteria',
              builder: (_, _) => const CriteriaDirectory(),
            ),
            GoRoute(
              path: '/criteria/:id',
              builder: (_, s) => CriteriaPage(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/eligibility/:id',
              builder: (_, s) =>
                  EligibleStudentsPage(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/shortlists',
              builder: (_, _) => const ShortlistsPage(),
            ),
            GoRoute(
              path: '/exports',
              builder: (_, s) => OperationsExportPage(
                ruleId: s.uri.queryParameters['rule'],
                shortlistId: s.uri.queryParameters['shortlist'],
                studentIds: (s.uri.queryParameters['students'] ?? '')
                    .split(',')
                    .where((s) => s.isNotEmpty)
                    .toList(),
                filters: {
                  for (final key in ['q', 'department', 'batch'])
                    key: s.uri.queryParameters[key] ?? '',
                },
              ),
            ),
            GoRoute(
              path: '/calendar',
              builder: (_, _) => const RecruitmentCalendar(),
            ),
            GoRoute(
              path: '/opportunities',
              builder: (_, _) => const OpportunitiesPage(),
            ),
            GoRoute(
              path: '/applications',
              builder: (_, _) => const ApplicationsPage(),
            ),
            GoRoute(
              path: '/upcoming/:module',
              builder: (_, state) =>
                  UpcomingPage(module: state.pathParameters['module']!),
            ),
          ],
        ),
      ],
    );
    api.restore();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'CampusHub · PlacementOfficer',
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: blue, surface: Colors.white),
      scaffoldBackgroundColor: const Color(0xFFF4F6FB),
      fontFamily: 'Segoe UI',
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: navy,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: navy,
        ),
        bodyMedium: TextStyle(fontSize: 14, color: navy),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFDEE5EF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFDEE5EF)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: blue,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE5EAF3)),
        ),
      ),
    ),
  );
}

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
