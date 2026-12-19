import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'features/quizzes/quiz_page.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:trina_grid/trina_grid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart' as branding_links;

import 'core/api/client.dart';
import 'core/api/google_sign_in.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'core/api/platform.dart';

part 'core/widgets/widgets.dart';
part 'shared/import_column_mapper.dart';
part 'features/auth/login_page.dart';
part 'features/auth/onboarding_page.dart';
part 'app/shell.dart';
part 'shared/ruhi_launcher.dart';
part 'features/placement/pool_workspace.dart';
part 'features/placement/pool_reference.dart';
part 'features/placement/pool_form_builder.dart';
part 'features/placement/pool_drive_wizard.dart';
part 'features/placement/pool_public.dart';
part 'app/workspace_navigation.dart';
part 'app/workspace_breadcrumbs.dart';
part 'features/placement/external_reference.dart';
part 'features/placement/applications_reference.dart';
part 'shared/design_tokens.dart';
part 'shared/button_styles.dart';
part 'shared/mobile_productivity.dart';
part 'shared/workspace_chrome.dart';
part 'features/placement/reference_workspaces.dart';
part 'features/placement/reports_reference.dart';
part 'shared/grid/grid_performance.dart';
part 'shared/grid/grid_shortcuts.dart';
part 'features/dashboard/dashboard.dart';
part 'features/dashboard/reference_dashboard.dart';
part 'features/students/directory_page.dart';
part 'features/students/academic_filters.dart';
part 'shared/editor.dart';
part 'shared/detail_tabs.dart';
part 'shared/grid/grid_types.dart';
part 'shared/grid/placement_data_grid.dart';
part 'shared/grid/grid_tools.dart';
part 'features/students/detail_page.dart';
part 'features/students/student360_page.dart';
part 'features/students/profile_summary.dart';
part 'features/students/profile_academics.dart';
part 'features/students/profile_sections.dart';
part 'features/students/student360_tools.dart';
part 'features/students/student_merge.dart';
part 'features/students/student_intake_page.dart';
part 'features/students/student_search_page.dart';
part 'features/students/student_directory_page.dart';
part 'features/students/student_workspace_views.dart';
part 'features/students/directory_experience.dart';
part 'features/settings/settings_page.dart';
part 'features/settings/setup_checklist.dart';
part 'features/discovery/company_discovery.dart';
part 'features/discovery/recruiter_discovery.dart';
part 'features/settings/master_hub.dart';
part 'features/reports/reports_page.dart';
part 'features/reports/final_reports.dart';
part 'features/placement/upcoming_page.dart';
part 'features/placement/company_operations.dart';
part 'features/placement/crm_workspace.dart';
part 'features/placement/company_hr_contact_card.dart';
part 'features/placement/crm_relationships.dart';
part 'features/placement/crm_guided_entry.dart';
part 'features/placement/drive_operations.dart';
part 'features/placement/hiring_drives_page.dart';
part 'features/placement/eligibility_builder.dart';
part 'features/placement/eligibility_workspace.dart';
part 'features/placement/placement_intelligence.dart';
part 'features/placement/connected_outreach.dart';
part 'features/placement/outreach_reference.dart';
part 'features/placement/ruhi.dart';
part 'features/placement/calendar_page.dart';
part 'features/placement/calendar_layout.dart';
part 'features/placement/calendar_tools.dart';
part 'features/placement/opportunities_page.dart';
part 'features/placement/lifecycle_pages.dart';
part 'features/placement/recruitment_premium.dart';
part 'features/placement/selection_studio.dart';
part 'features/placement/communication_center.dart';
part 'features/placement/communication_workspace.dart';
part 'features/placement/operational_imports.dart';

