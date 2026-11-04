part of '../../main.dart';

const crmRoot = '/v1/crm';
const crmInk = Color(0xFF0D2145),
    crmAccent = Color(0xFF0962FF),
    crmLine = Color(0xFFE1E8F4),
    crmMuted = Color(0xFF596A82);
String crmLabel(dynamic value) =>
    value == null || '$value'.isEmpty ? 'Not available' : '$value';
String crmTime(dynamic row, String key) =>
    row?['display_times']?[key] ??
    (row?[key] == null ? 'Not available' : '${row[key]}');
String crmInitials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((x) => x.isNotEmpty)
    .take(2)
    .map((x) => x[0])
    .join()
    .toUpperCase();
Widget crmBox(
  Widget child, {
  EdgeInsets padding = const EdgeInsets.all(16),
  Color color = Colors.white,
}) => Material(
  color: color,
  shape: RoundedRectangleBorder(
    side: const BorderSide(color: crmLine),
    borderRadius: BorderRadius.circular(10),
  ),
  child: Padding(padding: padding, child: child),
);
Widget crmBadge(String text, {Color color = const Color(0xFF087A4B)}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Segoe UI',
          color: badgeInk(color),
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
Widget crmAvatar(String name, {bool company = false, double size = 42}) {
  const palette = [
    crmAccent,
    Color(0xFF7655DA),
    Color(0xFF08A3AD),
    Color(0xFFD52E72),
    Color(0xFFE4A012),
    Color(0xFF5864CF),
  ];
  final color =
      palette[name.codeUnits.fold<int>(0, (a, b) => a + b) % palette.length];
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: company ? color : color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(company ? 8 : size / 2),
    ),
    child: Text(
      crmInitials(name),
      style: TextStyle(
        fontFamily: 'Segoe UI',
        color: company ? Colors.white : color,
        fontSize: size * .35,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

Widget crmTabs(
  List<String> titles,
  int selected,
  ValueChanged<int> change, {
  bool compact = false,
}) => Container(
  decoration: const BoxDecoration(
    border: Border(bottom: BorderSide(color: crmLine)),
  ),
  child: Row(
    children: [
      for (int i = 0; i < titles.length; i++)
        Flexible(
          fit: compact ? FlexFit.loose : FlexFit.tight,
          child: InkWell(
            onTap: () => change(i),
            child: Container(
              width: compact ? 120 : null,
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: i == selected ? crmAccent : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Text(
                titles[i],
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 12,
                  color: i == selected ? crmAccent : crmMuted,
                  fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
    ],
  ),
);
Widget crmButton(
  String label,
  IconData icon,
  VoidCallback? action, {
  bool primary = false,
}) => primary
    ? FilledButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 17),
        label: Text(label),
      )
    : OutlinedButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 17),
        label: Text(label),
      );

List<FieldSpec> crmContactFields(dynamic catalog) => [
  ...hrOperationFields,
  const FieldSpec('reporting_to', 'Reporting to (optional)'),
  const FieldSpec('availability', 'Availability / preferred time'),
  const FieldSpec('alternate_email', 'Alternate email'),
  const FieldSpec('office_phone', 'Office phone'),
  const FieldSpec('extension', 'Extension'),
  const FieldSpec('linkedin_url', 'LinkedIn URL'),
  const FieldSpec('tags', 'Tags (comma separated)'),
  const FieldSpec('notes', 'Notes', type: 'multiline'),
  FieldSpec(
    'assigned_owner_id',
    'Assigned owner',
    options: {for (final u in catalog?['users'] ?? []) u['id']: u['name']},
  ),
];

class CRMWorkspace extends StatefulWidget {
  final String kind;
  final String? initialId, companyId;
  const CRMWorkspace({
    super.key,
    required this.kind,
    this.initialId,
    this.companyId,
  });
  @override
  State<CRMWorkspace> createState() => _CRMWorkspaceState();
}

class _CRMWorkspaceState extends State<CRMWorkspace> {
  Future<void> openLink(String url) async {
    try {
      await openCrmLink(url);
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  static final _companyMemories = Expando<Map<String, dynamic>>();
  Map<String, dynamic> get companyMemory {
    final sessions = _companyMemories[api] ??= <String, dynamic>{};
    final identity = '${api.user?['institution_id']}:${api.user?['id']}';
    return sessions.putIfAbsent(identity, () => <String, dynamic>{})
        as Map<String, dynamic>;
  }

  final contactKeys = <String, GlobalKey<_CompanyHRContactCardState>>{};
  bool get contactDirty =>
      contactKeys.values.any((key) => key.currentState?.dirty == true);
  bool get contactBusy =>
      contactKeys.values.any((key) => key.currentState?.busy == true);
  String contactSearch = '';
  final contactSearchController = TextEditingController();
  double companyListShare = .60;
  StateSetter? refreshDetail;
  void updateDetail(VoidCallback change) {
    setState(change);
    refreshDetail?.call(() {});
  }

  void rememberCompany() {
    if (company) {
      companyMemory.addAll({
        'selected': selectedId,
        'tab': detailTab,
        'share': companyListShare,
        'filters': Map<String, dynamic>.from(state),
      });
    }
  }

  final scaffold = GlobalKey<ScaffoldState>();
  final search = TextEditingController();
  final selected = <String>{};
  GlobalKey<_CRMCallFormState> callKey = GlobalKey<_CRMCallFormState>();
  GlobalKey<_CRMFollowQuickFormState> followKey =
      GlobalKey<_CRMFollowQuickFormState>();
  Future<bool> guardCall() async {
    if (saving || contactBusy) {
      toast(context, 'Wait for the contact to finish saving.');
      return false;
    }
    if (!contactDirty &&
        callKey.currentState?.dirty != true &&
        followKey.currentState?.dirty != true) {
      return true;
    }
    final yes = await showDialog<bool>(
      context: scaffold.currentContext ?? context,
      builder: (c) => AlertDialog(
        title: const Text('Discard unsaved CRM details?'),
        content: const Text(
          'Save the contact, call or follow-up draft, or discard it to continue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      setState(() {
        callKey = GlobalKey<_CRMCallFormState>();
        followKey = GlobalKey<_CRMFollowQuickFormState>();
        for (final key in contactKeys.values) {
          key.currentState?.cancelEditing();
        }
      });
    }
    return yes == true;
  }

  Future<void> navigate(String path) async {
    if (await guardCall() && mounted) {
      if (detailDialogOpen) {
        Navigator.of(
          scaffold.currentContext ?? context,
          rootNavigator: true,
        ).pop();
        detailDialogOpen = false;
      }
      if (mounted) context.go(path);
    }
  }

  Map<String, dynamic> state = {
    'page': 1,
    'size': 6,
    'sort': 'name',
    'view': 'list',
  };
  dynamic result, catalog, summary, detail, queue, history;
  String followSearch = '';
  String? error, selectedId;
  bool loading = true, saving = false;
  bool initialDetailOpened = false;
  bool detailDialogOpen = false;
  int detailTab = 0, mainTab = 0, followTab = 0, generation = 0, queuePage = 1;
  Timer? debounce;
  CancelToken? cancel;
  String get kind => widget.kind == 'follow-ups' ? 'contacts' : widget.kind;
  bool get company => kind == 'companies';
  double get desktopWidth => company ? 1200 : 1440;
  bool get followPage => widget.kind == 'follow-ups';
  List<String> get extraContactColumns => company
      ? [
          'headquarters',
          'sector',
          'company_size',
          'primary_hr',
          'primary_hr_email',
          'primary_hr_phone',
          'contact_email',
          'contact_phone',
        ]
      : [
          'designation',
          'department',
          'official_email',
          'business_phone',
          'reporting_to',
          'availability',
        ];
  bool visible(String key) =>
      ((state['columns'] as List?) ??
              (company
                  ? [
                      'contacts',
                      'hiring',
                      'primary_hr',
                      'primary_hr_email',
                      'primary_hr_phone',
                      'last_activity',
                      'next_follow_up',
                    ]
                  : [
                      'company',
                      'official_email',
                      'business_phone',
                      'last_activity',
                      'next_follow_up',
                    ]))
          .contains(key);
  List<dynamic> get rows => result?['items'] ?? [];
  String get title => followPage
      ? 'Follow-ups'
      : company
      ? 'Company Management'
      : 'HR Contact Manager';
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (
      dirty: () =>
          contactDirty ||
          callKey.currentState?.dirty == true ||
          followKey.currentState?.dirty == true,
      busy: () =>
          saving ||
          contactBusy ||
          callKey.currentState?.busy == true ||
          followKey.currentState?.busy == true,
    );
    selectedId =
        widget.initialId ??
        (company ? companyMemory['selected'] as String? : null);
    if (company) {
      if (companyMemory['filters'] is Map) {
        state = Map<String, dynamic>.from(companyMemory['filters']);
        search.text = '${state['q'] ?? ''}';
      }
      detailTab = companyMemory['tab'] as int? ?? 0;
      companyListShare = companyMemory['share'] as double? ?? .60;
    }
    if (widget.companyId != null) state['company_id'] = widget.companyId;
    load();
  }

  @override
  void didUpdateWidget(CRMWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialId != widget.initialId && widget.initialId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || !await guardCall() || !mounted) return;
        callKey = GlobalKey<_CRMCallFormState>();
        followKey = GlobalKey<_CRMFollowQuickFormState>();
        await selectRow(widget.initialId!, show: false);
      });
    }
    if (oldWidget.companyId != widget.companyId) {
      widget.companyId == null
          ? state.remove('company_id')
          : state['company_id'] = widget.companyId;
      fetch();
    }
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    debounce?.cancel();
    cancel?.cancel();
    search.dispose();
    contactSearchController.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!api.can('companies.read')) {
      setState(() => loading = false);
      return;
    }
    try {
      final values = await Future.wait([
        api.request('$crmRoot/catalog'),
        api.request('$crmRoot/summary'),
      ]);
      if (!mounted) return;
      setState(() {
        catalog = values[0];
        summary = values[1];
      });
      await fetch();
      await loadQueue();
      if (mounted && widget.initialId != null && !initialDetailOpened) {
        initialDetailOpened = true;
        await selectRow(widget.initialId!, show: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> fetch() async {
    final ticket = ++generation;
    cancel?.cancel();
    cancel = CancelToken();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final values = await api.request(
        '$crmRoot/$kind/query',
        method: 'POST',
        data: state,
        cancelToken: cancel,
      );
      if (!mounted || ticket != generation) return;
      setState(() {
        result = values;
        loading = false;
      });
      if (selectedId == null && rows.isNotEmpty) selectedId = rows.first['id'];
      if (selectedId != null) await selectRow(selectedId!, show: false);
    } catch (e) {
      if (mounted &&
          ticket == generation &&
          !(e is DioException && e.type == DioExceptionType.cancel)) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> loadQueue({int page = 1}) async {
    try {
      final values = await api.request(
        '$crmRoot/follow-ups?bucket=${['today', 'upcoming', 'completed', 'overdue'][followTab]}&size=100&page=$page',
      );
      if (mounted) {
        setState(() {
          queue = values;
          queuePage = page;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> reload() async {
    await load();
  }

  void filter(String key, dynamic value) {
    setState(() {
      if (value == null || value == '') {
        state.remove(key);
      } else {
        state[key] = value;
      }
      state['page'] = 1;
    });
    if (configuringFilters) {
      refreshFilterPanel?.call(() {});
      return;
    }
    fetch();
  }

  bool configuringFilters = false;
  StateSetter? refreshFilterPanel;
  Future<void> openPhoneFilters() async {
    final original = Map<String, dynamic>.from(jsonDecode(jsonEncode(state)));
    final originalSearch = search.text;
    debounce?.cancel();
    configuringFilters = true;
    final applied = await showResponsivePanel<bool>(
      context: context,
      title: company ? 'Company filters' : 'Contact filters',
      body: (_) => StatefulBuilder(
        builder: (panel, refresh) {
          refreshFilterPanel = refresh;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: filters(full: true),
          );
        },
      ),
      actions: (panel) => [
        TextButton(
          onPressed: () {
            setState(() {
              state = {
                'page': 1,
                'size': original['size'] ?? 25,
                'sort': original['sort'] ?? 'name',
                'view': original['view'] ?? 'list',
              };
              search.clear();
            });
            refreshFilterPanel?.call(() {});
          },
          child: const Text('Clear'),
        ),
        FilledButton(
          onPressed: () {
            debounce?.cancel();
            if (search.text.isEmpty) {
              state.remove('q');
            } else {
              state['q'] = search.text;
            }
            Navigator.pop(panel, true);
          },
          child: const Text('Apply filters'),
        ),
      ],
    );
    configuringFilters = false;
    refreshFilterPanel = null;
    debounce?.cancel();
    if (!mounted) return;
    if (applied == true) {
      state['page'] = 1;
      await fetch();
    } else {
      setState(() {
        state = original;
        search.text = originalSearch;
      });
    }
  }

  Future<void> selectRow(String id, {bool show = true}) async {
    if (show && id != selectedId) {
      if (!await guardCall()) return;
      callKey = GlobalKey<_CRMCallFormState>();
      followKey = GlobalKey<_CRMFollowQuickFormState>();
    }
    if (selectedId != id) {
      contactSearch = '';
      contactSearchController.clear();
      contactKeys.clear();
    }
    selectedId = id;
    try {
      final value = await api.request('$crmRoot/$kind/$id');
      if (!mounted || selectedId != id) return;
      updateDetail(() => detail = value);
      rememberCompany();
      if (show && MediaQuery.sizeOf(context).width < desktopWidth) {
        detailDialogOpen = true;
        try {
          await showDialog<void>(
            context: scaffold.currentContext ?? context,
            builder: (c) => StatefulBuilder(
              builder: (c, refresh) {
                refreshDetail = refresh;
                return Dialog.fullscreen(
                  child: Scaffold(
                    appBar: AppBar(
                      title: Text(
                        company ? 'Company details' : 'Contact details',
                      ),
                    ),
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: detailPanel(),
                    ),
                  ),
                );
              },
            ),
          );
        } finally {
          refreshDetail = null;
          detailDialogOpen = false;
        }
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> action(Future<void> Function() work) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await work();
      if (mounted) {
        toast(context, 'Saved successfully.');
        await reload();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> saveCompanyContact(
    dynamic contact,
    Map<String, dynamic> changes,
  ) async {
    updateDetail(() => saving = true);
    try {
      await api.request(
        '$crmRoot/contacts/${contact['id']}',
        method: 'PATCH',
        data: {
          'company_id': contact['company_id'] ?? detail['id'],
          'full_name': contact['full_name'],
          'expected_version': contact['record_version'],
          ...changes,
        },
      );
      await reload();
    } finally {
      if (mounted) updateDetail(() => saving = false);
    }
  }

  Future<void> adjacentCompany(int direction) async {
    if (!await guardCall() || !mounted) return;
    final index = rows.indexWhere((r) => r['id'] == selectedId);
    final next = index + direction;
    if (index >= 0 && next >= 0 && next < rows.length) {
      await selectRow(rows[next]['id'], show: false);
    } else {
      final page = (state['page'] as int? ?? 1) + direction;
      if (page < 1 ||
          (direction > 0 &&
              (state['page'] as int? ?? 1) * (state['size'] as int? ?? 6) >=
                  (result?['total'] ?? 0))) {
        return;
      }
      selectedId = null;
      state['page'] = page;
      await fetch();
      if (direction < 0 && rows.isNotEmpty) {
        await selectRow(rows.last['id'], show: false);
      }
    }
  }

  Widget companyPaneControl() => Row(
    children: [
      const Text('Pane widths', style: TextStyle(fontSize: 11)),
      Expanded(
        child: Slider(
          value: companyListShare,
          min: .50,
          max: .65,
          label: 'Company list ${(companyListShare * 100).round()}%',
          semanticFormatterCallback: (v) =>
              'Company list ${(v * 100).round()} percent',
          onChanged: (v) {
            setState(() => companyListShare = v);
            rememberCompany();
          },
        ),
      ),
      IconButton(
        tooltip: 'Reset pane widths',
        icon: const Icon(Icons.restart_alt, size: 18),
        onPressed: () {
          setState(() => companyListShare = .60);
          rememberCompany();
        },
      ),
    ],
  );

  Future<void> editCompany([dynamic initial]) async {
    final entryCatalog = await api.request('/catalog');
    if (!mounted) return;
    final industries = masterRecords(
      entryCatalog,
      'roles',
    ).map((r) => '${r['industry']}').toSet();
    final fields = [
      for (final field in companyOperationFields)
        field.key == 'industry' && industries.isNotEmpty
            ? FieldSpec(
                'industry',
                'Industry',
                required: true,
                options: {
                  for (final value in industries) value: value,
                  if (initial?['industry'] != null)
                    initial['industry']: initial['industry'],
                },
              )
            : field,
      const FieldSpec('description', 'Description', type: 'multiline'),
      const FieldSpec('contact_email', 'Company email'),
      const FieldSpec('contact_phone', 'Company phone'),
      const FieldSpec('city', 'City'),
      const FieldSpec('state', 'State / province'),
      const FieldSpec('country', 'Country'),
      const FieldSpec('postal_code', 'Postal / ZIP code'),
      const FieldSpec('address', 'Address / locations', type: 'multiline'),
      const FieldSpec(
        'hiring_status',
        'Hiring status',
        options: {
          'active_hiring': 'Active hiring',
          'closed': 'Closed',
          'unknown': 'Not recorded',
        },
      ),
      const FieldSpec('tags', 'Tags (comma separated)'),
      const FieldSpec('notes', 'Notes', type: 'multiline'),
      FieldSpec(
        'relationship_owner_id',
        'Assigned owner',
        options: {for (final u in catalog?['users'] ?? []) u['id']: u['name']},
      ),
    ];
    final saved = await showDialog<bool>(
      context: scaffold.currentContext ?? context,
      barrierDismissible: false,
      builder: (_) => CRMCompanyOnboarding(
        fields: fields,
        initial: initial,
        catalog: catalog,
        startWithDetails: true,
      ),
    );
    if (saved == true) await reload();
  }

  Future<void> editContact([dynamic initial]) async {
    final fields = [
      FieldSpec(
        'company_id',
        'Company (optional)',
        options: {
          for (final c in catalog?['companies'] ?? []) c['id']: c['name'],
        },
      ),
      ...crmContactFields(catalog),
    ];
    final saved = await showCRMGuidedEditor(
      scaffold.currentContext ?? context,
      initial == null ? 'Add HR Contact' : 'Edit HR Contact',
      fields,
      initial ??
          {
            'company_id': company ? selectedId : widget.companyId,
            'contact_status': 'active',
            'preferred_channel': 'email',
            'is_primary': 'false',
          },
      (values) async {
        final payload = {
          ...values,
          'is_primary':
              values['is_primary'] == true || values['is_primary'] == 'true',
          if (initial != null) 'expected_version': initial['record_version'],
        };
        try {
          return await api.request(
            '$crmRoot/contacts${initial == null ? '' : '/${initial['id']}'}',
            method: initial == null ? 'POST' : 'PATCH',
            data: payload,
          );
        } on DioException catch (e) {
          final info = e.response?.data?['detail'];
          if (e.response?.statusCode != 409 ||
              info is! Map ||
              info['duplicates'] == null) {
            rethrow;
          }
          if (!mounted) rethrow;
          final proceed = await showDialog<bool>(
            context: scaffold.currentContext ?? context,
            builder: (c) => AlertDialog(
              title: const Text('Possible duplicate contact'),
              content: Text(
                '${info['message']}\n\n${(info['duplicates'] as List).map((r) => r['full_name']).join('\n')}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Go back'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Keep as a separate contact'),
                ),
              ],
            ),
          );
          if (proceed != true) rethrow;
          return api.request(
            '$crmRoot/contacts${initial == null ? '' : '/${initial['id']}'}',
            method: initial == null ? 'POST' : 'PATCH',
            data: {...payload, 'acknowledge_duplicates': true},
          );
        }
      },
    );
    if (saved) await reload();
  }

  Future<void> addNote({bool meeting = false}) async {
    if (detail == null) return;
    await showEditor(
      scaffold.currentContext ?? context,
      meeting ? 'Record a meeting' : 'Add note',
      [const FieldSpec('notes', 'Notes', required: true, type: 'multiline')],
      {},
      (values) => api.request(
        '$crmRoot/notes',
        method: 'POST',
        data: {
          ...values,
          'company_id': company ? detail['id'] : detail['company_id'],
          'contact_id': company ? null : detail['id'],
          'event_type': meeting ? 'meeting' : 'note',
        },
      ),
    );
    await reload();
  }

  Future<void> followEditor({dynamic existing}) async {
    if (detail == null && existing == null) {
      toast(context, 'Select a company or contact first.');
      return;
    }
    await showDialog<void>(
      context: scaffold.currentContext ?? context,
      builder: (_) => CRMFollowDialog(
        companyId:
            existing?['company_id'] ??
            (company ? detail['id'] : detail['company_id']),
        contactId: existing?['contact_id'] ?? (company ? null : detail['id']),
        catalog: catalog,
        clock: summary,
        existing: existing,
      ),
    );
    await reload();
  }

  Future<void> callDialog() async {
    if (detail == null) return;
    await showDialog<void>(
      context: scaffold.currentContext ?? context,
      barrierDismissible: false,
      builder: (_) => CRMCallDialog(
        contextLabel: company
            ? crmLabel(detail['name'])
            : '${crmLabel(detail['full_name'])} · ${crmLabel(detail['company']?['name'])}',
        companyId: company ? detail['id'] : detail['company_id'],
        contactId: company
            ? ((detail['contacts'] as List).isEmpty
                  ? null
                  : detail['contacts'][0]['id'])
            : detail['id'],
        contacts: company ? List<dynamic>.from(detail['contacts']) : [],
        catalog: catalog,
        clock: summary,
      ),
    );
    await reload();
  }

  Future<void> changeFollow(dynamic row, String value) async {
    if (value == 'reschedule' || value == 'edit') {
      await followEditor(existing: row);
      return;
    }
    await action(() async {
      await api.request(
        '$crmRoot/follow-ups/${row['id']}',
        method: 'PATCH',
        data: {'expected_version': row['record_version'], 'action': value},
      );
    });
  }

  Future<void> archive() async {
    if (detail == null) return;
    final yes = await showDialog<bool>(
      context: scaffold.currentContext ?? context,
      builder: (c) => AlertDialog(
        title: const Text('Archive this record?'),
        content: const Text(
          'Its history is preserved. It will leave the active directory.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await action(() async {
        await api.request(
          '$crmRoot/$kind/${detail['id']}/archive?expected_version=${detail['record_version']}',
          method: 'POST',
        );
        selectedId = null;
        detail = null;
      });
    }
  }

  Future<void> exportRecords() async {
    String format = 'xlsx';
    bool verifiedOnly = false;
    final exportFields = company
        ? [
            'name',
            'website',
            'industry',
            'headquarters',
            'status',
            'hiring_status',
            'company_size',
            'tags',
          ]
        : [
            'full_name',
            'company_name',
            'designation',
            'department',
            'official_email',
            'business_phone',
            'office_location',
            'contact_status',
            'preferred_channel',
            'verified_at',
            'responsibilities',
          ];
    final exportChosen = exportFields.toSet();
    bool onlySelected = selected.isNotEmpty;
    final yes = await showDialog<bool>(
      context: scaffold.currentContext ?? context,
      builder: (c) => StatefulBuilder(
        builder: (c, change) => AlertDialog(
          title: Text('Export ${company ? 'companies' : 'HR contacts'}'),
          content: SizedBox(
            width: 500,
            height: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: format,
                    decoration: const InputDecoration(labelText: 'Format'),
                    items: const [
                      DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                      DropdownMenuItem(value: 'csv', child: Text('CSV')),
                    ],
                    onChanged: (v) => change(() => format = v!),
                  ),
                  if (selected.isNotEmpty)
                    SwitchListTile(
                      title: Text('Selected records only (${selected.length})'),
                      value: onlySelected,
                      onChanged: (v) => change(() => onlySelected = v),
                    ),
                  const Text(
                    'All filtered records are exported when selection is off. Maximum 10,000 records.',
                  ),
                  if (!company)
                    SwitchListTile(
                      title: const Text(
                        'Verified active company relationships only',
                      ),
                      value: verifiedOnly,
                      onChanged: (v) => change(() => verifiedOnly = v),
                    ),
                  const Text(
                    'Review exported fields and current company mappings. Downloading does not send this file to recipients.',
                  ),
                  for (final field in exportFields)
                    CheckboxListTile(
                      dense: true,
                      title: Text(fieldLabel(field)),
                      value: exportChosen.contains(field),
                      onChanged: (yes) => change(
                        () => yes == true
                            ? exportChosen.add(field)
                            : exportChosen.remove(field),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: exportChosen.isEmpty
                  ? null
                  : () => Navigator.pop(c, true),
              child: const Text('Download'),
            ),
          ],
        ),
      ),
    );
    if (yes != true) return;
    setState(() => saving = true);
    try {
      final bytes = await api.request(
        '$crmRoot/$kind/export',
        method: 'POST',
        data: {
          'query': {...state, 'verified_only': verifiedOnly},
          'columns': exportFields.where(exportChosen.contains).toList(),
          'format': format,
          if (onlySelected) 'ids': selected.toList(),
        },
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), 'career-hub-$kind.$format');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> importRecords() async {
    await showDialog<void>(
      context: scaffold.currentContext ?? context,
      builder: (_) => CRMImportDialog(kind: kind),
    );
    await reload();
  }

  Future<void> savedViews() async {
    final values = await api.request('$crmRoot/views/$kind');
    if (!mounted) return;
    await showDialog<void>(
      context: scaffold.currentContext ?? context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Saved views'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if ((values['items'] as List).isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No saved views yet. Save your current filters below.',
                    ),
                  ),
                for (final view in values['items'])
                  ListTile(
                    title: Text(view['name']),
                    onTap: () {
                      setState(() {
                        state = Map<String, dynamic>.from(view['state']);
                        search.text = state['q'] ?? '';
                        selected.clear();
                      });
                      Navigator.pop(c);
                      fetch();
                    },
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Rename view',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () async {
                            final name = await textPrompt(
                              context,
                              'Rename view',
                              initial: view['name'],
                            );
                            if (name != null) {
                              await api.request(
                                '$crmRoot/views/$kind/${view['id']}',
                                method: 'PATCH',
                                data: {'name': name},
                              );
                              update(() => view['name'] = name);
                            }
                          },
                        ),
                        IconButton(
                          tooltip: 'Delete view',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () async {
                            await api.request(
                              '$crmRoot/views/$kind/${view['id']}',
                              method: 'DELETE',
                            );
                            update(
                              () => (values['items'] as List).remove(view),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                final name = await textPrompt(context, 'Name this view');
                if (name != null) {
                  await api.request(
                    '$crmRoot/views/$kind',
                    method: 'POST',
                    data: {
                      'name': name,
                      'state': {
                        ...state,
                        'columns':
                            state['columns'] ??
                            (company
                                ? [
                                    'name',
                                    'contacts',
                                    'hiring',
                                    'last_activity',
                                    'next_follow_up',
                                  ]
                                : [
                                    'name',
                                    'company',
                                    'last_activity',
                                    'next_follow_up',
                                  ]),
                      },
                    },
                  );
                  if (c.mounted) Navigator.pop(c);
                }
              },
              child: const Text('Save current view'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> textPrompt(
    BuildContext context,
    String title, {
    String initial = '',
  }) async {
    final input = TextEditingController(text: initial);
    final answer = await showDialog<String>(
      context: scaffold.currentContext ?? context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(controller: input, autofocus: true, maxLength: 120),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (input.text.trim().isNotEmpty) {
                Navigator.pop(c, input.text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    input.dispose();
    return answer;
  }

  Widget sidebar() => WorkspaceRail(
    selected: '/${widget.kind}',
    onNavigate: navigate,
    destinations: const [
      ('Overview', Icons.dashboard_outlined, '/'),
      ('Students', Icons.people_outline, '/students'),
      ('Companies', Icons.business_outlined, '/companies'),
      ('HR Contacts', Icons.person_outline, '/contacts'),
      ('Placement drives', Icons.work_outline, '/drives'),
      ('Follow-ups', Icons.task_alt_outlined, '/follow-ups'),
      ('Reports', Icons.bar_chart_outlined, '/reports'),
      ('Settings', Icons.settings_outlined, '/settings'),
    ],
  );
  Widget summaries(double width) {
    final items = company
        ? [
            (
              'Companies',
              'companies',
              Icons.business_outlined,
              const Color(0xFF7258FC),
            ),
            ('Active partners', 'partners', Icons.groups_outlined, crmAccent),
            (
              'Upcoming drives',
              'drives',
              Icons.calendar_month_outlined,
              crmAccent,
            ),
            (
              'Follow-ups due',
              'due',
              Icons.schedule_outlined,
              const Color(0xFFDE2036),
            ),
          ]
        : [
            ('HR contacts', 'contacts', Icons.groups_outlined, crmAccent),
            (
              'Calls logged today',
              'calls',
              Icons.call_outlined,
              const Color(0xFF00A374),
            ),
            (
              'Follow-ups today',
              'today',
              Icons.event_available_outlined,
              const Color(0xFF853CFA),
            ),
            (
              'Overdue',
              'overdue',
              Icons.warning_amber_outlined,
              const Color(0xFFDE2036),
            ),
          ];
    if (followPage) {
      return ResponsiveKpiGrid(
        children: [
          for (final item in items)
            referenceMetric(
              item.$1,
              summary == null ? '—' : '${summary[item.$2]}',
              item.$3,
              item.$4,
              {
                'contacts': 'Total recruiter contacts',
                'calls': 'Outbound calls made',
                'today': 'Due for action today',
                'overdue': 'Follow-ups pending',
              }[item.$2]!,
            ),
        ],
      );
    }
    return ResponsiveKpiGrid(
      children: [
        for (final item in items)
          CompactKpiCard(
            label: item.$1,
            value: summary == null ? '—' : '${summary[item.$2]}',
            icon: item.$3,
          ),
      ],
    );
  }

  Widget selectFilter(
    String label,
    String key,
    List<dynamic> options, {
    Map<String, String>? fixed,
  }) {
    final entries =
        fixed ??
        {
          for (final option in options)
            if (option is Map)
              '${option['id']}': '${option['name']}'
            else
              '$option': '$option',
        };
    final current = state[key]?.toString();
    return SizedBox(
      width: company ? (key == 'stage' ? 115 : 78) : 155,
      height: company ? 36 : 40,
      child: DropdownButtonFormField<String>(
        key: ValueKey('$key-$current'),
        initialValue: entries.containsKey(current) ? current : '',
        isExpanded: true,
        style: const TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 11,
          color: crmInk,
        ),
        decoration: InputDecoration(
          labelText: company ? null : label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 9,
            vertical: 9,
          ),
        ),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(
              company ? label : 'All ${label.toLowerCase()}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final entry in entries.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => filter(key, v),
      ),
    );
  }

  Widget filters({bool full = false}) => Wrap(
    spacing: 8,
    runSpacing: 14,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: company ? 235 : 390,
        height: 40,
        child: TextField(
          controller: search,
          style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12),
          decoration: InputDecoration(
            labelText: 'Search records',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            prefixIcon: const Icon(Icons.search, size: 18),
            hintText: company
                ? 'Search companies, industry, city or recruiter…'
                : 'Search HR name, company, email or mobile…',
          ),
          onChanged: (value) {
            debounce?.cancel();
            debounce = Timer(
              const Duration(milliseconds: 300),
              () => filter('q', value),
            );
          },
        ),
      ),
      if (company) ...[
        selectFilter('Industry', 'industry', catalog?['industries'] ?? []),
        selectFilter('Location', 'location', catalog?['locations'] ?? []),
        selectFilter(
          'Relationship stage',
          'stage',
          [],
          fixed: const {
            'prospect': 'Prospect',
            'contacted': 'Contacted',
            'interested': 'Discussion',
            'confirmed': 'Confirmed',
            'active': 'Partner',
            'completed': 'Drive completed',
          },
        ),
        if (full)
          selectFilter(
            'Hiring status',
            'hiring_status',
            [],
            fixed: const {
              'active_hiring': 'Active hiring',
              'closed': 'Closed',
              'unknown': 'Not recorded',
            },
          ),
      ] else ...[
        selectFilter('Company', 'company_id', catalog?['companies'] ?? []),
        selectFilter(
          'Designation',
          'designation',
          catalog?['designations'] ?? [],
        ),
      ],
      selectFilter('Owner', 'owner_id', catalog?['users'] ?? []),
      if (!company)
        selectFilter(
          'Follow-up status',
          'follow_status',
          [],
          fixed: const {
            'today': 'Today',
            'upcoming': 'Upcoming',
            'overdue': 'Overdue',
            'completed': 'Completed',
          },
        ),
      if (!company && full) ...[
        selectFilter(
          'Location',
          'location',
          catalog?['contact_locations'] ?? [],
        ),
        selectFilter(
          'Contact status',
          'contact_status',
          [],
          fixed: const {'active': 'Active', 'inactive': 'Inactive'},
        ),
      ],
      SizedBox(
        height: 40,
        child: crmButton('Saved views', Icons.list_alt_outlined, savedViews),
      ),
      if (!full)
        IconButton(
          tooltip: 'More filters',
          onPressed: () => scaffold.currentState?.openEndDrawer(),
          icon: const Icon(Icons.tune, size: 18, color: crmAccent),
        ),
    ],
  );
  String filterValue(String key) {
    final values = key == 'company_id'
        ? (catalog?['companies'] ?? [])
        : key == 'owner_id'
        ? (catalog?['users'] ?? [])
        : [];
    for (final row in values) {
      if (row['id'] == state[key]) return '${row['name']}';
    }
    return '${state[key]}';
  }

  Widget filterChips() {
    final keys = state.keys
        .where(
          (k) =>
              !['page', 'size', 'sort', 'view', 'columns'].contains(k) &&
              state[k] != null &&
              state[k] != '',
        )
        .toList();
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final key in keys)
          InputChip(
            label: Text(
              '${{'company_id': 'Company', 'owner_id': 'Owner', 'q': 'Search', 'stage': 'Relationship stage'}[key] ?? fieldLabel(key)}: ${filterValue(key)}',
              style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
            ),
            onDeleted: () => filter(key, null),
          ),
        if (keys.isNotEmpty)
          TextButton(
            onPressed: () {
              setState(() {
                state = {'page': 1, 'size': 6, 'sort': 'name', 'view': 'list'};
                search.clear();
              });
              fetch();
            },
            child: const Text('Clear all'),
          ),
      ],
    );
  }

  Widget listToolbar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PopupMenuButton<String>(
          tooltip: 'Configure columns',
          icon: const Icon(
            Icons.view_column_outlined,
            size: 18,
            color: crmAccent,
          ),
          onSelected: (key) => setState(() {
            final values = List<String>.from(
              (state['columns'] as List?) ??
                  (company
                      ? [
                          'contacts',
                          'hiring',
                          'primary_hr',
                          'primary_hr_email',
                          'primary_hr_phone',
                          'last_activity',
                          'next_follow_up',
                        ]
                      : [
                          'company',
                          'official_email',
                          'business_phone',
                          'last_activity',
                          'next_follow_up',
                        ]),
            );
            values.contains(key) ? values.remove(key) : values.add(key);
            state['columns'] = values;
          }),
          itemBuilder: (_) => [
            for (final key
                in company
                    ? [
                        'contacts',
                        'hiring',
                        'last_activity',
                        'next_follow_up',
                        ...extraContactColumns,
                      ]
                    : [
                        'company',
                        'last_activity',
                        'next_follow_up',
                        ...extraContactColumns,
                      ])
              CheckedPopupMenuItem(
                value: key,
                checked: visible(key),
                child: Text(fieldLabel(key)),
              ),
          ],
        ),
        Text(
          '${result?['total'] ?? 0} ${company ? 'companies' : 'contacts'}',
          style: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (selected.isNotEmpty)
          Text(
            '${selected.length} selected',
            style: const TextStyle(
              fontFamily: 'Segoe UI',
              color: crmAccent,
              fontSize: 12,
            ),
          ),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 'list',
              icon: Icon(Icons.format_list_bulleted, size: 16),
              label: Text('List'),
            ),
            ButtonSegment(
              value: 'cards',
              icon: Icon(Icons.grid_view_outlined, size: 16),
              label: Text('Cards'),
            ),
          ],
          selected: {state['view'] ?? 'list'},
          onSelectionChanged: (v) => setState(() => state['view'] = v.first),
        ),
        SizedBox(
          width: 160,
          child: DropdownButtonFormField<String>(
            key: ValueKey('crm-sort-${state['sort']}'),
            initialValue: state['sort'],
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sort'),
            items: const [
              DropdownMenuItem(value: 'name', child: Text('Name: A to Z')),
              DropdownMenuItem(value: '-name', child: Text('Name: Z to A')),
              DropdownMenuItem(
                value: '-last_activity',
                child: Text('Latest activity'),
              ),
              DropdownMenuItem(
                value: 'next_follow_up',
                child: Text('Next follow-up'),
              ),
            ],
            onChanged: (v) => filter('sort', v),
          ),
        ),
      ],
    ),
  );
  Widget recordList(double width) {
    final cards = width < 470 || state['view'] == 'cards';
    return crmBox(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          listToolbar(),
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (loading && rows.isEmpty)
            Column(
              children: [
                for (int i = 0; i < 6; i++)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: crmLine,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Container(
                            height: 12,
                            color: const Color(0xFFF0F4FA),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(error!),
                  TextButton(onPressed: fetch, child: const Text('Retry')),
                ],
              ),
            ),
          if (!loading && error == null && rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Icon(
                    company ? Icons.business_outlined : Icons.people_outline,
                    size: 36,
                    color: crmMuted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    (summary?[company ? 'companies' : 'contacts'] ?? 0) > 0
                        ? 'No matching results'
                        : 'No ${company ? 'companies' : 'contacts'} yet',
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        state = {
                          'page': 1,
                          'size': 6,
                          'sort': 'name',
                          'view': 'list',
                        };
                        search.clear();
                      });
                      fetch();
                    },
                    child: const Text('Clear filters'),
                  ),
                ],
              ),
            ),
          if (!cards && rows.isNotEmpty)
            Container(
              color: const Color(0xFFF4F7FC),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Checkbox(
                      semanticLabel: 'Select all records on this page',
                      value: rows.every((r) => selected.contains(r['id'])),
                      onChanged: (v) => setState(() {
                        for (final row in rows) {
                          if (v == true) {
                            selected.add(row['id']);
                          } else {
                            selected.remove(row['id']);
                          }
                        }
                      }),
                    ),
                  ),
                  Expanded(
                    flex: company ? 4 : 4,
                    child: Text(
                      company ? 'Company ↕' : 'Contact ↕',
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 11,
                        color: crmMuted,
                      ),
                    ),
                  ),
                  if (company && visible('contacts'))
                    const Expanded(
                      flex: 1,
                      child: Text(
                        'HR',
                        style: TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                          color: crmMuted,
                        ),
                      ),
                    ),
                  if (visible(company ? 'hiring' : 'company'))
                    Expanded(
                      flex: 2,
                      child: Text(
                        company ? 'Hiring / stage' : 'Company',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                          color: crmMuted,
                        ),
                      ),
                    ),
                  for (final key in extraContactColumns)
                    if (visible(key))
                      Expanded(
                        flex: 2,
                        child: Text(
                          fieldLabel(key),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: crmMuted),
                        ),
                      ),
                  if (visible('last_activity'))
                    const Expanded(
                      flex: 2,
                      child: Text(
                        'Last activity',
                        style: TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                          color: crmMuted,
                        ),
                      ),
                    ),
                  if (visible('next_follow_up'))
                    const Expanded(
                      flex: 2,
                      child: Text(
                        'Next follow-up',
                        style: TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                          color: crmMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          for (int index = 0; index < rows.length; index++)
            recordRow(rows[index], index, cards),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Showing ${rows.isEmpty ? 0 : ((state['page'] ?? 1) - 1) * (state['size'] ?? 6) + 1}–${math.min((state['page'] ?? 1) * (state['size'] ?? 6), result?['total'] ?? 0)} of ${result?['total'] ?? 0}',
                  style: const TextStyle(
                    fontFamily: 'Segoe UI',
                    fontSize: 10,
                    color: crmMuted,
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 8,
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: (state['page'] ?? 1) > 1
                          ? () {
                              state['page']--;
                              fetch();
                            }
                          : null,
                      icon: const Icon(Icons.chevron_left, size: 18),
                    ),
                    crmBadge(
                      '${state['page']} / ${math.max(1, ((result?['total'] ?? 0) / (state['size'] ?? 6)).ceil())}',
                      color: crmAccent,
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed:
                          (state['page'] ?? 1) * (state['size'] ?? 6) <
                              (result?['total'] ?? 0)
                          ? () {
                              state['page']++;
                              fetch();
                            }
                          : null,
                      icon: const Icon(Icons.chevron_right, size: 18),
                    ),
                    DropdownButton<int>(
                      value: state['size'],
                      items: [
                        for (final n in [6, 12, 25, 50])
                          DropdownMenuItem(
                            value: n,
                            child: Text(
                              '$n per page',
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 10,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (v) => filter('size', v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      padding: EdgeInsets.zero,
    );
  }

  Widget recordRow(dynamic row, int index, bool cards) {
    final name = crmLabel(row[company ? 'name' : 'full_name']);
    final identity = Row(
      children: [
        crmAvatar(name, company: company, size: company ? 43 : 37),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: crmInk,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                company
                    ? '${crmLabel(row['industry'])} · ${crmLabel(row['headquarters'])}'
                    : crmLabel(row['designation']),
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 11,
                  color: crmMuted,
                ),
              ),
              if (!company)
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Call using device dialer',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.call_outlined,
                        size: 15,
                        color: crmAccent,
                      ),
                      onPressed: row['business_phone'] == null
                          ? null
                          : () => openLink('tel:${row['business_phone']}'),
                    ),
                    IconButton(
                      tooltip: 'Compose email',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.mail_outline,
                        size: 15,
                        color: crmAccent,
                      ),
                      onPressed: row['official_email'] == null
                          ? null
                          : () => openLink('mailto:${row['official_email']}'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
    final next = row['next_follow_up'];
    final overdue =
        next != null && DateTime.parse(next).isBefore(DateTime.now().toUtc());
    if (cards) {
      return ProfileListCard(
        title: name,
        location: crmLabel(row[company ? 'headquarters' : 'office_location']),
        subtitle: company
            ? crmLabel(row['industry'])
            : [
                row['designation'],
                row['company_name'],
              ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
        avatar: crmAvatar(name, company: company, size: 36),
        selected: row['id'] == selectedId,
        selection: Checkbox(
          semanticLabel: 'Select $name',
          value: selected.contains(row['id']),
          onChanged: (v) => setState(() {
            if (v == true) {
              selected.add(row['id']);
            } else {
              selected.remove(row['id']);
            }
          }),
        ),
        onTap: () => selectRow(row['id']),
        tags: [
          ProfileTag('Open profile', onTap: () => selectRow(row['id'])),
          if (company) ProfileTag('${row['contacts']} HR contacts'),
          if (company) ProfileTag('Primary HR: ${row['primary_hr'] ?? '—'}'),
          if (company) ProfileTag('Email: ${row['primary_hr_email'] ?? '—'}'),
          if (company) ProfileTag('Mobile: ${row['primary_hr_phone'] ?? '—'}'),
          if (!company && '${row['official_email'] ?? ''}'.trim().isNotEmpty)
            ProfileTag(
              'Email: ${row['official_email']}',
              onTap: () => openLink('mailto:${row['official_email']}'),
            ),
          if (!company && '${row['business_phone'] ?? ''}'.trim().isNotEmpty)
            ProfileTag(
              'Mobile: ${row['business_phone']}',
              onTap: () => openLink('tel:${row['business_phone']}'),
            ),
          if (company && '${row['website'] ?? ''}'.trim().isNotEmpty)
            ProfileTag(
              '${row['website']}',
              onTap: () => openLink(row['website']),
            ),
          if (company)
            for (final field in ['sector', 'company_size', 'hiring_status'])
              if ('${row[field] ?? ''}'.trim().isNotEmpty)
                ProfileTag(
                  '${fieldLabel(field)}: ${field == 'hiring_status' ? fieldLabel(row[field]) : row[field]}',
                ),
          if (!company && '${row['department'] ?? ''}'.trim().isNotEmpty)
            ProfileTag('Department: ${row['department']}'),
          if (row['linkedin_url'] != null)
            ProfileTag('LinkedIn', onTap: () => openLink(row['linkedin_url'])),
          if (row['status'] != null || row['contact_status'] != null)
            ProfileTag(fieldLabel(row['status'] ?? row['contact_status'])),
          for (final tag
              in '${row['tags'] ?? ''}'
                  .split(',')
                  .map((v) => v.trim())
                  .where((v) => v.isNotEmpty)
                  .take(3))
            ProfileTag(tag),
        ],
        details: [
          Text(
            'Last activity: ${crmTime(row, 'last_activity')} · ${next == null ? 'No follow-up' : crmTime(row, 'next_follow_up')}',
            style: TextStyle(
              fontSize: 11,
              color: overdue ? const Color(0xFFDF233D) : crmMuted,
            ),
          ),
        ],
      );
    }
    final content = Row(
      children: [
        SizedBox(
          width: 30,
          child: Checkbox(
            semanticLabel: 'Select $name',
            value: selected.contains(row['id']),
            onChanged: (v) => setState(() {
              if (v == true) {
                selected.add(row['id']);
              } else {
                selected.remove(row['id']);
              }
            }),
          ),
        ),
        Expanded(flex: 4, child: identity),
        if (company && visible('contacts'))
          Expanded(
            flex: 1,
            child: Text(
              '${row['contacts']}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Segoe UI',
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        if (visible(company ? 'hiring' : 'company'))
          Expanded(
            flex: 2,
            child: company
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: crmBadge(
                      row['hiring_status'] == 'active_hiring'
                          ? 'Active hiring'
                          : {
                              'active': 'Partner',
                              'interested': 'Discussion',
                            }.containsKey(row['status'])
                          ? {
                              'active': 'Partner',
                              'interested': 'Discussion',
                            }[row['status']]!
                          : crmLabel(row['status']),
                    ),
                  )
                : Text(
                    crmLabel(row['company_name']),
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 11,
                    ),
                  ),
          ),
        for (final key in extraContactColumns)
          if (visible(key))
            Expanded(
              flex: 2,
              child: Text(
                crmLabel(row[key]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ),
        if (visible('last_activity'))
          Expanded(
            flex: 2,
            child: Text(
              crmTime(row, 'last_activity'),
              style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
            ),
          ),
        if (visible('next_follow_up'))
          Expanded(
            flex: 2,
            child: Text(
              next == null ? 'Not scheduled' : crmTime(row, 'next_follow_up'),
              style: TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 11,
                color: overdue ? const Color(0xFFD9203D) : crmInk,
              ),
            ),
          ),
      ],
    );
    return Material(
      color: row['id'] == selectedId
          ? const Color(0xFFEAF2FF)
          : index.isOdd
          ? const Color(0xFFF8FAFD)
          : Colors.white,
      child: InkWell(
        onTap: () => selectRow(row['id']),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: cards ? 16 : 12,
            vertical: company ? 18 : 9,
          ),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: crmLine)),
          ),
          child: content,
        ),
      ),
    );
  }

  Widget activity(List<dynamic> events) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (events.isEmpty)
        const Padding(
          padding: EdgeInsets.all(18),
          child: Text(
            'No activity recorded yet.',
            style: TextStyle(
              fontFamily: 'Segoe UI',
              fontSize: 12,
              color: crmMuted,
            ),
          ),
        ),
      for (final event in events)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFFEAF3FF),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  event['event_type'] == 'call'
                      ? Icons.call
                      : event['event_type'].toString().startsWith('follow_up')
                      ? Icons.event_available
                      : Icons.notes,
                  size: 16,
                  color: crmAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (event['company_name'] != null)
                      Text(
                        '${crmLabel(event['contact_name'])} · ${event['company_name']}',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                          color: crmAccent,
                        ),
                      ),
                    Text(
                      fieldLabel(event['event_type']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${crmTime(event, event['occurred_at'] != null ? 'occurred_at' : 'created_at')} · ${event['actor_name'] ?? ''}',
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 10,
                        color: crmMuted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      crmLabel(event['notes']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 11,
                        color: crmMuted,
                      ),
                    ),
                    if (event['event_type'] == 'call')
                      Text(
                        '${fieldLabel(event['details']?['outcome'] ?? '')} · ${event['details']?['duration_seconds'] ?? 0}s',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 10,
                          color: crmMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
  bool matchesCompanyContact(dynamic contact) =>
      [
        'full_name',
        'designation',
        'department',
        'official_email',
        'business_phone',
        'whatsapp_number',
      ].any(
        (key) => '${contact[key] ?? ''}'.toLowerCase().contains(
          contactSearch.trim().toLowerCase(),
        ),
      );

  Widget detailPanel() {
    if (detail == null) {
      return crmBox(
        const Padding(
          padding: EdgeInsets.all(30),
          child: Text('Select a record to view details.'),
        ),
      );
    }
    return crmBox(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (company)
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous company',
                  onPressed:
                      rows.indexWhere((r) => r['id'] == selectedId) > 0 ||
                          (state['page'] as int? ?? 1) > 1
                      ? () => adjacentCompany(-1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Company ${rows.indexWhere((r) => r['id'] == selectedId) < 0 ? 'outside current results' : '${((state['page'] as int? ?? 1) - 1) * (state['size'] as int? ?? 6) + rows.indexWhere((r) => r['id'] == selectedId) + 1} of ${result?['total'] ?? rows.length}'}',
                    style: const TextStyle(fontSize: 11, color: crmMuted),
                  ),
                ),
                IconButton(
                  tooltip: 'Next company',
                  onPressed:
                      rows.isNotEmpty &&
                          (rows.indexWhere((r) => r['id'] == selectedId) <
                                  rows.length - 1 ||
                              (state['page'] as int? ?? 1) *
                                      (state['size'] as int? ?? 6) <
                                  (result?['total'] ?? 0))
                      ? () => adjacentCompany(1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              crmAvatar(
                crmLabel(detail[company ? 'name' : 'full_name']),
                company: company,
                size: 62,
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      crmLabel(detail[company ? 'name' : 'full_name']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: crmInk,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      company
                          ? '${crmLabel(detail['industry'])} · ${crmLabel(detail['headquarters'])}'
                          : crmLabel(detail['designation']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 12,
                        color: crmMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () => company
                          ? (detail['website'] == null ||
                                    detail['website'] == ''
                                ? null
                                : openLink(
                                    detail['website'].startsWith('http')
                                        ? detail['website']
                                        : 'https://${detail['website']}',
                                  ))
                          : navigate(
                              '/companies?selected=${detail['company_id']}',
                            ),
                      child: Text(
                        company
                            ? crmLabel(detail['website'])
                            : crmLabel(detail['company']?['name']),
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 12,
                          color: crmAccent,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: company ? 'More' : 'More actions',
                onSelected: (v) {
                  if (v == 'outreach' || v == 'schedule') {
                    navigate(
                      Uri(
                        path: '/placement/outreach',
                        queryParameters: {
                          'company_id': '${detail['id']}',
                          if (v == 'schedule') 'meeting': 'true',
                        },
                      ).toString(),
                    );
                  }
                  if (v == 'match') {
                    navigate(intelligenceLink(companyId: detail['id']));
                  }
                  if (v == 'recruiters') {
                    navigate(
                      '/companies/recruiters/prospects?company_id=${detail['id']}',
                    );
                  }
                  if (v == 'edit') {
                    company ? editCompany(detail) : editContact(detail);
                  }
                  if (v == 'note') addNote();
                  if (v == 'meeting') addNote(meeting: true);
                  if (v == 'archive') archive();
                  if (v == 'relationships') {
                    showDialog<void>(
                      context: context,
                      builder: (_) => CRMRelationshipsDialog(
                        id: detail['id'],
                        company: company,
                      ),
                    ).then((_) => reload());
                  }
                  if (v == 'profile') {
                    navigate(
                      company
                          ? '/companies/${detail['id']}'
                          : '/companies?selected=${detail['company_id']}',
                    );
                  }
                },
                itemBuilder: (_) => [
                  if (company) ...[
                    if (api.can('companies.write')) ...const [
                      PopupMenuItem(
                        value: 'outreach',
                        child: Text('Prepare Outreach'),
                      ),
                      PopupMenuItem(
                        value: 'schedule',
                        child: Text('Schedule Meeting'),
                      ),
                    ],
                    if (canUseIntelligence)
                      const PopupMenuItem(
                        value: 'match',
                        child: Text('Match Students'),
                      ),
                    const PopupMenuItem(
                      value: 'recruiters',
                      child: Text('Saved Recruiters'),
                    ),
                  ],
                  if (api.can('companies.write'))
                    PopupMenuItem(
                      value: 'relationships',
                      child: Text(
                        company
                            ? 'Meetings, visits & consolidation'
                            : 'Company relationships & verification',
                      ),
                    ),
                  if (api.can('companies.write')) ...const [
                    PopupMenuItem(value: 'edit', child: Text('Edit details')),
                    PopupMenuItem(value: 'note', child: Text('Add note')),
                    PopupMenuItem(
                      value: 'meeting',
                      child: Text('Record meeting'),
                    ),
                  ],
                  if (api.can('admin.write'))
                    const PopupMenuItem(
                      value: 'archive',
                      child: Text('Archive record'),
                    ),
                  const PopupMenuItem(
                    value: 'profile',
                    child: Text('Open company profile'),
                  ),
                ],
              ),
            ],
          ),
          if (company)
            Align(
              alignment: Alignment.centerRight,
              child: crmBadge(
                {
                      'active': 'Partner',
                      'interested': 'Discussion',
                    }[detail['status']] ??
                    crmLabel(detail['status']),
              ),
            ),
          if (!company)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Wrap(
                spacing: 15,
                runSpacing: 8,
                children: [
                  InkWell(
                    onTap: detail['official_email'] == null
                        ? null
                        : () => openLink('mailto:${detail['official_email']}'),
                    child: Text(
                      crmLabel(detail['official_email']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 12,
                        color: crmAccent,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: detail['business_phone'] == null
                        ? null
                        : () => openLink('tel:${detail['business_phone']}'),
                    child: Text(
                      crmLabel(detail['business_phone']),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 12,
                        color: crmInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (company) ...[
            const SizedBox(height: 12),
            if (detail['next_follow_up'] != null)
              followCard(detail['next_follow_up'])
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'No follow-up scheduled',
                    style: TextStyle(fontSize: 12, color: crmMuted),
                  ),
                  if (api.can('companies.write'))
                    TextButton(
                      onPressed: followEditor,
                      child: const Text('Schedule follow-up'),
                    ),
                ],
              ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              if (!company &&
                  detail['company_id'] != null &&
                  api.can('companies.write'))
                crmButton(
                  'Prepare Outreach',
                  Icons.edit_outlined,
                  () => navigate(
                    Uri(
                      path: '/placement/outreach',
                      queryParameters: {
                        'company_id':
                            '${company ? detail['id'] : detail['company_id']}',
                        if (!company) 'contact_id': '${detail['id']}',
                      },
                    ).toString(),
                  ),
                ),
              if (!company &&
                  detail['company_id'] != null &&
                  api.can('companies.write'))
                crmButton(
                  'Schedule Meeting',
                  Icons.event_outlined,
                  () => navigate(
                    Uri(
                      path: '/placement/outreach',
                      queryParameters: {
                        'company_id':
                            '${company ? detail['id'] : detail['company_id']}',
                        if (!company) 'contact_id': '${detail['id']}',
                        'meeting': 'true',
                      },
                    ).toString(),
                  ),
                ),
              if (!company &&
                  (detail['data'] as Map?)?['recruiter_prospect_id'] != null)
                crmButton(
                  'Recruiter research',
                  Icons.person_search_outlined,
                  () => navigate(
                    '/companies/recruiters/prospects/${detail['data']['recruiter_prospect_id']}',
                  ),
                ),
              if (!company)
                for (final prospectId in detail['recruiter_prospects'] ?? [])
                  if (prospectId !=
                      (detail['data'] as Map?)?['recruiter_prospect_id'])
                    crmButton(
                      'Linked recruiter research',
                      Icons.person_search_outlined,
                      () => navigate(
                        '/companies/recruiters/prospects/$prospectId',
                      ),
                    ),
              if (api.can('companies.write') &&
                  (company ||
                      (detail != null && detail['company_id'] != null))) ...[
                crmButton(
                  'Log Call',
                  Icons.call_outlined,
                  callDialog,
                  primary: true,
                ),
                crmButton(
                  'Add Follow-up',
                  Icons.event_available_outlined,
                  followEditor,
                ),
              ],
              if (!company)
                IconButton(
                  tooltip: 'Compose email (opens mail app)',
                  onPressed: detail['official_email'] == null
                      ? null
                      : () => openLink('mailto:${detail['official_email']}'),
                  icon: const Icon(Icons.mail_outline, color: crmAccent),
                ),
            ],
          ),
          if (company) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                for (final metric in [
                  ('${(detail['contacts'] as List).length}', 'HR contacts'),
                  ('${(detail['jobs'] as List).length}', 'Active roles'),
                  ('${(detail['drives'] as List).length}', 'Upcoming drives'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: crmBox(
                        Column(
                          children: [
                            Text(
                              metric.$1,
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              metric.$2,
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 9,
                                color: crmMuted,
                              ),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(10),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          crmTabs(
            company
                ? [
                    'Overview',
                    'HR Contacts (${(detail['contacts'] as List).length})',
                    'Activity',
                  ]
                : ['Activity', 'Details', 'Notes'],
            detailTab,
            (v) async {
              if (await guardCall() && mounted) {
                updateDetail(() => detailTab = v);
                rememberCompany();
              }
            },
          ),
          const SizedBox(height: 14),
          if (company && detailTab == 0) ...[
            LayoutBuilder(
              builder: (c, b) => Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: b.maxWidth > 370
                        ? (b.maxWidth - 10) / 2
                        : b.maxWidth,
                    child: crmBox(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Primary HR contact',
                            style: TextStyle(
                              fontFamily: 'Segoe UI',
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (detail['primary_contact'] == null)
                            const Text(
                              'No primary HR contact',
                              style: TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 11,
                                color: crmMuted,
                              ),
                            )
                          else ...[
                            Text(
                              crmLabel(detail['primary_contact']['full_name']),
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              crmLabel(
                                detail['primary_contact']['designation'],
                              ),
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 10,
                                color: crmMuted,
                              ),
                            ),
                            Text(
                              crmLabel(
                                detail['primary_contact']['business_phone'],
                              ),
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 11,
                                color: crmMuted,
                              ),
                            ),
                            Text(
                              crmLabel(
                                detail['primary_contact']['official_email'],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 11,
                                color: crmMuted,
                              ),
                            ),
                            TextButton(
                              onPressed: () => navigate(
                                '/contacts?company=${detail['id']}&selected=${detail['primary_contact']['id']}',
                              ),
                              child: const Text('View contact'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: b.maxWidth > 370
                        ? (b.maxWidth - 10) / 2
                        : b.maxWidth,
                    child: crmBox(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Active vacancies',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if ((detail['jobs'] as List).isEmpty)
                            const Text(
                              'No active vacancies',
                              style: TextStyle(fontSize: 11, color: crmMuted),
                            ),
                          for (final job in detail['jobs'])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '${job['job_title']} · ${job['vacancies']} vacancies',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          const Divider(),
                          const Text(
                            'Past hiring history',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (((detail['hiring_history'] as List?) ?? [])
                              .isEmpty)
                            const Text(
                              'No past hiring records',
                              style: TextStyle(fontSize: 11, color: crmMuted),
                            ),
                          for (final job
                              in (detail['hiring_history'] as List?) ?? [])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '${job['job_title']} · ${fieldLabel(job['status'] ?? 'closed')} · Deadline: ${crmTime(job, 'application_deadline')}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          TextButton(
                            onPressed: () => navigate(
                              intelligenceLink(companyId: '${detail['id']}'),
                            ),
                            child: const Text('View hiring requirements'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Recent activity',
              style: TextStyle(
                fontFamily: 'Segoe UI',
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            activity((detail['activity'] as List).take(3).toList()),
          ],
          if (company && detailTab == 1) ...[
            TextField(
              key: ValueKey('hr-search-${detail['id']}'),
              controller: contactSearchController,
              decoration: const InputDecoration(
                labelText: 'Search this company’s HR contacts',
                prefixIcon: Icon(Icons.search),
                hintText: 'Name, designation, email or mobile',
              ),
              enabled: !contactBusy,
              onChanged: (v) async {
                if (await guardCall() && mounted) {
                  updateDetail(() => contactSearch = v);
                } else {
                  contactSearchController.text = contactSearch;
                }
              },
            ),
            const SizedBox(height: 12),
            if ((detail['contacts'] as List).isEmpty)
              const Text('No HR contacts yet. Add a contact to get started.'),
            if ((detail['contacts'] as List).isNotEmpty &&
                !(detail['contacts'] as List).any(matchesCompanyContact))
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('No contacts match your search.'),
              ),
            for (final contact in (detail['contacts'] as List).where(
              matchesCompanyContact,
            ))
              CompanyHRContactCard(
                key: contactKeys.putIfAbsent(
                  '${contact['id']}',
                  () => GlobalKey<_CompanyHRContactCardState>(),
                ),
                contact: contact,
                canEdit: api.can('companies.write'),
                busy: saving,
                save: (changes) => saveCompanyContact(contact, changes),
                open: () => navigate('/contacts?selected=${contact['id']}'),
                launch: openLink,
              ),
            if (api.can('companies.write'))
              crmButton('Add HR Contact', Icons.add, () => editContact()),
          ],
          if (company && detailTab == 2) activity(detail['activity']),
          if (!company && detailTab == 0) ...[
            if (detail['company_id'] == null)
              const Text(
                'Independent HR contact. Use Company relationships to map an employer.',
              ),
            if (api.can('companies.write') && detail['company_id'] != null)
              CRMCallForm(
                key: callKey,
                companyId: detail['company_id'],
                contactId: detail['id'],
                catalog: catalog,
                clock: summary,
                onSaved: reload,
              ),
            activity(detail['activity']),
          ],
          if (!company && detailTab == 1)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final field in [
                  'full_name',
                  'designation',
                  'department',
                  'reporting_to',
                  'availability',
                  'official_email',
                  'alternate_email',
                  'business_phone',
                  'office_phone',
                  'extension',
                  'preferred_channel',
                  'office_location',
                  'linkedin_url',
                  'tags',
                  'notes',
                  'contact_status',
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(
                      '${fieldLabel(field)}: ${crmLabel(detail[field])}',
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          if (!company && detailTab == 2) ...[
            if (api.can('companies.write'))
              crmButton('Add note', Icons.note_add_outlined, addNote),
            activity(
              (detail['activity'] as List)
                  .where((e) => e['event_type'] == 'note')
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget followPanel() => !followPage
      ? legacyFollowPanel()
      : LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 1050;
            final list = referenceCard(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: math.min(440, box.maxWidth - 36),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.event_available_outlined,
                              color: crmAccent,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'My Follow-ups',
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Track and manage all your recruiter follow-ups in one place.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: crmMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 250,
                        child: TextField(
                          onChanged: (value) =>
                              setState(() => followSearch = value),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search, size: 18),
                            hintText: 'Search follow-ups...',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  crmTabs(
                    ['Today', 'Upcoming', 'Completed', 'Overdue'],
                    followTab,
                    (v) {
                      setState(() => followTab = v);
                      loadQueue();
                    },
                  ),
                  const SizedBox(height: 12),
                  if ((queue?['items'] ?? []).isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Text('No follow-ups in this queue.'),
                    ),
                  for (final row in queue?['items'] ?? [])
                    if ('${row['title']} ${row['contact_name']} ${row['company_name']}'
                        .toLowerCase()
                        .contains(followSearch.toLowerCase()))
                      referenceFollowRow(row, wide),
                  if ((queue?['total'] ?? 0) > 100)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: queuePage > 1
                              ? () => loadQueue(page: queuePage - 1)
                              : null,
                          child: const Text('Previous'),
                        ),
                        Text('Page $queuePage'),
                        TextButton(
                          onPressed: queuePage * 100 < (queue?['total'] ?? 0)
                              ? () => loadQueue(page: queuePage + 1)
                              : null,
                          child: const Text('Next'),
                        ),
                      ],
                    ),
                ],
              ),
            );
            final schedule = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF0EBFF), Color(0xFFE1F5FF)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.track_changes, color: crmAccent, size: 44),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Stay on top of your follow-ups',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Timely follow-ups help build stronger recruiter relationships and better placement outcomes.',
                              style: TextStyle(fontSize: 12, color: crmMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                referenceCard(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Schedule Follow-up',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Create a new follow-up to stay organised.',
                        style: TextStyle(color: crmMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 22),
                      if (detail != null &&
                          (company ||
                              (detail != null &&
                                  detail['company_id'] != null))) ...[
                        Text(
                          'For ${crmLabel(detail['full_name'] ?? detail['name'])}',
                          style: const TextStyle(fontSize: 12, color: crmMuted),
                        ),
                        const SizedBox(height: 12),
                        CRMFollowQuickForm(
                          key: followKey,
                          companyId: company
                              ? detail['id']
                              : detail['company_id'],
                          contactId: company ? null : detail['id'],
                          catalog: catalog,
                          clock: summary,
                          onSaved: reload,
                        ),
                      ] else ...[
                        const Text(
                          'Choose a company and contact to schedule your next conversation.',
                          style: TextStyle(color: crmMuted),
                        ),
                        const SizedBox(height: 18),
                        crmButton(
                          'Create Follow-up',
                          Icons.event_available_outlined,
                          followEditor,
                          primary: true,
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: followEditor,
                        icon: const Icon(Icons.settings_outlined, size: 17),
                        label: const Text('More scheduling options'),
                      ),
                    ],
                  ),
                ),
              ],
            );
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: list),
                      const SizedBox(width: 16),
                      if (api.can('companies.write'))
                        SizedBox(width: 340, child: schedule),
                    ],
                  )
                : Column(
                    children: [
                      list,
                      const SizedBox(height: 16),
                      if (api.can('companies.write')) schedule,
                    ],
                  );
          },
        );
  Widget referenceFollowRow(dynamic row, bool wide) {
    final name = crmLabel(row['contact_name']);
    final person = Row(
      children: [
        CircleAvatar(
          backgroundColor: const Color(0xFFEDE7FF),
          foregroundColor: const Color(0xFF7435DF),
          child: Text(
            name.isEmpty
                ? 'HR'
                : name
                      .split(' ')
                      .take(2)
                      .map((s) => s.isEmpty ? '' : s[0])
                      .join(),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              Text(
                crmLabel(row['company_name']),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: crmMuted, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${row['title']}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 4),
        Text(
          '${row['notes'] ?? 'Follow up on hiring and next steps'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: crmMuted),
        ),
        const SizedBox(height: 6),
        crmBadge('Call', color: crmAccent),
      ],
    );
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        crmBadge(
          row['status'] == 'completed'
              ? 'Completed'
              : row['overdue'] == true
              ? 'Overdue'
              : 'Pending',
          color: row['overdue'] == true
              ? const Color(0xFFDF3355)
              : const Color(0xFFEE8B00),
        ),
        const SizedBox(height: 7),
        Text(
          crmTime(row, 'due_at'),
          style: const TextStyle(fontSize: 11, color: crmMuted),
        ),
      ],
    );
    final actions = Theme(
      data: Theme.of(context).copyWith(
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: const TextStyle(fontSize: 11),
            foregroundColor: crmAccent,
            side: const BorderSide(color: Color(0xFFCFDCFF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(7),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: const TextStyle(fontSize: 11),
            foregroundColor: crmAccent,
            side: const BorderSide(color: Color(0xFFCFDCFF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(7),
            ),
          ),
        ),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (row['status'] == 'pending' && api.can('companies.write'))
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await showDialog<void>(
                      context: scaffold.currentContext ?? context,
                      barrierDismissible: false,
                      builder: (_) => CRMCallDialog(
                        companyId: row['company_id'],
                        contactId: row['contact_id'],
                        contacts: const [],
                        contextLabel: row['title'],
                        catalog: catalog,
                        clock: summary,
                      ),
                    );
                    await reload();
                  },
                  icon: const Icon(Icons.call_outlined, size: 14),
                  label: const Text('Call'),
                ),
                TextButton(
                  onPressed: () => changeFollow(row, 'reschedule'),
                  child: const Text('Reschedule'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    side: const BorderSide(color: crmLine),
                  ),
                  onPressed: saving
                      ? null
                      : () => changeFollow(row, 'complete'),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Mark done'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Follow-up actions',
                  onSelected: (v) => changeFollow(row, v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(
                      value: 'cancel',
                      child: Text('Cancel follow-up'),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: referenceCard(
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 920
              ? Row(
                  children: [
                    SizedBox(width: 190, child: person),
                    const SizedBox(width: 14),
                    Expanded(child: content),
                    const SizedBox(width: 14),
                    SizedBox(width: 155, child: status),
                    const SizedBox(width: 10),
                    actions,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    person,
                    const SizedBox(height: 12),
                    content,
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [status, actions],
                    ),
                  ],
                ),
        ),
        padding: const EdgeInsets.all(12),
      ),
    );
  }

  Widget followCard(dynamic row) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: crmBox(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              crmBadge(
                row['status'] == 'completed'
                    ? 'Completed'
                    : row['overdue'] == true
                    ? 'Overdue'
                    : 'Pending',
                color: row['overdue'] == true
                    ? const Color(0xFFD51D3B)
                    : const Color(0xFFEF8B00),
              ),
              Text(
                crmTime(row, 'due_at'),
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 10,
                  color: crmMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            row['title'],
            style: const TextStyle(
              fontFamily: 'Segoe UI',
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '${crmLabel(row['contact_name'])} · ${crmLabel(row['company_name'])}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Segoe UI',
              fontSize: 11,
              color: crmMuted,
            ),
          ),
          if (row['reminder_state'] == 'available_in_app')
            Text(
              'Reminder: ${row['reminder_state'] == 'available_in_app' ? 'Available in app' : row['reminder_state'] ?? 'pending'}',
              style: const TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 10,
                color: crmMuted,
              ),
            ),
          if (row['status'] == 'pending' && api.can('companies.write'))
            Wrap(
              spacing: 6,
              children: [
                IconButton(
                  tooltip: 'Log call for this follow-up',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await showDialog<void>(
                      context: scaffold.currentContext ?? context,
                      barrierDismissible: false,
                      builder: (_) => CRMCallDialog(
                        companyId: row['company_id'],
                        contactId: row['contact_id'],
                        contacts: const [],
                        contextLabel: row['title'],
                        catalog: catalog,
                        clock: summary,
                      ),
                    );
                    await reload();
                  },
                  icon: const Icon(
                    Icons.call_outlined,
                    size: 16,
                    color: crmAccent,
                  ),
                ),
                TextButton(
                  onPressed: () => changeFollow(row, 'reschedule'),
                  child: const Text('Reschedule'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    side: const BorderSide(color: crmLine),
                  ),
                  onPressed: saving
                      ? null
                      : () => changeFollow(row, 'complete'),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Mark done'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Follow-up actions',
                  onSelected: (v) => changeFollow(row, v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(
                      value: 'cancel',
                      child: Text('Cancel follow-up'),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
      padding: const EdgeInsets.all(12),
    ),
  );
  Widget legacyFollowPanel() => crmBox(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'My follow-ups',
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          summary?['timezone'] ?? '',
          style: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 10,
            color: crmMuted,
          ),
        ),
        crmTabs(['Today', 'Upcoming', 'Completed', 'Overdue'], followTab, (v) {
          setState(() => followTab = v);
          loadQueue();
        }),
        const SizedBox(height: 14),
        if ((queue?['items'] ?? []).isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No follow-ups in this queue.',
              style: TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 12,
                color: crmMuted,
              ),
            ),
          ),
        for (final row in queue?['items'] ?? []) followCard(row),
        if ((queue?['total'] ?? 0) > 100)
          Row(
            children: [
              IconButton(
                tooltip: 'Previous follow-ups',
                onPressed: queuePage > 1
                    ? () => loadQueue(page: queuePage - 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                'Page $queuePage',
                style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
              ),
              IconButton(
                tooltip: 'Next follow-ups',
                onPressed: queuePage * 100 < (queue?['total'] ?? 0)
                    ? () => loadQueue(page: queuePage + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (api.can('companies.write') &&
            (company || (detail != null && detail['company_id'] != null))) ...[
          const Divider(color: crmLine),
          const Text(
            'Schedule follow-up',
            style: TextStyle(
              fontFamily: 'Segoe UI',
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          if (detail != null)
            CRMFollowQuickForm(
              key: followKey,
              companyId: company ? detail['id'] : detail['company_id'],
              contactId: company ? null : detail['id'],
              catalog: catalog,
              clock: summary,
              onSaved: reload,
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: followEditor,
            child: const Text('More scheduling options'),
          ),
        ],
      ],
    ),
  );
  Future<void> historyPage(int page) async {
    try {
      final value = await api.request('$crmRoot/calls?page=$page&size=20');
      if (mounted) setState(() => history = {...value, 'page': page});
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Widget callHistory() => crmBox(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Call History',
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          '${history?['total'] ?? 0} recorded calls',
          style: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 12,
            color: crmMuted,
          ),
        ),
        if ((history?['items'] ?? []).isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No calls recorded on this page.'),
          ),
        activity(history?['items'] ?? []),
        Row(
          children: [
            TextButton(
              onPressed: (history?['page'] ?? 1) > 1
                  ? () => historyPage((history['page'] as int) - 1)
                  : null,
              child: const Text('Previous'),
            ),
            Text(
              'Page ${history?['page'] ?? 1}',
              style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12),
            ),
            TextButton(
              onPressed: (history?['page'] ?? 1) * 20 < (history?['total'] ?? 0)
                  ? () => historyPage((history?['page'] ?? 1) + 1)
                  : null,
              child: const Text('Next'),
            ),
          ],
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (!api.can('companies.read')) {
      return const Scaffold(
        body: Center(
          child: Text('Internal CRM access is restricted to placement staff.'),
        ),
      );
    }
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: const Color(0xFFF1F7FD),
        checkboxTheme: const CheckboxThemeData(
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        textTheme: theme.textTheme.apply(
          bodyColor: crmInk,
          displayColor: crmInk,
          fontFamily: followPage ? 'CampusForm' : null,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          labelStyle: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 11,
            color: crmMuted,
          ),
          hintStyle: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 12,
            color: crmMuted,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            borderSide: BorderSide(color: crmLine),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            borderSide: BorderSide(color: crmLine),
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final desktop = box.maxWidth >= desktopWidth;
          return Scaffold(
            key: scaffold,
            drawer: desktop || SharedWorkspaceShell.contains(context)
                ? null
                : Drawer(child: sidebar()),
            bottomNavigationBar:
                desktop ||
                    SharedWorkspaceShell.contains(context) ||
                    MediaQuery.viewInsetsOf(context).bottom > 0
                ? null
                : MobileWorkspaceNavigation(
                    path: '/$kind',
                    onMore: () => scaffold.currentState?.openDrawer(),
                  ),
            endDrawer: Drawer(
              width: math.min(520, box.maxWidth),
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: filters(full: true),
                ),
              ),
            ),
            body: SafeArea(
              child: Row(
                children: [
                  if (desktop && !SharedWorkspaceShell.contains(context))
                    sidebar(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(box.maxWidth < 600 ? 14 : 18),
                      child: LayoutBuilder(
                        builder: (context, area) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!desktop &&
                                        !SharedWorkspaceShell.contains(context))
                                      IconButton(
                                        tooltip: 'Open navigation',
                                        onPressed: () =>
                                            scaffold.currentState?.openDrawer(),
                                        icon: const Icon(Icons.menu),
                                      ),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            area.maxWidth < 700
                                                ? (company
                                                      ? 'Companies'
                                                      : followPage
                                                      ? 'Follow-ups'
                                                      : 'Contacts')
                                                : title,
                                            style: TextStyle(
                                              fontFamily: followPage
                                                  ? 'CampusForm'
                                                  : 'Segoe UI',
                                              fontSize: followPage ? 30 : 20,
                                              height: 1.1,
                                              fontWeight: FontWeight.w800,
                                              color: crmInk,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          if (area.maxWidth >= 700)
                                            Text(
                                              company
                                                  ? 'Build stronger recruiter relationships and campus opportunities.'
                                                  : 'Manage recruiter relationships with timely follow-ups. Every conversation counts towards stronger placement opportunities.',
                                              style: const TextStyle(
                                                fontFamily: 'Segoe UI',
                                                fontSize: 12,
                                                color: crmMuted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (area.maxWidth < 700)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (api.can('companies.write'))
                                        IconButton(
                                          tooltip: company
                                              ? 'Add company'
                                              : 'Add HR contact',
                                          onPressed: () => company
                                              ? editCompany()
                                              : editContact(),
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                          ),
                                        ),
                                      PopupMenuButton<String>(
                                        tooltip: 'Workspace actions',
                                        onSelected: (v) {
                                          if (v == 'import') {
                                            importRecords();
                                          } else if (v == 'export') {
                                            exportRecords();
                                          } else {
                                            context.go(
                                              v == 'recruiters'
                                                  ? '/companies/recruiters/discover'
                                                  : '/companies/discover',
                                            );
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          if (api.can('companies.write'))
                                            const PopupMenuItem(
                                              value: 'import',
                                              child: Text('Import'),
                                            ),
                                          if (api.can('reports.read'))
                                            const PopupMenuItem(
                                              value: 'export',
                                              child: Text('Export'),
                                            ),
                                          if (api.can('companies.read'))
                                            const PopupMenuItem(
                                              value: 'recruiters',
                                              child: Text(
                                                'Discover recruiters',
                                              ),
                                            ),
                                          if (company &&
                                              api.can('companies.read'))
                                            const PopupMenuItem(
                                              value: 'companies',
                                              child: Text('Discover companies'),
                                            ),
                                        ],
                                      ),
                                    ],
                                  )
                                else
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      if (api.can('companies.write'))
                                        crmButton(
                                          'Import',
                                          Icons.file_upload_outlined,
                                          importRecords,
                                        ),
                                      if (api.can('reports.read'))
                                        crmButton(
                                          'Export',
                                          Icons.file_download_outlined,
                                          exportRecords,
                                        ),
                                      if (api.can('companies.read'))
                                        crmButton(
                                          company
                                              ? 'Discover Recruiters'
                                              : 'Discover Contacts',
                                          Icons.person_search_outlined,
                                          () => context.go(
                                            '/companies/recruiters/discover',
                                          ),
                                        ),
                                      if (company && api.can('companies.read'))
                                        crmButton(
                                          'Discover Companies',
                                          Icons.travel_explore,
                                          () =>
                                              context.go('/companies/discover'),
                                        ),
                                      if (api.can('companies.write'))
                                        crmButton(
                                          company
                                              ? 'Add Company'
                                              : 'Add HR Contact',
                                          Icons.add,
                                          () => company
                                              ? editCompany()
                                              : editContact(),
                                          primary: true,
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (area.maxWidth < 700)
                              ExpansionTile(
                                title: const Text('Workspace summary'),
                                children: [summaries(area.maxWidth)],
                              )
                            else
                              summaries(area.maxWidth),
                            const SizedBox(height: 16),
                            if (!company && !followPage) ...[
                              crmTabs(
                                ['Contacts', 'Call History', 'Follow-ups'],
                                mainTab,
                                (v) async {
                                  if (!await guardCall() || !mounted) return;
                                  setState(() => mainTab = v);
                                  if (v == 1) {
                                    final value = await api.request(
                                      '$crmRoot/calls',
                                    );
                                    if (mounted) {
                                      setState(
                                        () => history = {...value, 'page': 1},
                                      );
                                    }
                                  }
                                  if (v == 2) loadQueue();
                                },
                                compact: true,
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (followPage || mainTab == 2)
                              followPanel()
                            else if (mainTab == 1)
                              callHistory()
                            else ...[
                              if (!company || !desktop) ...[
                                if (desktop)
                                  filters()
                                else
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: search,
                                          decoration: InputDecoration(
                                            labelText: company
                                                ? 'Search companies'
                                                : 'Search contacts',
                                            prefixIcon: const Icon(
                                              Icons.search,
                                              size: 20,
                                            ),
                                          ),
                                          onChanged: (value) {
                                            debounce?.cancel();
                                            debounce = Timer(
                                              const Duration(milliseconds: 300),
                                              () => filter('q', value),
                                            );
                                          },
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Search & filters',
                                        onPressed: openPhoneFilters,
                                        icon: const Icon(Icons.tune),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 8),
                                filterChips(),
                                const SizedBox(height: 4),
                              ],
                              if (desktop && company) companyPaneControl(),
                              if (desktop)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      flex: company
                                          ? (companyListShare * 100).round()
                                          : 43,
                                      child: Column(
                                        children: [
                                          if (company)
                                            crmBox(
                                              Column(
                                                children: [
                                                  crmTabs(
                                                    [
                                                      'Companies',
                                                      'HR Contacts',
                                                    ],
                                                    0,
                                                    (v) {
                                                      if (v == 1) {
                                                        navigate('/contacts');
                                                      }
                                                    },
                                                    compact: true,
                                                  ),
                                                  const SizedBox(height: 14),
                                                  filters(),
                                                  const SizedBox(height: 10),
                                                  filterChips(),
                                                ],
                                              ),
                                              padding: const EdgeInsets.all(14),
                                            ),
                                          LayoutBuilder(
                                            builder: (c, b) =>
                                                recordList(b.maxWidth),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (company)
                                      Semantics(
                                        label: 'Drag to resize company panes',
                                        child: MouseRegion(
                                          cursor:
                                              SystemMouseCursors.resizeColumn,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onHorizontalDragUpdate: (event) {
                                              setState(
                                                () => companyListShare =
                                                    (companyListShare +
                                                            event.delta.dx /
                                                                area.maxWidth)
                                                        .clamp(.50, .65),
                                              );
                                              rememberCompany();
                                            },
                                            child: const SizedBox(
                                              width: 22,
                                              height: 160,
                                              child: Center(
                                                child: Icon(
                                                  Icons.drag_indicator,
                                                  size: 18,
                                                  color: crmMuted,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    else
                                      const SizedBox(width: 14),
                                    Expanded(
                                      flex: company
                                          ? ((1 - companyListShare) * 100)
                                                .round()
                                          : 31,
                                      child: detailPanel(),
                                    ),
                                    if (!company) ...[
                                      const SizedBox(width: 14),
                                      Expanded(flex: 26, child: followPanel()),
                                    ],
                                  ],
                                )
                              else
                                recordList(area.maxWidth),
                            ],
                            if (saving)
                              const LinearProgressIndicator(minHeight: 2),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class CRMDateField extends StatelessWidget {
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  const CRMDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_month_outlined, size: 16),
    label: Text(
      '$label: ${value.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}',
      style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
    ),
    onPressed: () async {
      final day = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (day == null || !context.mounted) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(value),
      );
      if (time != null) {
        onChanged(
          DateTime(day.year, day.month, day.day, time.hour, time.minute),
        );
      }
    },
  );
}

class CRMCallDialog extends StatefulWidget {
  final String contextLabel;
  final String companyId;
  final String? contactId;
  final List<dynamic> contacts;
  final dynamic catalog, clock;
  const CRMCallDialog({
    this.contextLabel = '',
    super.key,
    required this.companyId,
    this.contactId,
    required this.contacts,
    required this.catalog,
    required this.clock,
  });
  @override
  State<CRMCallDialog> createState() => _CRMCallDialogState();
}

class _CRMCallDialogState extends State<CRMCallDialog> {
  final form = GlobalKey<_CRMCallFormState>();
  Future<void> close() async {
    if (form.currentState?.dirty == true) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard unsaved call?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) close();
    },
    child: Dialog(
      child: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Log call',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close call form',
                    onPressed: close,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (widget.contextLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    widget.contextLabel,
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 12,
                      color: crmMuted,
                    ),
                  ),
                ),
              CRMCallForm(
                key: form,
                companyId: widget.companyId,
                contactId: widget.contactId,
                contacts: widget.contacts,
                catalog: widget.catalog,
                clock: widget.clock,
                onSaved: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CRMCallForm extends StatefulWidget {
  final List<dynamic> contacts;
  final String companyId;
  final String? contactId;
  final dynamic catalog, clock;
  final VoidCallback onSaved;
  const CRMCallForm({
    super.key,
    required this.companyId,
    this.contactId,
    required this.catalog,
    required this.clock,
    required this.onSaved,
    this.contacts = const [],
  });
  @override
  State<CRMCallForm> createState() => _CRMCallFormState();
}

class _CRMCallFormState extends State<CRMCallForm> {
  String? callDriveId;
  String? chosenContact;
  final notes = TextEditingController(),
      duration = TextEditingController(text: '00:00'),
      followTitle = TextEditingController();
  String direction = 'outbound', outcome = 'connected';
  bool follow = false, busy = false, dirty = false;
  String? error;
  late DateTime occurred, due;
  late String requestKey;
  @override
  void initState() {
    super.initState();
    chosenContact = widget.contactId;
    occurred =
        DateTime.tryParse(widget.clock?['local_now'] ?? '') ?? DateTime.now();
    due = occurred.add(const Duration(days: 1));
    requestKey =
        'call-${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(100000000)}';
  }

  @override
  void dispose() {
    notes.dispose();
    duration.dispose();
    followTitle.dispose();
    super.dispose();
  }

  Future<String> utc(DateTime date) async {
    final value = await api.request(
      '$crmRoot/time/resolve?${Uri(queryParameters: {'local': date.toIso8601String().substring(0, 16)}).query}',
    );
    return value['utc'];
  }

  Future<void> save() async {
    final parts = duration.text.split(':');
    final minutes = parts.length == 2 ? int.tryParse(parts[0]) : null;
    final seconds = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (minutes == null ||
        seconds == null ||
        seconds < 0 ||
        seconds > 59 ||
        minutes < 0 ||
        minutes * 60 + seconds > 86400) {
      setState(() => error = 'Enter duration as MM:SS, up to 24 hours.');
      return;
    }
    if (follow && followTitle.text.trim().length < 2) {
      setState(() => error = 'Enter a follow-up title.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '$crmRoot/calls',
        method: 'POST',
        data: {
          'company_id': widget.companyId,
          'contact_id': chosenContact,
          'drive_id': callDriveId,
          'direction': direction,
          'occurred_at': await utc(occurred),
          'duration_seconds': minutes * 60 + seconds,
          'outcome': outcome,
          'notes': notes.text,
          'request_key': requestKey,
          if (follow)
            'follow_up': {
              'company_id': widget.companyId,
              'contact_id': chosenContact,
              'drive_id': callDriveId,
              'title': followTitle.text,
              'due_at': await utc(due),
              'assigned_to': api.user!['id'],
              'reminder_minutes': 30,
            },
        },
      );
      if (mounted) {
        setState(() => dirty = false);
        notes.clear();
        toast(context, follow ? 'Call and follow-up saved.' : 'Call saved.');
        requestKey =
            'call-${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(100000000)}';
        duration.text = '00:00';
        followTitle.clear();
        follow = false;
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => crmBox(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.contacts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              initialValue: chosenContact,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'HR contact'),
              items: [
                for (final contact in widget.contacts)
                  DropdownMenuItem(
                    value: contact['id'],
                    child: Text(contact['full_name']),
                  ),
              ],
              onChanged: (v) => setState(() {
                chosenContact = v;
                dirty = true;
              }),
            ),
          ),
        const Row(
          children: [
            Icon(Icons.call, color: Color(0xFF009C75), size: 18),
            SizedBox(width: 10),
            Text(
              'Log a call',
              style: TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Logged by ${api.user?['name'] ?? 'current staff'} · ${widget.clock?['timezone'] ?? 'College timezone'}',
          style: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 10,
            color: crmMuted,
          ),
        ),
        const SizedBox(height: 8),
        CRMDateField(
          label: 'Call time',
          value: occurred,
          onChanged: (v) => setState(() {
            occurred = v;
            dirty = true;
          }),
        ),
        const SizedBox(height: 12),
        Remote(
          path:
              '$operationsRoot/drives?company_id=${widget.companyId}&size=100',
          builder: (data, _) => SearchableOptionField(
            value: callDriveId,
            label: 'Related recruitment drive (optional)',
            options: {for (final d in data['items'] ?? []) d['id']: d['title']},
            onChanged: (v) => setState(() {
              callDriveId = v;
              dirty = true;
            }),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: direction,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Direction'),
                items: const [
                  DropdownMenuItem(
                    value: 'outbound',
                    child: Text(
                      'Outbound',
                      style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'inbound',
                    child: Text(
                      'Inbound',
                      style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => direction = v!),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: outcome,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Outcome'),
                items: [
                  for (final v in [
                    'connected',
                    'no_answer',
                    'busy',
                    'callback_requested',
                    'wrong_number',
                    'not_interested',
                  ])
                    DropdownMenuItem(
                      value: v,
                      child: Text(
                        fieldLabel(v),
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() {
                  outcome = v!;
                  dirty = true;
                }),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 72,
              child: TextField(
                controller: duration,
                style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
                decoration: const InputDecoration(labelText: 'MM:SS'),
                onChanged: (_) => dirty = true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        TextField(
          controller: notes,
          maxLength: 5000,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Call notes',
            counterText: '',
          ),
          onChanged: (_) => dirty = true,
        ),
        CheckboxListTile(
          minTileHeight: 32,
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Schedule the next follow-up',
            style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
          ),
          value: follow,
          onChanged: busy ? null : (v) => setState(() => follow = v!),
        ),
        if (follow) ...[
          TextField(
            controller: followTitle,
            decoration: const InputDecoration(labelText: 'Follow-up title'),
          ),
          const SizedBox(height: 10),
          CRMDateField(
            label: 'Due',
            value: due,
            onChanged: (v) => setState(() => due = v),
          ),
        ],
        if (error != null)
          Text(
            error!,
            style: const TextStyle(
              fontFamily: 'Segoe UI',
              color: Colors.red,
              fontSize: 11,
            ),
          ),
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 10),
        crmButton(
          follow ? 'Save Call & Follow-up' : 'Save Call',
          Icons.check,
          busy ? null : save,
          primary: true,
        ),
        const SizedBox(height: 8),
        const Text(
          'Dialer actions do not log outcomes, record audio, or measure duration.',
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 10,
            color: crmMuted,
          ),
        ),
      ],
    ),
    color: const Color(0xFFF8FAFE),
    padding: const EdgeInsets.all(12),
  );
}

class CRMFollowDialog extends StatefulWidget {
  final String companyId;
  final String? contactId;
  final dynamic catalog, clock, existing;
  const CRMFollowDialog({
    super.key,
    required this.companyId,
    this.contactId,
    required this.catalog,
    required this.clock,
    this.existing,
  });
  @override
  State<CRMFollowDialog> createState() => _CRMFollowDialogState();
}

class _CRMFollowDialogState extends State<CRMFollowDialog> {
  late final TextEditingController title, notes;
  late DateTime due;
  late String owner;
  String priority = 'normal', channel = 'phone';
  int? reminder = 30;
  String? driveId, error;
  List<dynamic> drives = [], contacts = [];
  String? chosenContact;
  bool busy = false, dirty = false;
  @override
  void initState() {
    super.initState();
    chosenContact = widget.contactId;
    title = TextEditingController(text: widget.existing?['title'] ?? '');
    notes = TextEditingController(text: widget.existing?['notes'] ?? '');
    due = DateTime.tryParse(widget.clock?['local_now'] ?? '') ?? DateTime.now();
    due = widget.existing == null
        ? due.add(const Duration(days: 1))
        : (DateTime.tryParse(
                widget.existing?['local_times']?['due_at'] ?? '',
              ) ??
              DateTime.parse(widget.existing['due_at']).toLocal());
    owner = widget.existing?['assigned_to'] ?? api.user!['id'];
    priority = widget.existing?['priority'] ?? 'normal';
    channel = widget.existing?['channel'] ?? 'phone';
    reminder = widget.existing?['reminder_minutes'] ?? 30;
    loadDrives();
  }

  Future<void> loadDrives() async {
    try {
      final data = await api.request('$crmRoot/companies/${widget.companyId}');
      if (mounted) {
        setState(() {
          drives = data['drives'];
          contacts = (data['contacts'] as List)
              .where((c) => c['contact_status'] == 'active')
              .toList();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().length < 2) {
      setState(() => error = 'Enter a follow-up title.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final resolved = await api.request(
        '$crmRoot/time/resolve?${Uri(queryParameters: {'local': due.toIso8601String().substring(0, 16)}).query}',
      );
      if (widget.existing != null) {
        await api.request(
          '$crmRoot/follow-ups/${widget.existing['id']}',
          method: 'PATCH',
          data: {
            'expected_version': widget.existing['record_version'],
            'action': 'edit',
            'assigned_to': owner,
            'priority': priority,
            'channel': channel,
            'reminder_minutes': reminder,
            'title': title.text,
            'notes': notes.text,
            'due_at': resolved['utc'],
          },
        );
      } else {
        await api.request(
          '$crmRoot/follow-ups',
          method: 'POST',
          data: {
            'company_id': widget.companyId,
            'contact_id': chosenContact,
            'title': title.text,
            'notes': notes.text,
            'due_at': resolved['utc'],
            'assigned_to': owner,
            'priority': priority,
            'channel': channel,
            'reminder_minutes': reminder,
            'drive_id': driveId,
          },
        );
      }
      if (mounted) {
        dirty = false;
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, result) async {
      if (!didPop) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Discard unsaved follow-up?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        );
        if (yes == true && context.mounted) {
          setState(() => dirty = false);
          Navigator.pop(context);
        }
      }
    },
    child: AlertDialog(
      title: Text(
        widget.existing == null
            ? 'Schedule follow-up'
            : 'Edit / reschedule follow-up',
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Due time in ${widget.clock?['timezone'] ?? 'college timezone'}',
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 12,
                  color: crmMuted,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.existing == null && contacts.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: chosenContact ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'HR contact (optional)',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('No specific contact'),
                    ),
                    for (final c in contacts)
                      DropdownMenuItem(
                        value: c['id'],
                        child: Text(c['full_name']),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    chosenContact = v == '' ? null : v;
                    dirty = true;
                  }),
                ),
                const SizedBox(height: 14),
              ],
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Title *'),
                onChanged: (_) => dirty = true,
              ),
              const SizedBox(height: 14),
              CRMDateField(
                label: 'Due date & time',
                value: due,
                onChanged: (v) => setState(() {
                  due = v;
                  dirty = true;
                }),
              ),
              const SizedBox(height: 14),
              ...[
                DropdownButtonFormField<String>(
                  initialValue: owner,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Assigned to'),
                  items: [
                    for (final user in widget.catalog?['users'] ?? [])
                      DropdownMenuItem(
                        value: user['id'],
                        child: Text(user['name']),
                      ),
                  ],
                  onChanged: api.can('admin.write')
                      ? (v) => setState(() => owner = v!)
                      : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: [
                    for (final p in ['low', 'normal', 'high'])
                      DropdownMenuItem(value: p, child: Text(fieldLabel(p))),
                  ],
                  onChanged: (v) => priority = v!,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: channel,
                  decoration: const InputDecoration(labelText: 'Channel'),
                  items: [
                    for (final p in ['phone', 'email', 'meeting', 'other'])
                      DropdownMenuItem(value: p, child: Text(fieldLabel(p))),
                  ],
                  onChanged: (v) => channel = v!,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int>(
                  initialValue: reminder,
                  decoration: const InputDecoration(
                    labelText: 'In-app reminder',
                  ),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('At due time')),
                    DropdownMenuItem(
                      value: 15,
                      child: Text('15 minutes before'),
                    ),
                    DropdownMenuItem(
                      value: 30,
                      child: Text('30 minutes before'),
                    ),
                    DropdownMenuItem(value: 60, child: Text('1 hour before')),
                    DropdownMenuItem(value: 1440, child: Text('1 day before')),
                  ],
                  onChanged: (v) => reminder = v,
                ),
                if (drives.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: driveId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Related placement drive (optional)',
                    ),
                    items: [
                      for (final d in drives)
                        DropdownMenuItem(
                          value: d['id'],
                          child: Text(d['title']),
                        ),
                    ],
                    onChanged: (v) => driveId = v,
                  ),
                ],
              ],
              const SizedBox(height: 14),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Notes'),
                onChanged: (_) => dirty = true,
              ),
              if (error != null)
                Text(
                  error!,
                  style: const TextStyle(
                    fontFamily: 'Segoe UI',
                    color: Colors.red,
                  ),
                ),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.maybePop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(
            widget.existing == null ? 'Create Follow-up' : 'Save changes',
          ),
        ),
      ],
    ),
  );
}

class CRMFollowQuickForm extends StatefulWidget {
  final String companyId;
  final String? contactId;
  final dynamic catalog, clock;
  final VoidCallback onSaved;
  const CRMFollowQuickForm({
    super.key,
    required this.companyId,
    this.contactId,
    required this.catalog,
    required this.clock,
    required this.onSaved,
  });
  @override
  State<CRMFollowQuickForm> createState() => _CRMFollowQuickFormState();
}

class _CRMFollowQuickFormState extends State<CRMFollowQuickForm> {
  final title = TextEditingController();
  final notes = TextEditingController();
  late DateTime due;
  late String owner;
  int reminder = 30;
  bool busy = false, dirty = false;
  String? error;
  @override
  void initState() {
    super.initState();
    due =
        (DateTime.tryParse(widget.clock?['local_now'] ?? '') ?? DateTime.now())
            .add(const Duration(days: 1));
    owner = api.user!['id'];
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().length < 2) {
      setState(() => error = 'Enter a follow-up title.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final resolved = await api.request(
        '$crmRoot/time/resolve?${Uri(queryParameters: {'local': due.toIso8601String().substring(0, 16)}).query}',
      );
      await api.request(
        '$crmRoot/follow-ups',
        method: 'POST',
        data: {
          'company_id': widget.companyId,
          'contact_id': widget.contactId,
          'title': title.text,
          'notes': notes.text,
          'due_at': resolved['utc'],
          'assigned_to': owner,
          'reminder_minutes': reminder,
        },
      );
      if (mounted) {
        title.clear();
        notes.clear();
        dirty = false;
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: title,
        onChanged: (_) => dirty = true,
        decoration: const InputDecoration(labelText: 'Follow-up title *'),
      ),
      const SizedBox(height: 12),
      CRMDateField(
        label: 'Due',
        value: due,
        onChanged: (v) => setState(() {
          due = v;
          dirty = true;
        }),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: owner,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Assigned to'),
        items: [
          for (final u in widget.catalog?['users'] ?? [])
            DropdownMenuItem(
              value: u['id'],
              child: Text(
                u['name'],
                style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
              ),
            ),
        ],
        onChanged: api.can('admin.write')
            ? (v) {
                owner = v!;
                dirty = true;
              }
            : null,
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        initialValue: reminder,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'In-app reminder'),
        items: const [
          DropdownMenuItem(
            value: 0,
            child: Text(
              'At due time',
              style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
            ),
          ),
          DropdownMenuItem(
            value: 30,
            child: Text(
              '30 minutes before',
              style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
            ),
          ),
          DropdownMenuItem(
            value: 60,
            child: Text(
              '1 hour before',
              style: TextStyle(fontFamily: 'Segoe UI', fontSize: 11),
            ),
          ),
        ],
        onChanged: (v) {
          reminder = v!;
          dirty = true;
        },
      ),
      const SizedBox(height: 12),
      TextField(
        controller: notes,
        maxLines: 3,
        maxLength: 500,
        onChanged: (_) => dirty = true,
        decoration: const InputDecoration(
          labelText: 'Notes (optional)',
          hintText: 'Add any additional notes, agenda or context...',
        ),
      ),
      if (error != null)
        Text(error!, style: const TextStyle(color: Colors.red)),
      if (busy) const LinearProgressIndicator(),
      const SizedBox(height: 12),
      crmButton(
        'Create Follow-up',
        Icons.event_available_outlined,
        busy ? null : save,
        primary: true,
      ),
    ],
  );
}

class CRMImportDialog extends StatefulWidget {
  final String kind;
  const CRMImportDialog({super.key, required this.kind});
  @override
  State<CRMImportDialog> createState() => _CRMImportDialogState();
}

class _CRMImportDialogState extends State<CRMImportDialog> {
  dynamic preview, columnInfo;
  bool busy = false, ack = false;
  String? error;
  Map<String, dynamic> columnMap = {};
  List<int>? fileBytes;
  String? fileName;
  Future<void> upload() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
    );
    if (file == null) return;
    fileBytes = await file.readAsBytes();
    fileName = file.name;
    columnMap = {};
    setState(() {
      busy = true;
      error = null;
      preview = null;
      columnInfo = null;
    });
    try {
      final result = await api.request(
        '$crmRoot/${widget.kind}/import/columns',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(fileBytes!, filename: fileName),
        }),
      );
      if (mounted) {
        setState(() {
          columnInfo = result;
          columnMap = Map<String, dynamic>.from(result['mapping']);
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> validateFile() async {
    if (fileBytes == null) return;
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final result = await api.request(
        '$crmRoot/${widget.kind}/import/preview',
        method: 'POST',
        data: FormData.fromMap({
          'mapping': jsonEncode(columnMap),
          'file': MultipartFile.fromBytes(fileBytes!, filename: fileName),
        }),
      );
      if (mounted) {
        setState(() {
          preview = result;
          columnMap = Map<String, dynamic>.from(result['mapping'] ?? {});
          ack = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Import ${widget.kind}'),
    content: SizedBox(
      width: 650,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Choose your Excel or CSV file, match its columns, then review validation and duplicate checks. Up to 500 rows / 2 MB. You can also start from a template.',
            ),
            const SizedBox(height: 14),
            if (widget.kind == 'contacts')
              const Text(
                'Use company_id from the company profile or its exact company name. Shared phone/email values require explicit review.',
              ),
            if (columnInfo != null && preview?['status'] != 'completed') ...[
              const SizedBox(height: 16),
              Text(fileName ?? ''),
              ImportColumnMapper(
                columns: columnInfo['columns'],
                fields: columnInfo['template_fields'],
                requiredFields: columnInfo['required_fields'],
                samples: Map<String, dynamic>.from(columnInfo['sample']),
                mapping: columnMap,
                enabled: !busy,
                onChanged: (source, target) => setState(() {
                  columnMap[source] = target;
                  preview = null;
                  ack = false;
                }),
              ),
              FilledButton.icon(
                onPressed:
                    busy ||
                        !ImportColumnMapper.isValid(
                          columnMap,
                          columnInfo['required_fields'],
                        )
                    ? null
                    : validateFile,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Validate mapped data & preview'),
              ),
              const SizedBox(height: 14),
            ],
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ImportTemplateButtons(
                  path: '$crmRoot/${widget.kind}/import/template',
                  filename: '${widget.kind}-template',
                  enabled: !busy,
                ),
                crmButton(
                  'Choose Excel / CSV file',
                  Icons.upload_file_outlined,
                  busy ? null : upload,
                  primary: true,
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  color: Colors.red,
                ),
              ),
            if (preview != null) ...[
              const SizedBox(height: 16),
              Text(
                preview['status'] == 'completed'
                    ? 'Import complete: ${preview['created']} records saved'
                    : '${preview['created']} valid rows · ${(preview['errors'] as List).length} errors · ${(preview['warnings'] as List).length} duplicate warnings',
              ),
              for (final row in (preview['errors'] ?? []))
                Text(
                  'Row ${row['row']}: ${row['message']}',
                  style: const TextStyle(
                    fontFamily: 'Segoe UI',
                    color: Colors.red,
                  ),
                ),
              for (final row in (preview['warnings'] ?? []))
                Text('Row ${row['row']}: ${row['message']}'),
              for (final row in (preview['preview'] as List? ?? []).take(10))
                Text('Row ${row['row']}: ${row['name']}'),
              if ((preview['warnings'] as List? ?? []).isNotEmpty)
                CheckboxListTile(
                  value: ack,
                  onChanged: (v) => setState(() => ack = v!),
                  title: const Text(
                    'I reviewed these matches and want separate contacts.',
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      if (preview != null &&
          preview['status'] != 'completed' &&
          (preview['errors'] as List).isEmpty &&
          ((preview['warnings'] as List).isEmpty || ack))
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    final result = await api.request(
                      '$crmRoot/${widget.kind}/import/confirm',
                      method: 'POST',
                      data: {
                        'id': preview['id'],
                        'acknowledge_duplicates': ack,
                      },
                    );
                    if (mounted) setState(() => preview = result);
                  } catch (e) {
                    if (mounted) setState(() => error = errorText(e));
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: const Text('Confirm import'),
        ),
    ],
  );
}

/// One transaction saves the company and contacts; drafts survive refresh.
class CRMCompanyOnboarding extends StatefulWidget {
  final List<FieldSpec> fields;
  final dynamic initial, catalog;
  final bool startWithDetails;
  const CRMCompanyOnboarding({
    super.key,
    required this.fields,
    this.initial,
    this.catalog,
    this.startWithDetails = false,
  });
  @override
  State<CRMCompanyOnboarding> createState() => _CRMCompanyOnboardingState();
}

class _CRMCompanyOnboardingState extends State<CRMCompanyOnboarding> {
  Map<String, dynamic>? company;
  final contacts = <Map<String, dynamic>>[];
  bool busy = true,
      changed = false,
      closing = false,
      duplicate = false,
      acknowledge = false;
  String? error;
  int? draftVersion, failedContact, companyVersion;
  String requestKey =
      'onboard-${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 30)}';
  String get draftPath =>
      '$crmRoot/onboarding/drafts/${widget.initial?['id'] ?? 'new'}';
  @override
  void initState() {
    super.initState();
    companyVersion = widget.initial?['record_version'];
    workspaceDrafts[this] = (dirty: () => changed, busy: () => busy);
    restore();
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    super.dispose();
  }

  Future<void> restore() async {
    try {
      final result = await api.request(draftPath);
      if (!mounted) return;
      final draft = result['draft'];
      draftVersion = result['record_version'];
      if (draft != null) {
        requestKey = draft['request_key'] ?? requestKey;
        companyVersion = draft['company_version'] ?? companyVersion;
        company = (draft['company'] as Map).isEmpty
            ? null
            : Map<String, dynamic>.from(draft['company']);
        contacts.addAll(
          (draft['contacts'] as List).map((c) => Map<String, dynamic>.from(c)),
        );
      } else {
        for (final c in widget.initial?['contacts'] ?? []) {
          contacts.add({
            for (final f in crmContactFields(widget.catalog)) f.key: c[f.key],
            'id': c['id'],
            'expected_version': c['record_version'],
          });
        }
      }
    } catch (e) {
      error = 'Could not restore draft: ${errorText(e)}';
    }
    if (mounted) {
      setState(() => busy = false);
      if (widget.startWithDetails) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) editCompany();
        });
      }
    }
  }

  Future<void> persistDraft() async {
    final result = await api.request(
      draftPath,
      method: 'PUT',
      data: {
        'company': company ?? {},
        'contacts': contacts,
        'expected_version': draftVersion,
        'request_key': requestKey,
        'company_version': companyVersion,
      },
    );
    draftVersion = result['record_version'];
  }

  void modified() {
    changed = true;
    requestKey =
        'onboard-${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 30)}';
    acknowledge = false;
  }

  Future<void> editCompany() async {
    final saved = await showCRMGuidedEditor(
      context,
      'Step 1: Company details',
      widget.fields,
      company ??
          widget.initial ??
          {'status': 'prospect', 'hiring_status': 'unknown'},
      (values) async {
        final previous = company;
        company = values;
        modified();
        try {
          await persistDraft();
        } catch (_) {
          company = previous;
          rethrow;
        }
        if (mounted) setState(() {});
      },
      onStepSaved: (values) async {
        final previous = company;
        company = values;
        modified();
        try {
          await persistDraft();
        } catch (_) {
          company = previous;
          rethrow;
        }
        if (mounted) setState(() {});
      },
    );
    if (saved != true &&
        widget.startWithDetails &&
        company == null &&
        contacts.isEmpty &&
        mounted) {
      await close();
    }
  }

  Future<void> editContact([int? index]) async {
    await showCRMGuidedEditor(
      context,
      'Step 2: HR contact',
      crmContactFields(widget.catalog),
      index == null
          ? {
              'preferred_channel': 'email',
              'contact_status': 'active',
              'is_primary': 'false',
            }
          : contacts[index],
      (values) async {
        final previous = index == null ? null : contacts[index];
        final contact = {...?previous, ...values};
        if (index == null) {
          contacts.add(contact);
        } else {
          contacts[index] = contact;
        }
        modified();
        try {
          await persistDraft();
        } catch (_) {
          if (index == null) {
            contacts.removeLast();
          } else {
            contacts[index] = previous!;
          }
          rethrow;
        }
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> close() async {
    if (busy) return;
    setState(() => closing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
      duplicate = false;
    });
    try {
      if (acknowledge && failedContact != null) {
        contacts[failedContact!]['acknowledge_duplicates'] = true;
      }
      await persistDraft();
      await api.request(
        '$crmRoot/onboarding',
        method: 'POST',
        data: {
          'company': company,
          'company_id': widget.initial?['id'],
          'expected_version': companyVersion,
          'request_key': requestKey,
          'contacts': [
            for (final contact in contacts)
              {
                ...contact,
                'is_primary':
                    contact['is_primary'] == true ||
                    contact['is_primary'] == 'true',
              },
          ],
        },
      );
      try {
        await api.request(
          draftPath,
          method: 'DELETE',
          query: {'expected_version': draftVersion},
        );
      } catch (_) {
        /* already committed */
      }
      if (mounted) {
        changed = false;
        setState(() => closing = true);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) {
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          if (e is DioException) {
            final detail = e.response?.data?['detail'];
            if (detail is Map) {
              failedContact = detail['contact_index'];
              duplicate = detail['duplicates'] != null;
              if (failedContact != null) {
                error = 'HR contact ${failedContact! + 1}: $error';
              }
            }
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: closing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !busy) close();
    },
    child: AlertDialog(
      title: Text(
        widget.initial == null
            ? 'Review Company & HR Contacts'
            : 'Edit company & HR contacts',
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Review the company details, add HR contacts, then save everything together. Completed details are kept in a private draft.',
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: busy ? null : editCompany,
                child: Text(
                  company == null
                      ? 'Enter company details'
                      : 'Edit company details',
                ),
              ),
              if (company != null) Text('${company!['name'] ?? ''}'),
              for (int i = 0; i < contacts.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${contacts[i]['full_name']}'),
                  subtitle: Text(
                    contacts[i]['id'] == null
                        ? 'New contact'
                        : 'Existing contact',
                  ),
                  onTap: busy ? null : () => editContact(i),
                  trailing: contacts[i]['id'] != null
                      ? null
                      : IconButton(
                          tooltip: 'Remove draft contact',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: busy
                              ? null
                              : () async {
                                  final removed = contacts.removeAt(i);
                                  setState(() => busy = true);
                                  modified();
                                  try {
                                    await persistDraft();
                                    if (mounted) {
                                      setState(modified);
                                    }
                                  } catch (e) {
                                    contacts.insert(i, removed);
                                    if (mounted) {
                                      setState(() => error = errorText(e));
                                    }
                                  } finally {
                                    if (mounted) setState(() => busy = false);
                                  }
                                },
                        ),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => editContact(),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Add HR contact'),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.red)),
              if (duplicate)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'I reviewed this duplicate. Keep as a separate contact.',
                  ),
                  value: acknowledge,
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          acknowledge = v!;
                          requestKey =
                              'onboard-${DateTime.now().microsecondsSinceEpoch}';
                        }),
                ),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : close,
          child: const Text('Close (keep draft)'),
        ),
        FilledButton(
          onPressed: busy || company == null || company!.isEmpty ? null : save,
          child: const Text('Save company & contacts'),
        ),
      ],
    ),
  );
}
