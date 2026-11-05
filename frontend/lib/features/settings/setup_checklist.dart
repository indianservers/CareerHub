part of '../../main.dart';

class CollegeSetupPage extends StatelessWidget {
  const CollegeSetupPage({super.key});
  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    padding: EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          'Complete college setup',
          'Finish the mandatory settings before starting placement operations.',
        ),
        CollegeSetupChecklist(),
      ],
    ),
  );
}

class CollegeSetupChecklist extends StatefulWidget {
  const CollegeSetupChecklist({super.key});
  @override
  State<CollegeSetupChecklist> createState() => _CollegeSetupChecklistState();
}

class _CollegeSetupChecklistState extends State<CollegeSetupChecklist> {
  int revision = 0;
  bool busy = false;
  String? error;
  Future<void> check({bool continueToWorkspace = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final state = await api.refreshSetupStatus();
      if (!mounted) return;
      setState(() {
        revision++;
      });
      if (continueToWorkspace && state['complete'] == true) {
        context.go('/');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('college-checklist-$revision'),
    path: '/v1/system/setup-checklist',
    builder: (data, _) => Panel(
      'Mandatory completion checklist',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${data['completed']} of ${data['total']} completed · ${data['percent']}%',
          ),
          const SizedBox(height: 12),
          Semantics(
            container: true,
            child: LinearProgressIndicator(
              semanticsLabel: 'College setup completion',
              value: (data['completed'] as num) / (data['total'] as num),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            data['complete'] == true
                ? 'Your college is ready for placement operations.'
                : 'Placement operations are locked until every mandatory item is complete. Progress is checked from your saved settings.',
          ),
          if (data['can_manage'] != true)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Ask your college placement officer to complete these settings.',
              ),
            ),
          for (final item in data['items'])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item['complete'] == true
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: item['complete'] == true ? Colors.green : null,
              ),
              title: Text(item['title']),
              subtitle: Text(
                item['complete'] == true ? 'Completed' : item['detail'],
              ),
              trailing: data['can_manage'] == true
                  ? TextButton(
                      onPressed: () => context.go(item['settings_url']),
                      child: Text(
                        item['complete'] == true ? 'Review' : 'Configure',
                      ),
                    )
                  : null,
            ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (busy)
            Semantics(
              container: true,
              child: const LinearProgressIndicator(
                semanticsLabel: 'Checking college setup',
              ),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => check(),
                icon: const Icon(Icons.refresh),
                label: const Text('Check again'),
              ),
              FilledButton.icon(
                onPressed: busy || data['complete'] != true
                    ? null
                    : () => check(continueToWorkspace: true),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Start placement operations'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class CollegeAcademicYearPanel extends StatefulWidget {
  final VoidCallback onChanged;
  const CollegeAcademicYearPanel({super.key, required this.onChanged});
  @override
  State<CollegeAcademicYearPanel> createState() =>
      _CollegeAcademicYearPanelState();
}

class _CollegeAcademicYearPanelState extends State<CollegeAcademicYearPanel> {
  int revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('academic-year-$revision'),
    path: '/v1/system/setup-checklist',
    builder: (data, _) {
      final year = data['academic_year'];
      return Panel(
        'Current academic year',
        trailing: data['can_manage'] == true
            ? TextButton.icon(
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text(year == null ? 'Set academic year' : 'Change'),
                onPressed: () async {
                  final start = year?['start_year'] ?? DateTime.now().year;
                  if (await showEditor(
                    context,
                    'Current academic year',
                    const [
                      FieldSpec(
                        'start_year',
                        'Start year',
                        type: 'number',
                        required: true,
                      ),
                      FieldSpec(
                        'end_year',
                        'End year',
                        type: 'number',
                        required: true,
                      ),
                    ],
                    {
                      'start_year': start,
                      'end_year': year?['end_year'] ?? start + 1,
                    },
                    (values) => api.request(
                      '/v1/system/academic-year',
                      method: 'PUT',
                      data: {
                        ...values,
                        'expected_version': data['academic_year_version'],
                      },
                    ),
                  )) {
                    if (!mounted) return;
                    setState(() {
                      revision++;
                    });
                    widget.onChanged();
                    await api.refreshSetupStatus();
                  }
                },
              )
            : null,
        child: Text(
          year == null
              ? 'Required: choose the academic year for your placement office. This is separate from a student admission/graduation batch.'
              : '${year['start_year']}–${year['end_year']}',
        ),
      );
    },
  );
}