const navy = Color(0xFF101F3D),
    blue = Color(0xFF245BE8),
    muted = Color(0xFF596A82);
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
  String? pendingLocation;
  @override
  void initState() {
    super.initState();
    api = ref.read(sessionProvider);
    gridFrameMetrics.start();
    router = GoRouter(
      refreshListenable: api,
      redirect: (_, state) {
        if (state.uri.path == '/signup') return null;
        if (state.uri.path.startsWith('/public/calendar/') ||
            state.uri.path.startsWith('/public/pool/') ||
            state.uri.path.startsWith('/public/forms/')) {
          return null;
        }
        if (!api.ready) {
          if (!['/loading', '/login'].contains(state.matchedLocation)) {
            pendingLocation = state.uri.toString();
          }
          return state.matchedLocation == '/loading' ? null : '/loading';
        }
        if (api.user == null) {
          return state.matchedLocation == '/login' ? null : '/login';
        }
        if (api.can('platform.manage') &&
            state.uri.path != '/college-administration') {
          return '/college-administration';
        }
        if (api.user?['setup_required'] == true &&
            state.uri.path != '/setup' &&
            !state.uri.path.startsWith('/settings') &&
            state.uri.path != '/account-security') {
          return '/setup';
        }
        if (['/login', '/loading'].contains(state.matchedLocation)) {
          final destination = pendingLocation ?? '/';
          pendingLocation = null;
          return destination;
        }
        return null;
      },
      routes: [
        GoRoute(
          path: '/public/calendar/:token',
          builder: (_, s) => CalendarPublicBooking(
            key: ValueKey(s.uri.path),
            token: s.pathParameters['token']!,
          ),
        ),
        GoRoute(
          path: '/public/pool/:token',
          builder: (_, s) => PoolPublicPage(
            key: ValueKey(s.uri.path),
            token: s.pathParameters['token']!,
          ),
        ),
        GoRoute(
          path: '/public/forms/:token',
          builder: (_, s) => PoolPublicPage(
            key: ValueKey(s.uri.path),
            token: s.pathParameters['token']!,
            isForm: true,
            campaign: s.uri.queryParameters['campaign'],
          ),
        ),
        GoRoute(
          onExit: confirmWorkspaceExit,
          path: '/loading',
          builder: (_, _) =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
        GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
        GoRoute(path: '/signup', builder: (_, _) => const SignupPage()),
        GoRoute(
          path: '/college-administration',
          builder: (_, _) => const EnrollmentApprovalsPage(platform: true),
        ),
        GoRoute(
          path: '/enrollment-approvals',
          builder: (_, _) => const EnrollmentApprovalsPage(),
        ),
        ShellRoute(
          builder: (_, state, child) =>
              AppShell(path: state.uri.path, child: child),
          routes: [
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/pool-drives',
              builder: (_, _) => const PoolWorkspace(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/external-students',
              builder: (_, _) => const PoolWorkspace(mode: 'external'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/pool-applications',
              builder: (_, _) => const PoolWorkspace(mode: 'applications'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/pool-pipeline',
              builder: (_, _) => const PoolWorkspace(mode: 'pipeline'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/pool-analytics',
              builder: (_, _) => const PoolWorkspace(mode: 'analytics'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms',
              builder: (_, _) => const PoolWorkspace(mode: 'forms'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/published',
              builder: (_, _) => const PoolWorkspace(mode: 'published'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/templates',
              builder: (_, _) => const PoolWorkspace(mode: 'templates'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/responses',
              builder: (_, _) => const PoolWorkspace(mode: 'responses'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/analytics',
              builder: (_, _) => const PoolWorkspace(mode: 'form-analytics'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/campaigns',
              builder: (_, _) => const PoolWorkspace(mode: 'campaigns'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/forms/builder',
              builder: (_, _) => const PoolBuilderEntry(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/career-preparation/:module',
              builder: (_, s) => CareerPreparationPage(
                key: ValueKey(s.uri.path),
                module: s.pathParameters['module']!,
              ),
            ),
            GoRoute(path: '/', builder: (_, _) => const Dashboard()),
            GoRoute(
              path: '/hiring',
              builder: (_, _) => const HiringDrivesPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/grid-performance',
              builder: (_, _) => const GridPerformancePage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/grids/:module',
              builder: (_, s) => EnterpriseModulePage(
                key: ValueKey(s.uri.path),
                module: s.pathParameters['module']!,
                initialQuery: {
                  if (s.uri.queryParameters['record'] != null)
                    'filters': {
                      'field': 'id',
                      'operator': 'eq',
                      'value': s.uri.queryParameters['record'],
                    },
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/students',
              builder: (_, s) => StudentDirectoryPage(
                urlState: s.uri.queryParameters['state'],
                routePath: '/workflows/students',
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/companies',
              builder: (_, _) => const CompanyDirectoryPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/academics',
              builder: (_, _) => const AcademicReviewPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/jobs',
              builder: (_, _) => const JobsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/contacts',
              builder: (_, _) => const ContactsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/drives',
              builder: (_, _) => const DrivesPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/applications',
              builder: (_, _) => const LifecycleApplicationsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/interviews',
              builder: (_, _) => const InterviewWorkspace(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/attendance',
              builder: (_, _) => const InterviewWorkspace(mode: 'attendance'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/offers',
              builder: (_, _) => const OfferWorkspace(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/shortlists',
              builder: (_, _) => const ShortlistsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/reports',
              builder: (_, _) => const OperationalReportsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/workflows/eligibility/:id',
              builder: (_, s) => EligibleStudentsPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
              ),
            ),

            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/students',
              builder: (_, s) => StudentDirectoryPage(
                urlState: s.uri.queryParameters['state'],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/students/add',
              builder: (_, s) =>
                  StudentIntakePage(draftId: s.uri.queryParameters['draft']),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/academics',
              builder: (_, _) =>
                  const EnterpriseModulePage(module: 'academics'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/students/:id',
              builder: (_, state) => Student360Page(
                key: ValueKey(state.uri.path),
                id: state.pathParameters['id']!,
                returnTo: state.uri.queryParameters['returnTo'],
                initialSection: studentInitialSection(state.uri),
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/companies',
              builder: (_, state) => CRMWorkspace(
                kind: 'companies',
                initialId: state.uri.queryParameters['selected'],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/companies/discover',
              builder: (_, state) =>
                  CompanyDiscoveryPage(initialQuery: state.uri.queryParameters),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/companies/prospects',
              builder: (_, state) => CompanyDiscoveryPage(
                saved: true,
                initialQuery: state.uri.queryParameters,
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/companies/prospects/:id',
              builder: (_, state) => ProspectDetailsPage(
                key: ValueKey(state.uri.path),
                id: state.pathParameters['id']!,
                returnTo: state.uri.queryParameters['returnTo'],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/settings/integrations/company-discovery',
              builder: (_, state) => const DiscoveryIntegrationsPage(),
            ),
            GoRoute(
              path: '/companies/recruiters/discover',
              onExit: confirmWorkspaceExit,
              builder: (_, state) => RecruiterDiscoveryPage(
                initialQuery: state.uri.queryParameters,
              ),
            ),
            GoRoute(
              path: '/companies/recruiters/prospects',
              onExit: confirmWorkspaceExit,
              builder: (_, state) => RecruiterDiscoveryPage(
                saved: true,
                initialQuery: state.uri.queryParameters,
              ),
            ),
            GoRoute(
              path: '/companies/recruiters/prospects/:id',
              onExit: confirmWorkspaceExit,
              builder: (_, state) => RecruiterProspectPage(
                key: ValueKey(state.uri.path),
                id: state.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/settings/integrations/contact-discovery',
              onExit: confirmWorkspaceExit,
              builder: (_, state) => const RecruiterIntegrationsPage(),
            ),
            GoRoute(
              path: '/placement/outreach',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => OutreachPage(query: s.uri.queryParameters),
            ),
            GoRoute(
              path: '/placement/outreach/:id',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => OutreachDetailPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
                tab: s.uri.queryParameters['tab'],
              ),
            ),
            GoRoute(
              path: '/placement/follow-ups',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => const OutreachPage(mode: 'followups'),
            ),
            GoRoute(
              path: '/companies/watchlists',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => const OutreachPage(mode: 'watchlists'),
            ),
            GoRoute(
              path: '/placement/analytics',
              onExit: confirmWorkspaceExit,
              builder: (_, s) =>
                  OutreachPage(mode: 'analytics', query: s.uri.queryParameters),
            ),
            GoRoute(
              path: '/settings/integrations/communications',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => const OutreachPage(mode: 'integrations'),
            ),
            GoRoute(
              path: '/placement/intelligence',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => const PlacementIntelligencePage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/placement/resumes',
              builder: (_, state) => ResumeAnalyzerPage(
                initialSearch: state.uri.queryParameters['q'] ?? '',
                documentId: state.uri.queryParameters['document'],
              ),
            ),
            GoRoute(
              path: '/placement/requirements',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => PlacementIntelligencePage(
                mode: 'requirements',
                query: s.uri.queryParameters,
              ),
            ),
            GoRoute(
              path: '/placement/requirements/:id',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => RequirementMatchingPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/companies/fit',
              onExit: confirmWorkspaceExit,
              builder: (_, s) => PlacementIntelligencePage(
                mode: 'fit',
                query: s.uri.queryParameters,
              ),
            ),
            GoRoute(
              path: '/settings/placement-matching',
              onExit: confirmWorkspaceExit,
              builder: (_, s) =>
                  const PlacementIntelligencePage(mode: 'settings'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/companies/:id',
              builder: (_, state) => Company360Page(
                key: ValueKey(state.uri.path),
                id: state.pathParameters['id']!,
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/setup',
              builder: (_, _) => const CollegeSetupPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/settings',
              builder: (_, _) => const SettingsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/settings/student360',
              builder: (_, _) => const Student360Tools(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/operational-imports',
              builder: (_, _) => const OperationalImportsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/analytics',
              builder: (_, _) => const PlacementAnalyticsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/custom-reports',
              builder: (_, _) => const CustomReportBuilderPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/reports',
              builder: (_, s) => OperationalReportsPage(
                initialReport: s.uri.queryParameters['report'] ?? 'company',
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/rounds',
              builder: (_, s) => InterviewWorkspace(
                mode: 'rounds',
                initialDrive: s.uri.queryParameters['drive'],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/interviews',
              builder: (_, s) => EnterpriseModulePage(
                module: 'interviews',
                initialQuery: {
                  if (s.uri.queryParameters['drive'] != null)
                    'drive_id': s.uri.queryParameters['drive'],
                  if (s.uri.queryParameters['round'] != null)
                    'round_id': s.uri.queryParameters['round'],
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/attendance',
              builder: (_, s) => EnterpriseModulePage(
                module: 'attendance',
                initialQuery: {
                  if (s.uri.queryParameters['drive'] != null)
                    'drive_id': s.uri.queryParameters['drive'],
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/offers',
              builder: (_, state) => EnterpriseModulePage(
                module: 'offers',
                initialQuery: {
                  if (state.uri.queryParameters['status'] != null)
                    'filters': {
                      'field': 'status',
                      'operator': 'eq',
                      'value': state.uri.queryParameters['status'],
                    },
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/communications',
              builder: (_, _) => const CommunicationWorkspace(),
            ),
            GoRoute(
              path: '/communications/manage',
              builder: (_, _) => const CommunicationCenter(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/notifications',
              builder: (_, _) => const NotificationInbox(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/account-security',
              builder: (_, _) => const AccountSecurityPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/communications/drafts',
              builder: (_, _) => const CommunicationDraftsPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/policies',
              builder: (_, _) => const PlacementPoliciesPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/timeline',
              builder: (_, _) => PageContent(
                children: [
                  const Heading(
                    'My placement timeline',
                    'Your recruitment journey across companies and drives.',
                  ),
                  PlacementTimeline(studentId: api.user?['student_id'] ?? ''),
                ],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/jobs',
              builder: (_, _) => const EnterpriseModulePage(module: 'jobs'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/contacts',
              builder: (_, state) => CRMWorkspace(
                kind: 'contacts',
                companyId: state.uri.queryParameters['company'],
                initialId: state.uri.queryParameters['selected'],
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/follow-ups',
              builder: (_, _) => const CRMWorkspace(kind: 'follow-ups'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/drives',
              builder: (_, _) => const EnterpriseModulePage(module: 'drives'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/drives/new',
              builder: (_, _) => const DriveWizard(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/drives/:id',
              builder: (_, s) => DriveOperationsPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(path: '/criteria', builder: (_, _) => const CriteriaPage()),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/criteria/:id',
              builder: (_, s) => CriteriaPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/eligibility/:id',
              builder: (_, s) => EligibleStudentsPage(
                key: ValueKey(s.uri.path),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/shortlists',
              builder: (_, _) =>
                  const EnterpriseModulePage(module: 'shortlists'),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/exports',
              builder: (_, s) => OperationsExportPage(
                ruleId: s.uri.queryParameters['rule'],
                shortlistId: s.uri.queryParameters['shortlist'],
                studentIds: (s.uri.queryParameters['students'] ?? '')
                    .split(',')
                    .where((s) => s.isNotEmpty)
                    .toList(),
                filters: {
                  if (s.uri.queryParameters['filter'] != null)
                    'expression': jsonDecode(s.uri.queryParameters['filter']!),
                  for (final key in ['q', 'department', 'batch'])
                    key: s.uri.queryParameters[key] ?? '',
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/quizzes',
              builder: (_, _) => QuizPage(
                officer: api.can('admin.write'),
                request: (path, body) => api.request('/auth/quizzes$path',
                    method: body == null ? 'GET' : 'POST', data: body,
                    responseType: path.split('?').first.endsWith('.xlsx')
                        ? ResponseType.bytes : null),
                onActivity: (key, active) {
                  if (active) {
                    workspaceDrafts[key] = (dirty: () => true, busy: () => false);
                  } else {
                    workspaceDrafts.remove(key);
                  }
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/calendar',
              builder: (_, _) => const RecruitmentCalendar(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/opportunities',
              builder: (_, _) => const OpportunitiesPage(),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/applications',
              builder: (_, state) => EnterpriseModulePage(
                module: 'applications',
                initialQuery: {
                  if (state.uri.queryParameters['status'] != null)
                    'filters': {
                      'field': 'status',
                      'operator': 'eq',
                      'value': state.uri.queryParameters['status'],
                    },
                },
              ),
            ),
            GoRoute(
              onExit: confirmWorkspaceExit,
              path: '/upcoming/:module',
              builder: (_, state) => UpcomingPage(
                key: ValueKey(state.uri.path),
                module: state.pathParameters['module']!,
              ),
            ),
          ],
        ),
      ],
    );
    api.restore();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Career Hub · PlacementOfficer',
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    builder: (context, child) => Theme(
      data: productivityTheme(
        Theme.of(context),
        MediaQuery.sizeOf(context).width,
      ),
      child: FocusTraversalGroup(
        // Keep keyboard order stable while routes and retained tabs mount.
        // Geometric reading-order traversal can inspect unlaid-out boxes.
        policy: WidgetOrderTraversalPolicy(),
        child: Column(
          children: [
            ValueListenableBuilder<Map<String, dynamic>?>(
              valueListenable: api.uploadState,
              builder: (context, state, _) {
                if (state == null) return const SizedBox.shrink();
                final failed = state['state'] == 'failed';
                return Material(
                  color: failed
                      ? const Color(0xFFFFEBEE)
                      : const Color(0xFFE8F5E9),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                failed
                                    ? '${state['error']}'
                                    : state['state'] == 'success'
                                    ? 'Upload saved successfully'
                                    : state['state'] == 'saving'
                                    ? 'Saving attachment...'
                                    : 'Uploading attachment...',
                              ),
                            ),
                            if (failed && api.retryUpload != null)
                              TextButton(
                                onPressed: () async {
                                  try {
                                    await api.retryUpload!();
                                  } catch (_) {}
                                },
                                child: const Text('Retry'),
                              ),
                            if (failed || state['state'] == 'success')
                              IconButton(
                                tooltip: 'Dismiss',
                                onPressed: () {
                                  api.retryUpload = null;
                                  api.uploadState.value = null;
                                },
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                        if (state['state'] == 'uploading' ||
                            state['state'] == 'saving')
                          LinearProgressIndicator(
                            value: state['state'] == 'saving'
                                ? null
                                : state['progress'] as double?,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            Expanded(child: child!),
            if (!UiLayout.mobile(context))
              Material(
                color: Colors.white,
                child: SafeArea(
                  top: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Color(0xFFE5EAF3))),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        const Text(
                          'Developed by Indian Servers Pvt Ltd.',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        TextButton(
                          onPressed: () => branding_links.launchUrl(
                            Uri.parse('https://www.IndianServers.com'),
                            mode: branding_links.LaunchMode.externalApplication,
                          ),
                          child: const Text('www.IndianServers.com'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    theme: ThemeData(
      useMaterial3: true,
      extensions: const [PlacementDesignTokens()],
      colorScheme: ColorScheme.fromSeed(seedColor: blue, surface: Colors.white)
          .copyWith(
            secondary: const Color(0xFF7952CB),
            error: const Color(0xFFC63D4E),
          ),
      scaffoldBackgroundColor: const Color(0xFFF4F6FB),
      fontFamily: 'CampusCondensed',
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w700,
          color: navy,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: navy,
        ),
        bodyMedium: TextStyle(fontSize: 13, color: navy),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 11,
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
      filledButtonTheme: FilledButtonThemeData(style: CampusButtons.primary()),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: CampusButtons.primary(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: CampusButtons.secondary(),
      ),
      textButtonTheme: TextButtonThemeData(style: CampusButtons.text()),
      iconButtonTheme: IconButtonThemeData(style: CampusButtons.icon()),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 400),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: navy,
        ),
        dataTextStyle: const TextStyle(fontSize: 13, color: navy),
        dataRowMinHeight: 48,
        dataRowMaxHeight: 72,
        headingRowColor: const WidgetStatePropertyAll(Color(0xFFF1F5FC)),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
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

void toast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      showCloseIcon: true,
      duration: const Duration(seconds: 4),
    ),
  );
}
