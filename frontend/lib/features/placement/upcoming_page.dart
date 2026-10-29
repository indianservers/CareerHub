part of '../../main.dart';

class UpcomingPage extends StatelessWidget {
  final String module;
  const UpcomingPage({super.key, required this.module});
  @override
  Widget build(BuildContext context) => PageContent(
    children: [
      Heading(
        module,
        module == 'Academics'
            ? 'Academic records are available inside each student profile.'
            : 'Planned for the recruitment workflow phase.',
      ),
      Panel(
        module,
        child: Empty(
          module == 'Academics'
              ? 'Open a student’s academic profile'
              : 'Upcoming module',
          module == 'Academics'
              ? 'Manage qualifications, semesters, verification and backlog history from Students → Academics.'
              : 'This feature is not available in Phase 1.',
          icon: module == 'Academics'
              ? Icons.menu_book_outlined
              : Icons.work_outline,
        ),
      ),
      if (module == 'Academics')
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: FilledButton(
            onPressed: () => context.go('/students'),
            child: const Text('Open student directory'),
          ),
        ),
    ],
  );
}
