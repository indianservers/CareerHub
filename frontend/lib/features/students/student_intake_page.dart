part of '../../main.dart';

String intakeUuid() {
  final random = math.Random.secure();
  final hex = List.generate(32, (_) => random.nextInt(16).toRadixString(16));
  hex[12] = '4';
  hex[16] = (8 + random.nextInt(4)).toRadixString(16);
  final s = hex.join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

String semesterRoman(dynamic number) {
  const labels = [
    '',
    'I',
    'II',
    'III',
    'IV',
    'V',
    'VI',
    'VII',
    'VIII',
    'IX',
    'X',
    'XI',
    'XII',
    'XIII',
    'XIV',
    'XV',
    'XVI',
    'XVII',
    'XVIII',
    'XIX',
    'XX',
  ];
  final value = int.tryParse('$number') ?? 0;
  return value > 0 && value < labels.length ? labels[value] : '$number';
}

Map<String, String>? studentMasterOptions(
  dynamic source,
  String key,
  Map values, {
  String section = '',
}) {
  final assisted = assistedOptions(source, section, key, values);
  if (assisted != null) return assisted;
  final choices = source?['entry_choices'];
  if (choices == null) return null;
  dynamic list;
  if (key == 'state') {
    list =
        choices['states_by_country']?['${values['country'] ?? 'India'}'] ?? [];
  } else {
    list = choices['lists']?[key];
  }
  if (list == null || ((list as List).isEmpty && key != 'state')) return null;
  return {
    for (final value in list) '$value': '$value',
    if (values[key] != null &&
        '${values[key]}'.isNotEmpty &&
        !list.contains(values[key]))
      '${values[key]}': '${values[key]} (existing value)',
  };
}

class StudentIntakePage extends StatefulWidget {
  final String? draftId;
  const StudentIntakePage({super.key, this.draftId});
  @override
  State<StudentIntakePage> createState() => _StudentIntakePageState();
}

class _StudentIntakePageState extends State<StudentIntakePage> {
  late String draftId = widget.draftId ?? intakeUuid();
  dynamic schema, catalog, references;
  final master = <String, dynamic>{};
  final sections = <String, List<Map<String, dynamic>>>{};
  final educationPlaceholders = <String, Map<String, dynamic>>{};
  final familyPlaceholders = <String, Map<String, dynamic>>{};
  final semesterPlaceholders = <String, Map<String, dynamic>>{};
  String? selectedDegreeKey;
  final fixedPlaceholders = <String, Map<String, dynamic>>{};
  final entryForm = GlobalKey<FormState>();
  bool compactEntry = false, showEntryTips = true;
  bool essentialsOnly = true;
  bool sameAddress = false;
  int addressRevision = 0;
  int tab = 0, version = 0;
  bool busy = false, dirty = false;
  String? error, studentId;
  String saved = 'Draft not saved';
  dynamic photoBytes;
  String photoName = '';
  String? photoAttachmentId;
  bool photoPending = false;
  final documents = <Map<String, dynamic>>[];
  final recordIds = <String, String>{};
  final icons = [
    Icons.person_outline,
    Icons.badge_outlined,
    Icons.contact_mail_outlined,
    Icons.family_restroom,
    Icons.school_outlined,
    Icons.history_edu,
    Icons.menu_book_outlined,
    Icons.fact_check_outlined,
    Icons.code,
    Icons.workspace_premium_outlined,
    Icons.work_outline,
    Icons.track_changes,
    Icons.timeline,
    Icons.description_outlined,
    Icons.verified_user_outlined,
  ];
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
    load();
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    super.dispose();
  }

  void updateEntry(VoidCallback change) => setState(change);

  Future<void> load() async {
    try {
      final data = await Future.wait([
        api.request('/v1/student-intake/schema'),
        api.request('/catalog'),
        api.request('/v1/student-schema'),
        if (widget.draftId != null)
          api.request('/v1/student-intake/drafts/$draftId'),
      ]);
      if (!mounted) return;
      setState(() {
        schema = data[0];
        catalog = data[1];
        if (widget.draftId == null && master.isEmpty) {
          master.addAll(api.studentEntryDefaults);
        }
        references = data[2]['references'];
        if (data.length > 3) {
          final draft = data[3];
          version = draft['record_version'];
          studentId = draft['student_id'];
          master.addAll(Map<String, dynamic>.from(draft['payload']['master']));
          (draft['payload']['sections'] as Map).forEach(
            (k, v) => sections[k] = (v as List)
                .map((r) => Map<String, dynamic>.from(r))
                .toList(),
          );
          for (final attachment in draft['attachments'] ?? []) {
            if (attachment['kind'] == 'photo') {
              photoAttachmentId = attachment['id'];
              photoName = attachment['name'];
            } else {
              documents.add({
                ...Map<String, dynamic>.from(attachment),
                'saved_target': attachment['target'],
              });
            }
          }
          saved = 'Saved draft restored';
        }
      });
      if (photoAttachmentId != null) {
        final bytes = await api.request(
          '/v1/student-intake/drafts/$draftId/attachments/$photoAttachmentId',
          responseType: ResponseType.bytes,
        );
        if (mounted) {
          setState(
            () => photoBytes = Uint8List.fromList(List<int>.from(bytes)),
          );
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<bool> saveDraft() async {
    try {
      final degree = sections['degrees']?.firstOrNull;
      if (degree != null) {
        for (final row in sections['semesters'] ?? <Map<String, dynamic>>[]) {
          row['degree_enrollment_id'] ??= '@${degree['_key']}';
          final start = int.tryParse('${degree['start_year']}');
          final number = int.tryParse('${row['number']}');
          if (row['academic_year'] == null && start != null && number != null) {
            final year = start + ((number - 1) ~/ 2);
            row['academic_year'] =
                '$year-${(year + 1).toString().substring(2)}';
          }
        }
      }
      final response = await api.request(
        '/v1/student-intake/drafts/$draftId',
        method: 'PUT',
        data: {
          'expected_version': version,
          'payload': {
            'master': master,
            'sections': {
              for (final entry in sections.entries)
                entry.key: entry.value
                    .where((row) => hasEnteredValues(entry.key, row))
                    .toList(),
            },
          },
        },
      );
      version = response['record_version'];
      if (photoPending && photoBytes != null) {
        final uploaded = await api.request(
          '/v1/student-intake/drafts/$draftId/attachments',
          method: 'POST',
          data: FormData.fromMap({
            'expected_version': version,
            'kind': 'photo',
            'file': MultipartFile.fromBytes(
              photoBytes,
              filename: photoName,
              contentType: DioMediaType.parse(
                photoName.toLowerCase().endsWith('.png')
                    ? 'image/png'
                    : 'image/jpeg',
              ),
            ),
          }),
        );
        version = uploaded['record_version'];
        photoAttachmentId = uploaded['attachment']['id'];
        photoPending = false;
      }
      for (final document in documents) {
        if (document['id'] == null) {
          final uploaded = await api.request(
            '/v1/student-intake/drafts/$draftId/attachments',
            method: 'POST',
            data: FormData.fromMap({
              'expected_version': version,
              'kind': 'document',
              'document_type_code': document['type'],
              'target_key': document['target'] ?? '',
              'file': MultipartFile.fromBytes(
                document['bytes'],
                filename: document['name'],
                contentType: DioMediaType.parse('application/pdf'),
              ),
            }),
          );
          version = uploaded['record_version'];
          document['id'] = uploaded['attachment']['id'];
          document['saved_target'] = document['target'];
          document.remove('bytes');
        } else if (document['target'] != document['saved_target']) {
          final updated = await api.request(
            '/v1/student-intake/drafts/$draftId/attachments/${document['id']}',
            method: 'PATCH',
            data: {
              'expected_version': version,
              'target_key': document['target'],
            },
          );
          version = updated['record_version'];
          document['saved_target'] = document['target'];
        }
      }
      if (!mounted) return false;
      setState(() {
        dirty = false;
        saved = 'Draft saved. Use Create & close to add the student.';
        error = null;
      });
      return true;
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
      return false;
    }
  }

  Future<void> act({
    bool next = false,
    bool submit = false,
    bool close = false,
  }) async {
    String? destination;
    if (submit && studentId == null) {
      final missing = [
        'first_name',
        'roll_number',
        'university_registration_number',
      ].where((field) => '${master[field] ?? ''}'.trim().isEmpty).toList();
      if (missing.isNotEmpty) {
        setState(() {
          tab = 0;
          error =
              'Complete the required fields: ${missing.map(fieldLabel).join(', ')}.';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) entryForm.currentState?.validate();
        });
        toast(context, error!);
        return;
      }
    }
    setState(() => busy = true);
    try {
      if (studentId == null) {
        if (!await saveDraft()) return;
        if (submit) {
          final result = await api.request(
            '/v1/student-intake/drafts/$draftId/submit',
            method: 'POST',
            query: {'expected_version': version},
          );
          studentId = result['student_id'];
          recordIds.addAll(
            Map<String, String>.from(result['record_ids'] ?? {}),
          );
        }
      }
      if (submit && studentId != null) {
        dirty = false;
        directoryReturnStates.remove('${api.user?['id']}');
        if (mounted) toast(context, 'Student created successfully.');
        destination = close ? '/students' : '/students/$studentId';
      } else if (next && mounted) {
        setState(() => tab = math.min(tab + 1, 14));
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted) {
      final router = GoRouter.maybeOf(context);
      if (destination != null) {
        router?.go(destination);
      } else if (version > 0 && !dirty && widget.draftId != draftId) {
        router?.replace('/students/add?draft=$draftId');
      }
    }
  }

  Future<void> removeDraftDocument(Map<String, dynamic> document) async {
    setState(() => busy = true);
    try {
      if (document['id'] != null) {
        final result = await api.request(
          '/v1/student-intake/drafts/$draftId/attachments/${document['id']}',
          method: 'DELETE',
          query: {'expected_version': version},
        );
        version = result['record_version'];
      }
      if (mounted) {
        setState(() {
          documents.remove(document);
          dirty = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickPhoto() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 2000000) {
      toast(context, 'Choose a JPG or PNG up to 2 MB');
      return;
    }
    setState(() {
      photoBytes = bytes;
      photoName = file.name;
      photoPending = true;
      dirty = true;
    });
  }

  Map<String, String>? options(String key) {
    if (key == 'skill_catalog_id' && catalog?['master_hub'] != null) {
      return {
        for (final row in masterRecords(catalog, 'skills'))
          '${row['id']}': '${row['name']} · ${row['category']}',
      };
    }
    final ref = {
      'department_id': catalog['departments'],
      'course_id': catalog['courses'],
      'academic_batch_id': catalog['batches'],
      'campus_id': references['campuses'],
      'specialization_id': references['specializations'],
      'grading_scheme_id': references['grading-schemes'],
      'skill_catalog_id': references['skill-catalog'],
    };
    if (ref[key] != null) {
      return {for (final r in ref[key]) r['id']: '${r['name']}'};
    }
    final linked = {
      'degree_enrollment_id': 'degrees',
      'semester_id': 'semesters',
      'subject_id': 'subjects',
      'project_id': 'projects',
    }[key];
    if (linked != null) {
      return {
        for (final r in sections[linked] ?? <Map<String, dynamic>>[])
          '@${r['_key']}':
              '${r['university'] ?? r['subject_name'] ?? r['title'] ?? 'Semester ${semesterRoman(r['number'] ?? '')}'}',
      };
    }
    if (key == 'gender') {
      return {
        'female': 'Female',
        'male': 'Male',
        'other': 'Other',
        'prefer_not_to_say': 'Prefer not to say',
      };
    }
    return null;
  }

  Widget input(
    String section,
    String key,
    Map<String, dynamic> values, {
    bool required = false,
  }) {
    final prop = schema['sections'][section]['properties'][key] as Map;
    final types = prop['anyOf'] as List? ?? [prop];
    final type = types.firstWhere(
      (p) => p['type'] != 'null',
      orElse: () => <String, dynamic>{},
    ) as Map;
    final specialOptions = <String, String>{};
    if (key == 'branch') {
      for (final branch
          in catalog?['institution']?['config']?['student_branches'] ?? []) {
        specialOptions['$branch'] = '$branch';
      }
      if (values[key] != null) {
        specialOptions['${values[key]}'] = '${values[key]}';
      }
    }
    final presets = <String, List<String>>{
      'blood_group': ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'],
      'nationality': ['Indian', 'Other'],
      'mother_tongue': [
        'Telugu',
        'Hindi',
        'English',
        'Tamil',
        'Kannada',
        'Malayalam',
        'Marathi',
        'Urdu',
        'Other',
      ],
      'cgpa_scale': ['10', '4', '5', '100'],
    };
    if (presets.containsKey(key)) {
      for (final v in presets[key]!) {
        specialOptions[v] = v;
      }
      if (values[key] != null) {
        specialOptions['${values[key]}'] = '${values[key]}';
      }
    }
    if (key == 'current_semester') {
      for (var n = 1; n <= 20; n++) {
        specialOptions['$n'] = 'Semester ${semesterRoman(n)}';
      }
    }
    if ([
      'current_year',
      'semester_count',
      'entry_semester',
      'attempt_number',
    ].contains(key)) {
      for (var n = 1; n <= (key == 'current_year' ? 10 : 20); n++) {
        specialOptions['$n'] = key == 'current_year'
            ? 'Year ${semesterRoman(n)}'
            : '$n';
      }
    }
    if ([
      'admission_year',
      'expected_graduation_year',
      'expected_end_year',
      'start_year',
      'passing_year',
    ].contains(key)) {
      for (var year = DateTime.now().year + 10; year >= 1950; year--) {
        specialOptions['$year'] = '$year';
      }
    }
    if (section == 'addresses' && key == 'country') {
      for (final country in [
        'India',
        'Nepal',
        'Bhutan',
        'Bangladesh',
        'Sri Lanka',
        'United Arab Emirates',
        'United States',
        'United Kingdom',
        'Canada',
        'Australia',
        'Other',
      ]) {
        specialOptions[country] = country;
      }
    }
    if (section == 'addresses' &&
        key == 'state' &&
        (values['country'] ?? 'India') == 'India') {
      for (final state in [
        'Andhra Pradesh',
        'Telangana',
        'Tamil Nadu',
        'Karnataka',
        'Kerala',
        'Maharashtra',
        'Odisha',
        'Gujarat',
        'Rajasthan',
        'Uttar Pradesh',
        'Madhya Pradesh',
        'West Bengal',
        'Assam',
        'Bihar',
        'Chhattisgarh',
        'Goa',
        'Haryana',
        'Himachal Pradesh',
        'Jharkhand',
        'Manipur',
        'Meghalaya',
        'Mizoram',
        'Nagaland',
        'Punjab',
        'Sikkim',
        'Tripura',
        'Uttarakhand',
        'Arunachal Pradesh',
        'Delhi',
        'Jammu and Kashmir',
        'Ladakh',
        'Puducherry',
        'Chandigarh',
        'Andaman and Nicobar Islands',
        'Lakshadweep',
        'Dadra and Nagar Haveli and Daman and Diu',
      ]) {
        specialOptions[state] = state;
      }
    }
    if (section == 'qualifications' &&
        ['passing_year', 'start_year'].contains(key)) {
      for (var year = DateTime.now().year + 10; year >= 1950; year--) {
        specialOptions['$year'] = '$year';
      }
    }
    if (section == 'qualifications' && key == 'board_or_university') {
      for (final board in [
        'CBSE',
        'ICSE / ISC',
        'NIOS',
        'State Board',
        'AP SSC',
        'Telangana SSC',
        'BIE Andhra Pradesh',
        'BIE Telangana',
        'State Board of Technical Education',
        'Other (specify in remarks)',
      ]) {
        specialOptions[board] = board;
      }
      if (values[key] != null) {
        specialOptions['${values[key]}'] = '${values[key]}';
      }
    }
    if (section == 'qualifications' && key == 'medium') {
      for (final medium in [
        'English',
        'Telugu',
        'Hindi',
        'Tamil',
        'Kannada',
        'Malayalam',
        'Marathi',
        'Urdu',
        'Other',
      ]) {
        specialOptions[medium] = medium;
      }
    }
    if (section == 'emergency-contacts' && key == 'relationship') {
      for (final relative in [
        'father',
        'mother',
        'guardian',
        'brother',
        'sister',
        'spouse',
        'relative',
        'other',
      ]) {
        specialOptions[relative] = fieldLabel(relative);
      }
    }
    final managedOptions = studentMasterOptions(
      catalog,
      key,
      values,
      section: section,
    );
    final choices =
        managedOptions ??
        (specialOptions.isNotEmpty
            ? specialOptions
            : options(key) ??
                  (prop['enum'] ?? type['enum'] ?? schema['enum_options'][key])
                      ?.asMap()
                      .map<String, String>(
                        (_, v) => MapEntry('$v', fieldLabel('$v')),
                      ));
    final fieldName = section == 'contacts' && key == 'value'
        ? '${values['label'] ?? 'Contact'}'
        : section == 'emergency-contacts'
        ? ({
                'name': 'Emergency contact name',
                'phone': 'Emergency mobile number',
                'alternate_phone': 'Emergency alternate mobile',
              }[key] ??
              fieldLabel(key))
        : section == 'guardians' && key == 'address'
        ? 'Guardian address'
        : section == 'addresses'
        ? ({
                'line1': 'House / flat / street',
                'line2': 'Area / locality',
                'city': 'City / town',
                'village_town': 'Village / locality',
                'postal_code': 'PIN code',
              }[key] ??
              fieldLabel(key))
        : section == 'guardians' &&
              [
                'name',
                'phone',
                'alternate_phone',
                'email',
                'occupation',
                'employer',
              ].contains(key)
        ? '${fieldLabel('${values['relationship'] ?? 'Guardian'}')} ${{'name': 'name', 'phone': 'mobile number', 'alternate_phone': 'alternate mobile', 'email': 'email', 'occupation': 'occupation', 'employer': 'employer'}[key]}'
        : section == 'qualifications' && key == 'institution_name'
        ? (values['qualification_type'] == 'class10'
              ? 'School name'
              : 'Institution / college name')
        : key == 'student_code'
        ? 'Student ID'
        : fieldLabel(key);
    final friendly =
        {
          'sgpa': 'SGPA',
          'cgpa': 'CGPA',
          'cgpa_scale': 'CGPA scale',
          'percentage': 'Percentage (%)',
          'apaar_id': 'APAAR ID',
          'abc_id': 'ABC ID',
          'department_id': 'Department',
          'course_id': 'Programme / course',
          'academic_batch_id': 'Academic batch',
          'campus_id': 'Campus',
          'specialization_id': 'Specialization',
          'grading_scheme_id': 'Grading scheme',
          'skill_catalog_id': 'Skill',
          'college_name': 'College name',
          'total_credits': 'Credits registered',
          'earned_credits': 'Credits earned',
        }[key] ??
        fieldName;
    final label = '$friendly${required ? ' *' : ''}';
    final numeric =
        ['integer', 'number'].contains(type['type']) ||
        types.any((p) => p['type'] == 'number');
    void changed(dynamic value) => setState(() {
      if (value == null || value == '') {
        values.remove(key);
      } else {
        values[key] = value;
      }
      dirty = true;
      if (key == 'college_name') {
        final matches = masterRecords(
          catalog,
          'institutions',
        ).where((r) => r['name'] == value).toList();
        if (matches.length == 1) {
          values['programme'] = matches.first['programme'];
        }
      }
      if (key == 'skill_catalog_id') {
        final selected = masterRecords(
          catalog,
          'skills',
        ).where((r) => r['id'] == value).firstOrNull;
        if (selected != null) {
          values.addAll({
            'name': selected['name'],
            'category': selected['category'],
          });
        }
      }
      if (section == 'certifications' && key == 'title') {
        final record = masterRecords(
          catalog,
          'certifications',
        ).where((r) => r['name'] == value).firstOrNull;
        if (record != null) values['issuer'] = record['issuer'];
      }
      if (section == 'training' && key == 'title') {
        final record = masterRecords(
          catalog,
          'training',
        ).where((r) => r['name'] == value).firstOrNull;
        if (record != null) values['provider'] = record['provider'];
      }
      for (final child
          in <String, List<String>>{
                'country': ['district', 'city'],
                'state': ['district', 'city'],
                'district': ['city'],
                'hostel_name': ['hostel_block', 'hostel_room'],
                'hostel_block': ['hostel_room'],
                'transport_route': ['boarding_point'],
              }[key] ??
              <String>[]) {
        values.remove(child);
      }
      if (section == 'addresses' && key == 'country') {
        values.remove('state');
      }
      if ([
            'qualifications',
            'semesters',
            'guardians',
            'emergency-contacts',
            'contacts',
            'addresses',
            'identity-details',
            'placement-preferences',
            'profile-consent',
          ].contains(section) &&
          value != null &&
          value != '') {
        final records = sections.putIfAbsent(section, () => []);
        if (!records.contains(values)) {
          records.add(values);
        }
      }
      if (section == 'addresses' &&
          values['address_type'] == 'permanent' &&
          sameAddress) {
        copyPermanentAddress();
      }
    });
    if (section == 'placement-preferences' &&
        ['preferred_roles', 'preferred_locations'].contains(key) &&
        managedOptions != null) {
      return InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 4,
              children: [
                for (final name
                    in '${values[key] ?? ''}'
                        .split(',')
                        .where((n) => n.trim().isNotEmpty))
                  Chip(label: Text(name.trim())),
              ],
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final chosen = await chooseEntryTags(
                        context,
                        managedOptions,
                        '${values[key] ?? ''}'
                            .split(',')
                            .map((n) => n.trim())
                            .where((n) => n.isNotEmpty)
                            .toSet(),
                        friendly,
                      );
                      if (chosen != null) changed(chosen.join(', '));
                    },
              child: const Text('Select choices'),
            ),
          ],
        ),
      );
    }
    if (section == 'projects' &&
        key == 'technologies' &&
        masterRecords(catalog, 'skills').isNotEmpty) {
      return InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 4,
              children: [
                for (final name
                    in '${values[key] ?? ''}'
                        .split(',')
                        .where((n) => n.trim().isNotEmpty))
                  Chip(label: Text(name.trim())),
              ],
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final selected = await chooseSkillNames(
                        context,
                        catalog,
                        '${values[key] ?? ''}'
                            .split(',')
                            .map((n) => n.trim())
                            .toSet(),
                        master['branch'],
                      );
                      if (selected != null) changed(selected.join(', '));
                    },
              child: const Text('Select project technologies'),
            ),
          ],
        ),
      );
    }
    if (type['type'] == 'boolean') {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: const TextStyle(fontSize: 13)),
        value: values[key] == true,
        onChanged: busy ? null : changed,
        controlAffinity: ListTileControlAffinity.leading,
      );
    }
    if (choices != null) {
      return DropdownButtonFormField<String>(
        key: ValueKey(
          '$section:${values['_key']}:$key:$tab:${values[key]}:${values['country']}:${values['state']}:${values['district']}:${values['hostel_name']}:${values['hostel_block']}:${values['transport_route']}',
        ),
        initialValue: choices.containsKey('${values[key]}')
            ? '${values[key]}'
            : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          helperText: managedOptions != null && choices.isEmpty
              ? 'Add options in Settings → Student dropdown master data'
              : null,
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Select')),
          for (final entry in choices.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: busy || choices.isEmpty
            ? null
            : (value) => changed(
                type['type'] == 'integer' && value != null && value.isNotEmpty
                    ? int.parse(value)
                    : value,
              ),
      );
    }
    return TextFormField(
      key: ValueKey(
        '$section:${values['_key']}:$key:$tab${type['format'] == 'date' ? ':${values[key]}' : ''}',
      ),
      initialValue: '${values[key] ?? ''}',
      enabled: !busy && studentId == null,
      obscureText: key == 'aadhaar_number',
      autovalidateMode: AutovalidateMode.onUserInteraction,
      textInputAction: TextInputAction.next,
      textCapitalization:
          [
            'first_name',
            'middle_name',
            'last_name',
            'name',
            'city',
          ].contains(key)
          ? TextCapitalization.words
          : TextCapitalization.none,
      autocorrect: ![
        'email',
        'value',
        'roll_number',
        'student_code',
        'university_registration_number',
        'aadhaar_number',
      ].contains(key),
      enableSuggestions: !['aadhaar_number', 'passport_number'].contains(key),
      validator: (text) {
        final value = (text ?? '').trim();
        if (value.isEmpty) return null;
        final email =
            key.contains('email') ||
            section == 'contacts' && values['contact_type'] == 'email';
        if (email && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
          return 'Enter a valid email, for example name@example.com';
        }
        if (numeric && num.tryParse(value) == null) return 'Enter a number';
        final n = num.tryParse(value);
        if (n != null &&
            type['minimum'] != null &&
            n < num.parse('${type['minimum']}')) {
          return 'Minimum: ${type['minimum']}';
        }
        if (n != null &&
            type['maximum'] != null &&
            n > num.parse('${type['maximum']}')) {
          return 'Maximum: ${type['maximum']}';
        }
        if (key == 'postal_code' &&
            (values['country'] ?? 'India') == 'India' &&
            !RegExp(r'^[1-9][0-9]{5}$').hasMatch(value)) {
          return 'Enter a 6-digit Indian PIN code';
        }
        if (type['format'] == 'date' && DateTime.tryParse(value) == null) {
          return 'Use YYYY-MM-DD or the calendar';
        }
        return null;
      },
      decoration: InputDecoration(
        labelText: label,
        hintText: type['format'] == 'date'
            ? 'YYYY-MM-DD'
            : <String, String>{
                'first_name': 'As shown on official records',
                'student_code': 'Institution student ID',
                'roll_number': 'College roll number',
                'university_registration_number':
                    'University registration number',
                'postal_code': '6-digit PIN code',
                'line1': 'House no., street',
                'line2': 'Area or landmark',
                'percentage': '0-100',
                'sgpa': 'For this semester',
                'cgpa': 'Cumulative grade average',
                'phone': '+91 9876543210',
                'email': 'name@example.com',
                'aadhaar_number': '12 digits - optional',
              }[key],
        helperText: key == 'aadhaar_number'
            ? 'Optional · stored privately, masked in profile'
            : null,
        suffixIcon: type['format'] == 'date'
            ? IconButton(
                tooltip: 'Choose date',
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                onPressed: () async {
                  final date = await showDatePicker(
                    context: context,
                    firstDate: DateTime(1950),
                    lastDate: DateTime(2200),
                    initialDate:
                        DateTime.tryParse('${values[key]}') ?? DateTime.now(),
                  );
                  if (date != null) {
                    changed(date.toIso8601String().substring(0, 10));
                    if (mounted) setState(() {});
                  }
                },
              )
            : null,
      ),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : key.contains('email') ||
                section == 'contacts' && values['contact_type'] == 'email'
          ? TextInputType.emailAddress
          : key.contains('phone') ||
                section == 'contacts' && values['contact_type'] == 'phone'
          ? TextInputType.phone
          : TextInputType.text,
      maxLines:
          [
            'description',
            'responsibilities',
            'reason',
            'address',
            'higher_study_plans',
          ].contains(key)
          ? 3
          : 1,
      onChanged: (value) {
        if (numeric && value.isNotEmpty) {
          changed(
            type['type'] == 'integer' ? int.tryParse(value) ?? value : value,
          );
        } else {
          changed(value);
        }
      },
    );
  }

  Widget fields(
    String section,
    Map<String, dynamic> values,
    List<String> keys,
  ) {
    final required = List<String>.from(
      schema['sections'][section]['required'] ?? [],
    );
    return LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth > 620
            ? (constraints.maxWidth - 22) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 22,
          runSpacing: compactEntry ? 12 : 22,
          children: [
            for (final key in keys)
              SizedBox(
                width: width,
                child: input(
                  section,
                  key,
                  values,
                  required:
                      required.contains(key) ||
                      section == 'skills' &&
                          key == 'skill_catalog_id' &&
                          masterRecords(catalog, 'skills').isNotEmpty,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget card(String title, Widget child, {Widget? action}) => Container(
    margin: const EdgeInsets.only(bottom: 18),
    padding: EdgeInsets.all(UiLayout.mobile(context) ? 12 : 20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE9EEF5)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x060D2446),
          blurRadius: 14,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty || action != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: navy,
                    ),
                  ),
                ),
                ?action,
              ],
            ),
          if (title.isNotEmpty || action != null) const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  Widget recordSection(String section) {
    final rows = sections.putIfAbsent(section, () => []);
    final presets = <String, List<Map<String, dynamic>>>{
      'contacts': [
        {'label': 'Student mobile', 'contact_type': 'phone'},
        {'label': 'Alternate mobile', 'contact_type': 'phone'},
        {'label': 'Personal email', 'contact_type': 'email'},
        {'label': 'College email', 'contact_type': 'email'},
        {'label': 'WhatsApp', 'contact_type': 'phone'},
      ],
      'guardians': [
        {'relationship': 'father'},
        {'relationship': 'mother'},
        {'relationship': 'guardian'},
      ],
      'addresses': [
        {'address_type': 'permanent', 'country': 'India'},
        {'address_type': 'correspondence', 'country': 'India'},
      ],
      'qualifications': [
        {'qualification_type': 'class10'},
        {'qualification_type': 'class12'},
        {'qualification_type': 'diploma'},
      ],
    }[section];
    final props = (schema['sections'][section]['properties'] as Map).keys
        .cast<String>()
        .where(
          (key) => ![
            'evidence_document_id',
            'marksheet_document_id',
            'completion_document_id',
          ].contains(key),
        )
        .toList();
    return card(
      fieldLabel(section),
      Column(
        children: [
          if (section == 'skills' &&
              masterRecords(catalog, 'skills').isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: const Text('Select multiple skills'),
              onPressed: busy
                  ? null
                  : () async {
                      final names = await chooseSkillNames(
                        context,
                        catalog,
                        rows.map((r) => '${r['name']}').toSet(),
                        master['branch'],
                      );
                      if (names == null || !mounted) return;
                      setState(() {
                        for (final record in masterRecords(
                          catalog,
                          'skills',
                        ).where((r) => names.contains(r['name']))) {
                          if (!rows.any(
                            (row) =>
                                row['skill_catalog_id'] == record['id'] ||
                                '${row['name']}'.toLowerCase() ==
                                    '${record['name']}'.toLowerCase(),
                          )) {
                            rows.add({
                              '_key': intakeUuid(),
                              'skill_catalog_id': record['id'],
                              'name': record['name'],
                              'category': record['category'],
                            });
                          }
                        }
                        dirty = true;
                      });
                    },
            ),
          if (presets != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    ActionChip(
                      label: Text(
                        '+ ${preset['label'] ?? fieldLabel('${preset['relationship'] ?? preset['address_type'] ?? preset['qualification_type']}')}',
                      ),
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              rows.add({'_key': intakeUuid(), ...preset});
                              dirty = true;
                            }),
                    ),
                ],
              ),
            ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                'No ${fieldLabel(section).toLowerCase()} added yet.',
                style: const TextStyle(color: muted),
              ),
            ),
          for (final (index, row) in rows.indexed)
            ExpansionTile(
              key: ValueKey(row['_key']),
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              title: Text(
                '${index + 1}. ${row['name'] ?? row['label'] ?? row['title'] ?? row['subject_name'] ?? row['institution_name'] ?? row['university'] ?? fieldLabel('${row['relationship'] ?? row['qualification_type'] ?? row['address_type'] ?? section}')} ',
              ),
              trailing: IconButton(
                tooltip: 'Remove record',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        rows.remove(row);
                        dirty = true;
                      }),
                icon: const Icon(Icons.delete_outline, size: 19),
              ),
              children: [
                if (section == 'skills' && row['skill_catalog_id'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('${row['name']} · ${row['category']}'),
                  ),
                fields(
                  section,
                  row,
                  props
                      .where(
                        (key) =>
                            !(section == 'skills' &&
                                masterRecords(catalog, 'skills').isNotEmpty &&
                                ['name', 'category'].contains(key)),
                      )
                      .toList(),
                ),
                const SizedBox(height: 24),
              ],
            ),
        ],
      ),
      action: OutlinedButton.icon(
        onPressed:
            busy ||
                ([
                      'identity-details',
                      'placement-preferences',
                      'profile-consent',
                    ].contains(section) &&
                    rows.isNotEmpty)
            ? null
            : () => setState(() {
                rows.add({'_key': intakeUuid()});
                dirty = true;
              }),
        icon: const Icon(Icons.add, size: 17),
        label: const Text('Add record'),
      ),
    );
  }

  bool hasEnteredValues(String section, Map<String, dynamic> row) {
    final defaults = {
      'qualifications': ['qualification_type'],
      'contacts': ['contact_type', 'label', 'is_primary', 'privacy'],
      'addresses': ['address_type', 'country'],
      'guardians': ['relationship'],
      'semesters': ['number', 'degree_enrollment_id', 'academic_year'],
    };
    return row.entries.any(
      (e) =>
          e.key != '_key' &&
          !(defaults[section] ?? []).contains(e.key) &&
          e.value != null &&
          e.value != '',
    );
  }

  Map<String, dynamic> fixedRecord(
    String section,
    String discriminator,
    String value, {
    Map<String, dynamic> defaults = const {},
  }) {
    final existing = (sections[section] ?? [])
        .where((r) => r[discriminator] == value)
        .firstOrNull;
    return existing ??
        fixedPlaceholders.putIfAbsent(
          '$section:$value',
          () => {'_key': intakeUuid(), discriminator: value, ...defaults},
        );
  }

  void copyPermanentAddress() {
    final permanent = fixedRecord(
      'addresses',
      'address_type',
      'permanent',
      defaults: {'country': 'India'},
    );
    final correspondence = fixedRecord(
      'addresses',
      'address_type',
      'correspondence',
      defaults: {'country': 'India'},
    );
    final correspondenceKey = correspondence['_key'];
    correspondence
      ..clear()
      ..addAll({
        ...permanent,
        '_key': correspondenceKey,
        'address_type': 'correspondence',
      });
    final rows = sections.putIfAbsent('addresses', () => []);
    if (hasEnteredValues('addresses', correspondence) &&
        !rows.contains(correspondence)) {
      rows.add(correspondence);
    }
    addressRevision++;
  }

  Widget contactAddressForms() {
    final contacts = [
      fixedRecord(
        'contacts',
        'label',
        'Student mobile',
        defaults: {'contact_type': 'phone', 'is_primary': true},
      ),
      fixedRecord(
        'contacts',
        'label',
        'Alternate mobile',
        defaults: {'contact_type': 'phone'},
      ),
      fixedRecord(
        'contacts',
        'label',
        'Personal email',
        defaults: {'contact_type': 'email'},
      ),
      fixedRecord(
        'contacts',
        'label',
        'College email',
        defaults: {'contact_type': 'email', 'is_primary': true},
      ),
      fixedRecord(
        'contacts',
        'label',
        'WhatsApp number',
        defaults: {'contact_type': 'phone'},
      ),
    ];
    return Column(
      children: [
        card(
          'Student contact details',
          LayoutBuilder(
            builder: (_, c) => Wrap(
              spacing: 22,
              runSpacing: 22,
              children: [
                for (final row in contacts)
                  SizedBox(
                    width: c.maxWidth > 620
                        ? (c.maxWidth - 22) / 2
                        : c.maxWidth,
                    child: input('contacts', 'value', row),
                  ),
              ],
            ),
          ),
        ),
        for (final kind in ['permanent', 'correspondence'])
          card(
            kind == 'permanent'
                ? 'Permanent Address'
                : 'Correspondence Address',
            Column(
              children: [
                if (kind == 'correspondence')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Same as permanent address'),
                    value: sameAddress,
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            sameAddress = v ?? false;
                            if (sameAddress) copyPermanentAddress();
                            dirty = true;
                          }),
                  ),
                KeyedSubtree(
                  key: ValueKey(
                    '$kind:${kind == 'correspondence' ? addressRevision : 0}',
                  ),
                  child: IgnorePointer(
                    ignoring: kind == 'correspondence' && sameAddress,
                    child: fields(
                      'addresses',
                      fixedRecord(
                        'addresses',
                        'address_type',
                        kind,
                        defaults: {'country': 'India'},
                      ),
                      [
                        'line1',
                        'line2',
                        'city',
                        'village_town',
                        'district',
                        'state',
                        'postal_code',
                        'country',
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget familyForms() {
    final rows = [
      for (final person in ['father', 'mother', 'guardian'])
        fixedRecord('guardians', 'relationship', person),
    ];
    final emergency =
        (sections['emergency-contacts'] ?? []).firstOrNull ??
        familyPlaceholders.putIfAbsent(
          'emergency',
          () => {'_key': intakeUuid()},
        );
    return Column(
      children: [
        card(
          'Parents & Guardian',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter details in the labelled rows. Leave a row blank when it is not applicable.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  dataRowMinHeight: 78,
                  dataRowMaxHeight: 90,
                  columnSpacing: 18,
                  columns: [
                    for (final label in [
                      'Relation',
                      'Name',
                      'Mobile number',
                      'Alternate mobile',
                      'Email',
                      'Occupation',
                      'Employer',
                    ])
                      DataColumn(label: Text(label)),
                  ],
                  rows: [
                    for (final row in rows)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              fieldLabel(row['relationship']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final key in [
                            'name',
                            'phone',
                            'alternate_phone',
                            'email',
                            'occupation',
                            'employer',
                          ])
                            DataCell(
                              SizedBox(
                                width: key == 'email' ? 220 : 180,
                                child: input('guardians', key, row),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              fields('guardians', rows.last, ['address']),
            ],
          ),
        ),
        card(
          'Emergency contact',
          fields('emergency-contacts', emergency, [
            'name',
            'relationship',
            'phone',
            'alternate_phone',
          ]),
        ),
      ],
    );
  }

  Widget singleForm(String section, String title) {
    final row =
        (sections[section] ?? []).firstOrNull ??
        fixedPlaceholders.putIfAbsent(section, () => {'_key': intakeUuid()});
    return card(
      title,
      fields(
        section,
        row,
        (schema['sections'][section]['properties'] as Map).keys
            .cast<String>()
            .toList(),
      ),
    );
  }

  Widget semesterEntryTable() {
    final degrees = sections['degrees'] ?? <Map<String, dynamic>>[];
    if (!degrees.any((d) => d['_key'] == selectedDegreeKey)) {
      selectedDegreeKey = degrees.firstOrNull?['_key'];
    }
    final degree = degrees
        .where((d) => d['_key'] == selectedDegreeKey)
        .firstOrNull;
    final count = int.tryParse('${degree?['semester_count']}') ?? 8;
    final entry = int.tryParse('${degree?['entry_semester']}') ?? 1;
    final start = int.tryParse(
      '${degree?['start_year'] ?? master['admission_year']}',
    );
    final records = <Map<String, dynamic>>[];
    for (var n = 1; n <= count; n++) {
      final existing = (sections['semesters'] ?? [])
          .where(
            (r) =>
                r['number'] == n &&
                (r['degree_enrollment_id'] == '@$selectedDegreeKey' ||
                    r['degree_enrollment_id'] == null),
          )
          .firstOrNull;
      final year = start == null ? null : start + ((n - 1) ~/ 2);
      final row =
          existing ??
          semesterPlaceholders.putIfAbsent(
            '$selectedDegreeKey:$n',
            () => {
              '_key': intakeUuid(),
              'number': n,
              if (degree != null) 'degree_enrollment_id': '@$selectedDegreeKey',
              if (year != null)
                'academic_year': '$year-${(year + 1).toString().substring(2)}',
            },
          );
      if (degree != null) {
        row['degree_enrollment_id'] = '@$selectedDegreeKey';
      }
      records.add(row);
    }
    return card(
      'Semester results',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (degrees.length > 1)
            DropdownButtonFormField<String>(
              initialValue: selectedDegreeKey,
              decoration: const InputDecoration(
                labelText: 'Degree / programme',
              ),
              items: [
                for (final d in degrees)
                  DropdownMenuItem(
                    value: d['_key'],
                    child: Text(
                      '${d['university'] ?? 'Degree'} · ${d['start_year'] ?? ''}',
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => selectedDegreeKey = v),
            ),
          const Text(
            'Semester labels are fixed. Enter the results against the correct semester. Scroll the table sideways for more fields.',
            style: TextStyle(color: muted, height: 1.5),
          ),
          const SizedBox(height: 18),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              dataRowMinHeight: 80,
              dataRowMaxHeight: 92,
              columnSpacing: 16,
              columns: [
                for (final label in [
                  'Semester',
                  'SGPA',
                  'Cumulative CGPA',
                  'Percentage',
                  'Credits registered',
                  'Credits earned',
                  'Backlogs incurred',
                  'Cleared',
                  'Active',
                ])
                  DataColumn(label: Text(label)),
              ],
              rows: [
                for (final row in records)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          'Semester ${semesterRoman(row['number'])}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      for (final key in [
                        'sgpa',
                        'cgpa',
                        'percentage',
                        'total_credits',
                        'earned_credits',
                      ])
                        DataCell(
                          SizedBox(
                            width: 130,
                            child: IgnorePointer(
                              ignoring: (row['number'] as int) < entry,
                              child: input('semesters', key, row),
                            ),
                          ),
                        ),
                      ...backlogCounts(row).map(
                        (v) => DataCell(
                          Text((row['number'] as int) < entry ? 'N/A' : '$v'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          for (final row in records.where((r) => (r['number'] as int) >= entry))
            ExpansionTile(
              key: ValueKey('details:${row['_key']}'),
              title: Text(
                'Semester ${semesterRoman(row['number'])} · year & result details',
              ),
              children: [
                fields('semesters', row, [
                  'academic_year',
                  'result_status',
                  'result_date',
                  'remarks',
                ]),
                const SizedBox(height: 20),
              ],
            ),
        ],
      ),
    );
  }

  Widget educationCards() {
    final all = sections.putIfAbsent('qualifications', () => []);
    const titles = {
      'class10': 'Xth Class / SSC',
      'class12': 'XIIth Class / Intermediate',
      'diploma': 'Diploma / Polytechnic',
      'undergraduate': 'Previous undergraduate degree',
      'postgraduate': 'Previous postgraduate degree',
      'iti': 'ITI',
      'other': 'Other education',
    };
    return Column(
      children: [
        for (final entry in titles.entries)
          if (['class10', 'class12', 'diploma'].contains(entry.key) ||
              all.any((row) => row['qualification_type'] == entry.key))
            Builder(
              builder: (_) {
                final recorded = all
                    .where(
                      (row) =>
                          row['qualification_type'] == entry.key ||
                          entry.key == 'class12' &&
                              row['qualification_type'] == 'intermediate',
                    )
                    .toList();
                final records = recorded.isEmpty
                    ? [
                        educationPlaceholders.putIfAbsent(
                          entry.key,
                          () => {
                            '_key': intakeUuid(),
                            'qualification_type': entry.key,
                          },
                        ),
                      ]
                    : recorded;
                final keys = [
                  'institution_name',
                  'board_or_university',
                  'passing_year',
                  'start_year',
                  if (entry.key != 'class10') 'stream',
                  if (entry.key != 'class10') 'specialization',
                  'medium',
                  'roll_number',
                  'marks_obtained',
                  'maximum_marks',
                  'percentage',
                  'cgpa',
                  'cgpa_scale',
                  'grading_scheme_id',
                  'grade',
                  'result_status',
                  'number_of_attempts',
                  'education_gap_months',
                  'remarks',
                ];
                return card(
                  entry.value,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.key == 'diploma'
                            ? 'For diploma and lateral-entry students. Leave blank when not applicable.'
                            : entry.key == 'class12'
                            ? 'Higher secondary / intermediate results, stored separately from Class 10 and diploma.'
                            : 'School, board and results used for company eligibility criteria.',
                        style: const TextStyle(color: muted, height: 1.5),
                      ),
                      const SizedBox(height: 20),
                      for (final (index, row) in records.indexed)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (recorded.length > 1)
                              Text(
                                'Record ${index + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            fields(
                              'qualifications',
                              row,
                              keys
                                  .where(
                                    (k) => ![
                                      'start_year',
                                      'roll_number',
                                      'grading_scheme_id',
                                      'grade',
                                      'result_status',
                                      'number_of_attempts',
                                      'education_gap_months',
                                      'remarks',
                                    ].contains(k),
                                  )
                                  .toList(),
                            ),
                            ExpansionTile(
                              title: const Text(
                                'Additional education details (optional)',
                              ),
                              children: [
                                fields('qualifications', row, [
                                  'start_year',
                                  'roll_number',
                                  'grading_scheme_id',
                                  'grade',
                                  'result_status',
                                  'number_of_attempts',
                                  'education_gap_months',
                                  'remarks',
                                ]),
                                const SizedBox(height: 18),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Percentage is calculated from marks when left blank. CGPA requires its scale; conversion to percentage uses an explicitly configured grading scheme.',
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                                height: 1.5,
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => setState(() {
                                        all.remove(row);
                                        educationPlaceholders.remove(entry.key);
                                        dirty = true;
                                      }),
                                icon: const Icon(Icons.clear, size: 16),
                                label: const Text('Clear this record'),
                              ),
                            ),
                            if (index < records.length - 1)
                              const Divider(height: 30),
                          ],
                        ),
                    ],
                  ),
                  action: ['class10', 'class12', 'diploma'].contains(entry.key)
                      ? null
                      : TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  all.add({
                                    '_key': intakeUuid(),
                                    'qualification_type': entry.key,
                                  });
                                  dirty = true;
                                }),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add another'),
                        ),
                );
              },
            ),
        PopupMenuButton<String>(
          tooltip: 'Add previous education',
          onSelected: (kind) => setState(() {
            all.add({'_key': intakeUuid(), 'qualification_type': kind});
            dirty = true;
          }),
          itemBuilder: (_) => [
            for (final kind in [
              'undergraduate',
              'postgraduate',
              'iti',
              'other',
            ])
              PopupMenuItem(value: kind, child: Text(titles[kind]!)),
          ],
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '+ Add previous degree / ITI / other education',
              style: TextStyle(color: blue),
            ),
          ),
        ),
      ],
    );
  }

  Widget semesterTable() {
    final semesters = sections['semesters'] ?? <Map<String, dynamic>>[];
    return card(
      'Semester backlog summary',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Backlog totals are calculated from subject-level exam attempts.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 18),
          if (semesters.isEmpty)
            const Text('Enter semester results in Semester Academics first.'),
          if (semesters.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [
                  for (final label in [
                    'Semester',
                    'SGPA',
                    'CGPA',
                    'Credits earned',
                    'Incurred',
                    'Cleared',
                    'Active',
                  ])
                    DataColumn(label: Text(label)),
                ],
                rows: [
                  for (final semester in semesters)
                    DataRow(
                      cells: [
                        DataCell(
                          Text('Semester ${semesterRoman(semester['number'])}'),
                        ),
                        DataCell(Text('${semester['sgpa'] ?? '—'}')),
                        DataCell(Text('${semester['cgpa'] ?? '—'}')),
                        DataCell(Text('${semester['earned_credits'] ?? '—'}')),
                        ...backlogCounts(semester)
                            .map((v) => DataCell(Text('$v'))),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<int> backlogCounts(Map<String, dynamic> semester) {
    var incurred = 0, cleared = 0, active = 0;
    for (final subject in (sections['subjects'] ?? []).where(
      (s) => s['semester_id'] == '@${semester['_key']}',
    )) {
      final attempts =
          (sections['attempts'] ?? [])
              .where((a) => a['subject_id'] == '@${subject['_key']}')
              .toList()
            ..sort(
              (a, b) => (int.tryParse('${a['attempt_number']}') ?? 0).compareTo(
                int.tryParse('${b['attempt_number']}') ?? 0,
              ),
            );
      if (attempts.any(
        (a) => ['failed', 'absent'].contains(a['result_status']),
      )) {
        incurred++;
        if (attempts.last['result_status'] == 'passed') {
          cleared++;
        } else {
          active++;
        }
      }
    }
    return [incurred, cleared, active];
  }

  Widget tabContent() {
    if (tab == 2) return contactAddressForms();
    if (tab == 3) return familyForms();
    if (tab == 6) {
      return Column(
        children: [
          semesterEntryTable(),
          curriculumTools(),
          recordSection('subjects'),
        ],
      );
    }
    if (tab == 1) return singleForm('identity-details', 'Identity details');
    if (tab == 11) {
      return singleForm('placement-preferences', 'Placement preferences');
    }
    if (tab == 14) {
      return singleForm(
        'profile-consent',
        'Declaration, consent & administration',
      );
    }
    if (tab == 12) {
      return card(
        'Placement activity',
        const Text(
          'Applications, eligibility results, shortlists, assessments, interviews, feedback, offers, salary breakdown, acceptance and joining are linked automatically from placement workflows after the student is created.',
          style: TextStyle(height: 1.7, color: muted),
        ),
      );
    }
    if (tab == 13) {
      return card(
        'Documents & verification',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Private PDF documents · up to 5 MB each, 10 per draft. Save Draft preserves files for reopening. Files and linked records publish together when you create the student.',
              style: TextStyle(color: muted, height: 1.6),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final type in [
                  'resume',
                  'class10_marksheet',
                  'class12_marksheet',
                  'diploma_record',
                  'semester_marksheet',
                  'consolidated_memo',
                  'provisional_degree',
                  'degree_certificate',
                  'certification_evidence',
                  'internship_certificate',
                  'other',
                ])
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            final file = await FilePicker.pickFile(
                              type: FileType.custom,
                              allowedExtensions: ['pdf'],
                            );
                            if (file == null) return;
                            final bytes = await file.readAsBytes();
                            if (!mounted) return;
                            if (bytes.length > 5000000) {
                              toast(context, 'Maximum PDF size is 5 MB');
                              return;
                            }
                            setState(() {
                              documents.add({
                                'name': file.name,
                                'bytes': bytes,
                                'type': type,
                              });
                              dirty = true;
                            });
                          },
                    icon: const Icon(Icons.upload_file, size: 17),
                    label: Text(fieldLabel(type)),
                  ),
              ],
            ),
            for (final d in documents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: Text(d['name']),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fieldLabel(d['type'])),
                    if ([
                      'semester_marksheet',
                      'certification_evidence',
                      'internship_certificate',
                    ].contains(d['type']))
                      DropdownButtonFormField<String>(
                        initialValue: d['target'],
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Link to record (optional)',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Unlinked document'),
                          ),
                          for (final r
                              in sections[{
                                    'semester_marksheet': 'semesters',
                                    'certification_evidence': 'certifications',
                                    'internship_certificate': 'internships',
                                  }[d['type']]] ??
                                  <Map<String, dynamic>>[])
                            DropdownMenuItem(
                              value: r['_key'],
                              child: Text(
                                '${r['title'] ?? r['employer'] ?? 'Semester ${r['number']}'}',
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) => setState(() {
                                d['target'] = value == '' ? null : value;
                                dirty = true;
                              }),
                      ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'Remove document',
                  onPressed: busy ? null : () => removeDraftDocument(d),
                  icon: const Icon(Icons.close),
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              'Verification status, reviewer, verification date, correction requests and change history are managed in the student profile after submission.',
              style: TextStyle(color: muted, height: 1.6),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        if (tab == 6 || tab == 7) semesterTable(),
        for (final section in schema['tabs'][tab]['sections'])
          if ('$section'.startsWith('master:'))
            card(
              tab == 0 ? 'Personal information' : 'College & accommodation',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (tab == 0)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 18),
                      child: Text(
                        'Fields marked * are required',
                        style: TextStyle(color: muted),
                      ),
                    ),
                  fields(
                    'master',
                    master,
                    (schema['sections']['master']['properties'] as Map).keys
                        .cast<String>()
                        .where(
                          (key) =>
                              !essentialsOnly ||
                              {
                                'student_code',
                                'first_name',
                                'last_name',
                                'roll_number',
                                'university_registration_number',
                                'department_id',
                                'course_id',
                                'academic_batch_id',
                                'expected_graduation_year',
                                'college_email',
                                'personal_email',
                                'contact_number',
                              }.contains(key),
                        )
                        .where(
                          (key) => tab == 0
                              ? (schema['personal_fields'] as List).contains(
                                  key,
                                )
                              : !(schema['personal_fields'] as List).contains(
                                  key,
                                ),
                        )
                        .toList(),
                  ),
                ],
              ),
            )
          else if (section == 'qualifications')
            educationCards()
          else
            recordSection(section),
        if (tab == 2)
          TextButton.icon(
            onPressed: () => setState(() {
              final rows = sections.putIfAbsent('addresses', () => []);
              final permanent = rows
                  .where((r) => r['address_type'] == 'permanent')
                  .firstOrNull;
              if (permanent == null) {
                toast(context, 'Add a permanent address first');
                return;
              }
              rows.removeWhere((r) => r['address_type'] == 'correspondence');
              rows.add({
                ...permanent,
                '_key': intakeUuid(),
                'address_type': 'correspondence',
              });
              dirty = true;
            }),
            icon: const Icon(Icons.copy_all),
            label: const Text(
              'Use permanent address as correspondence address',
            ),
          ),
        if (tab == 6 || tab == 7)
          card(
            'Academic records',
            const Text(
              'Add a degree and grading scheme first, then semesters, subjects and exam attempts. Backlog totals and clearance counts are calculated from subject attempts; enter each attempt in sequence.',
              style: TextStyle(color: muted, height: 1.6),
            ),
          ),
      ],
    );
  }

  bool tabHasData(int index) {
    for (final section in schema['tabs'][index]['sections']) {
      if ('$section'.startsWith('master:')) {
        if (master.keys.any(
          (k) => index == 0
              ? (schema['personal_fields'] as List).contains(k)
              : !(schema['personal_fields'] as List).contains(k),
        )) {
          return true;
        }
      } else if ((sections[section] ?? []).any(
        (r) => hasEnteredValues(section, r),
      )) {
        return true;
      }
    }
    return index == 13 && (documents.isNotEmpty || photoBytes != null);
  }

  String entryKeywords(int index) => const [
    'name student id roll admission birthday gender nationality blood language',
    'aadhaar passport apaar abc identity',
    'email mobile phone contact permanent current address pin city state',
    'father mother guardian parent emergency occupation',
    'branch department course batch hostel transport college graduation year',
    '10th x ssc 12th xii intermediate diploma school board percentage',
    'semester sgpa cgpa credits marks subjects',
    'backlog arrears attempts',
    'skill language training',
    'certificate achievement award',
    'project internship work experience',
    'role location salary relocation placement',
    'interview offer application',
    'document photo resume marksheet upload',
    'consent administration privacy',
  ][index];
  Future<void> findEntryField() async {
    String query = '';
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Find a field or section'),
          content: SizedBox(
            width: 520,
            height: 420,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Find a field',
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Try branch, father, 10th, CGPA',
                  ),
                  onChanged: (v) =>
                      update(() => query = v.toLowerCase().trim()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (var i = 0; i < 15; i++)
                        if ('${schema['tabs'][i]}'.toLowerCase().contains(
                              query,
                            ) ||
                            query.isEmpty ||
                            entryKeywords(i).contains(query))
                          ListTile(
                            leading: Icon(icons[i]),
                            title: Text(schema['tabs'][i]['title']),
                            subtitle: Text(entryKeywords(i)),
                            onTap: () {
                              setState(() {
                                tab = i;
                                essentialsOnly = false;
                              });
                              Navigator.pop(c);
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
          ],
        ),
      ),
    );
  }

  Widget entryTools() => card(
    '',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : batchDefaults,
              icon: const Icon(Icons.copy_all_outlined),
              label: const Text('Batch entry defaults'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : findEntryField,
              icon: const Icon(Icons.search),
              label: const Text('Find field / section'),
            ),
            FilterChip(
              label: const Text('Essential fields'),
              selected: essentialsOnly,
              onSelected: (value) => setState(() => essentialsOnly = value),
            ),
            const Text(
              'Create with essentials, then complete optional sections from the student profile.',
            ),
            FilterChip(
              label: const Text('Compact spacing'),
              selected: compactEntry,
              onSelected: (v) => setState(() => compactEntry = v),
            ),
            FilterChip(
              label: const Text('Entry tips'),
              selected: showEntryTips,
              onSelected: (v) => setState(() => showEntryTips = v),
            ),
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      final valid = entryForm.currentState?.validate() ?? true;
                      toast(
                        context,
                        valid
                            ? 'Visible fields checked. Final creation validates all sections.'
                            : 'Correct the highlighted fields.',
                      );
                    },
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Check this section'),
            ),
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      await context.push('/settings');
                      if (!mounted) return;
                      try {
                        final updated = await api.request('/catalog');
                        if (mounted) setState(() => catalog = updated);
                      } catch (e) {
                        if (mounted) toast(context, errorText(e));
                      }
                    },
              icon: const Icon(Icons.settings_outlined),
              label: const Text('Manage entry choices'),
            ),
          ],
        ),
        if (showEntryTips)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Tab moves to the next field. Save Draft accepts incomplete entries. Blank = unknown; 0 = confirmed zero. Saved attachments are restored with the draft.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
        if (api.studentEntryDefaults.isNotEmpty)
          Text(
            'Batch defaults active for ${api.studentEntryDefaults.length} fields · new forms fill blanks only',
            style: const TextStyle(color: blue, fontSize: 12),
          ),
        const SizedBox(height: 8),
        Text(
          'Step ${tab + 1} of 15 - ${schema['tabs'][tab]['title']}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
  Widget mobileSectionSelector() {
    const groups = [
      [0, 1, 2, 3, 4],
      [5, 6, 7],
      [8, 9, 10, 11, 12, 13],
      [14],
    ];
    const names = [
      'Basic details',
      'Academic details',
      'Skills & documents',
      'Review & submit',
    ];
    final group = groups.indexWhere((items) => items.contains(tab));
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${group + 1}/4 · ${names[group]}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            PopupMenuButton<int>(
              tooltip: 'Registration steps',
              onSelected: (i) => setState(() => tab = groups[i].first),
              itemBuilder: (_) => [
                for (var i = 0; i < names.length; i++)
                  PopupMenuItem(value: i, child: Text('${i + 1}. ${names[i]}')),
              ],
            ),
          ],
        ),
        DropdownButtonFormField<int>(
          key: ValueKey('mobile-section-$tab'),
          initialValue: tab,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Section'),
          items: [
            for (final i in groups[group])
              DropdownMenuItem(
                value: i,
                child: Text(schema['tabs'][i]['title']),
              ),
          ],
          onChanged: busy ? null : (i) => setState(() => tab = i!),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget readiness() {
    final count = List.generate(15, tabHasData).where((v) => v).length;
    return card(
      '',
      Column(
        children: [
          InkWell(
            onTap: busy ? null : pickPhoto,
            child: Column(
              children: [
                CircleAvatar(
                  radius: 60,
                  backgroundColor: const Color(0xFFEDF1FF),
                  backgroundImage: photoBytes == null
                      ? null
                      : MemoryImage(photoBytes),
                  child: photoBytes == null
                      ? const Icon(
                          Icons.add_a_photo_outlined,
                          size: 40,
                          color: blue,
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Upload photo',
                  style: TextStyle(color: blue, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 5),
                const Text(
                  'JPG or PNG · Up to 2 MB',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Divider(),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sections started',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${(count / 15 * 100).round()}%',
                style: const TextStyle(
                  color: blue,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: count / 15,
            minHeight: 9,
            borderRadius: BorderRadius.circular(8),
            color: const Color(0xFF28C4B6),
            backgroundColor: const Color(0xFFE9EEF5),
          ),
          const SizedBox(height: 20),
          for (var i = 0; i < 15; i++)
            InkWell(
              onTap: () => setState(() => tab = i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Icon(
                      tabHasData(i)
                          ? Icons.check_circle_outline
                          : Icons.radio_button_unchecked,
                      color: tabHasData(i) ? const Color(0xFF25B99B) : muted,
                      size: 19,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        schema['tabs'][i]['title'],
                        style: TextStyle(
                          fontSize: 12,
                          color: i == tab ? blue : navy,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFEEEBFF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Placement-ready profiles\n\nComplete academics and skills to improve eligibility matching. Completion measures entered sections, not eligibility.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Color(0xFF37308D),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (schema == null) {
      return Center(
        child: error == null ? const CircularProgressIndicator() : Text(error!),
      );
    }
    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            borderSide: BorderSide(color: Color(0xFFD5DEED)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            borderSide: BorderSide(color: Color(0xFFD5DEED)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            borderSide: BorderSide(color: blue),
          ),
          labelStyle: TextStyle(color: navy, fontSize: 13),
        ),
      ),
      child: Form(
        key: entryForm,
        child: PopScope(
          canPop: !dirty && !busy,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) toast(context, 'Save your draft before leaving');
          },
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: UiLayout.pagePadding(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (UiLayout.mobile(context))
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Add student',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Save draft',
                              onPressed: busy || studentId != null
                                  ? null
                                  : () => act(),
                              icon: const Icon(Icons.save_outlined),
                            ),
                            IconButton(
                              tooltip: 'Import students',
                              onPressed: busy
                                  ? null
                                  : () => context.go('/settings/student360'),
                              icon: const Icon(Icons.upload_file_outlined),
                            ),
                          ],
                        )
                      else
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 24,
                          runSpacing: 16,
                          children: [
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Students  /  Add Student',
                                  style: TextStyle(color: muted),
                                ),
                                SizedBox(height: 18),
                                Text(
                                  'Add Student',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF080F24),
                                  ),
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'Build a complete student profile for better placement matches.',
                                  style: TextStyle(color: muted),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 10,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () =>
                                            context.go('/settings/student360'),
                                  icon: const Icon(Icons.file_upload_outlined),
                                  label: const Text('Import Students'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: busy || studentId != null
                                      ? null
                                      : () => act(),
                                  icon: const Icon(Icons.save_outlined),
                                  label: const Text('Save Draft'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      const SizedBox(height: 16),
                      if (UiLayout.mobile(context))
                        ExpansionTile(
                          title: const Text('Entry tools'),
                          children: [entryTools()],
                        )
                      else
                        entryTools(),
                      const SizedBox(height: 16),
                      if (UiLayout.mobile(context))
                        mobileSectionSelector()
                      else
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: LayoutBuilder(
                            builder: (_, c) {
                              final columns = c.maxWidth > 1100
                                  ? 8
                                  : c.maxWidth > 740
                                  ? 5
                                  : c.maxWidth > 450
                                  ? 3
                                  : 2;
                              return Wrap(
                                children: [
                                  for (var i = 0; i < 15; i++)
                                    SizedBox(
                                      width: c.maxWidth / columns,
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                          backgroundColor: i == tab
                                              ? const Color(0xFFEEF1FF)
                                              : Colors.white,
                                          foregroundColor: i == tab
                                              ? const Color(0xFF3135EE)
                                              : navy,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 16,
                                            horizontal: 6,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                            side: BorderSide(
                                              color: i == tab
                                                  ? const Color(0xFF4845FF)
                                                  : Colors.transparent,
                                            ),
                                          ),
                                        ),
                                        onPressed: busy
                                            ? null
                                            : () => setState(() => tab = i),
                                        icon: Icon(icons[i], size: 20),
                                        label: Text(
                                          schema['tabs'][i]['title'],
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 20),
                      if (error != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 18),
                          padding: const EdgeInsets.all(16),
                          color: const Color(0xFFFFEBEE),
                          child: SelectableText(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      LayoutBuilder(
                        builder: (_, c) => c.maxWidth > 1000
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: tabContent()),
                                  const SizedBox(width: 18),
                                  SizedBox(width: 300, child: readiness()),
                                ],
                              )
                            : Column(
                                children: [
                                  tabContent(),
                                  ExpansionTile(
                                    title: const Text('Progress & photo'),
                                    children: [readiness()],
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE7ECF4))),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 20,
                  runSpacing: 10,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          dirty ? Icons.edit_outlined : Icons.check_circle,
                          color: dirty ? muted : const Color(0xFF31BC77),
                          size: 21,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          dirty ? 'Unsaved changes' : saved,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  if (!dirty || await saveDraft()) {
                                    if (context.mounted) {
                                      context.go('/students');
                                    }
                                  }
                                },
                          child: const Text('Save draft & close'),
                        ),
                        if (tab < 14 && studentId == null)
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () => act(submit: true, close: true),
                            child: const Text('Create & close'),
                          ),
                        if (tab > 0)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => tab--),
                            child: const Text('Back'),
                          ),
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () => act(
                                  next: tab < 14,
                                  submit: tab == 14 || studentId != null,
                                ),
                          icon: busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.arrow_forward, size: 18),
                          label: Text(
                            studentId != null
                                ? 'Retry attachments'
                                : tab == 14
                                ? 'Create Student'
                                : 'Save & Next',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
