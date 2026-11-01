part of '../../main.dart';

/// A single starting point for both campus hiring workflows.
class HiringDrivesPage extends StatelessWidget {
  const HiringDrivesPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Text(
            'Hiring Drives',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            'Choose a drive type, then open a drive to manage its hiring process.',
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<String>(
            tooltip: 'Hiring tools',
            onSelected: (path) => context.go(path),
            itemBuilder: (_) => [
              for (final d in workspaceDestinations().where(
                (d) => {
                  '/forms',
                  '/forms/builder',
                  '/forms/responses',
                  '/forms/templates',
                  '/forms/campaigns',
                  '/forms/published',
                  '/applications',
                  '/pool-applications',
                  '/pool-pipeline',
                  '/criteria',
                  '/shortlists',
                  '/interviews',
                  '/workflows/interviews',
                  '/rounds',
                  '/attendance',
                  '/offers',
                  '/grids/joining',
                  '/grids/results',
                  '/placement/resumes',
                }.contains(d.$3),
              ))
                PopupMenuItem(value: d.$3, child: Text(d.$1)),
            ],
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Hiring tools ▾'),
            ),
          ),
        ),
        const TabBar(
          tabs: [
            Tab(text: 'Regular campus'),
            Tab(text: 'Pool campus · multiple colleges'),
          ],
        ),
        const Expanded(
          child: TabBarView(children: [DrivesPage(), PoolWorkspace()]),
        ),
      ],
    ),
  );
}
