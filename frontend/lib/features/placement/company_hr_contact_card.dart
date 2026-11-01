part of '../../main.dart';

class CompanyHRContactCard extends StatefulWidget {
  final dynamic contact;
  final bool canEdit, busy;
  final Future<void> Function(Map<String, dynamic>) save;
  final VoidCallback open;
  final Future<void> Function(String) launch;
  const CompanyHRContactCard({
    super.key,
    required this.contact,
    required this.canEdit,
    required this.busy,
    required this.save,
    required this.open,
    required this.launch,
  });
  @override
  State<CompanyHRContactCard> createState() => _CompanyHRContactCardState();
}

class _CompanyHRContactCardState extends State<CompanyHRContactCard> {
  final phone = TextEditingController(), email = TextEditingController();
  final form = GlobalKey<FormState>();
  bool editing = false, busy = false;
  String? error;
  bool get dirty =>
      editing &&
      (phone.text.trim() !=
              '${widget.contact['business_phone'] ?? ''}'.trim() ||
          email.text.trim() !=
              '${widget.contact['official_email'] ?? ''}'.trim());
  void cancelEditing() {
    if (mounted) {
      setState(() {
        editing = false;
        error = null;
      });
    }
  }

  @override
  void dispose() {
    phone.dispose();
    email.dispose();
    super.dispose();
  }

  bool present(String key) => '${widget.contact[key] ?? ''}'.trim().isNotEmpty;
  Future<void> save(Map<String, dynamic> changes) async {
    if (busy || widget.busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save(changes);
      if (mounted) setState(() => editing = false);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget contactValue(String key, String label) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SelectableText(
            '$label: ${present(key) ? widget.contact[key] : 'Not provided'}',
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
      if (present(key))
        IconButton(
          tooltip: 'Copy $label',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_outlined, size: 16),
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: '${widget.contact[key]}'),
            );
            if (mounted) toast(context, '$label copied.');
          },
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final contact = widget.contact;
    final inactive = contact['contact_status'] == 'inactive';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: crmBox(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: crmAvatar(crmLabel(contact['full_name']), size: 36),
              title: Text(
                crmLabel(contact['full_name']),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(crmLabel(contact['designation'])),
              onTap: widget.open,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (contact['is_primary'] == true)
                  crmBadge('Primary HR contact'),
                if (inactive) crmBadge('Inactive', color: crmMuted),
                if (!present('business_phone'))
                  crmBadge('Missing mobile', color: const Color(0xFF9A5B00)),
                if (!present('official_email'))
                  crmBadge('Missing email', color: const Color(0xFF9A5B00)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              present('verified_at')
                  ? 'Last verified: ${crmTime(contact, 'verified_at')}'
                  : 'Contact details not yet verified',
              style: const TextStyle(fontSize: 11, color: crmMuted),
            ),
            if (editing)
              Form(
                key: form,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: phone,
                      enabled: !busy,
                      keyboardType: TextInputType.phone,
                      maxLength: 30,
                      decoration: const InputDecoration(
                        labelText: 'Mobile number',
                      ),
                      validator: (v) {
                        final value = (v ?? '').trim();
                        if (value.isNotEmpty &&
                            (!RegExp(r'^[+0-9(). \-]+$').hasMatch(value) ||
                                value.replaceAll(RegExp(r'[^0-9]'), '').length <
                                    7)) {
                          return 'Enter a valid mobile number';
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      controller: email,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      maxLength: 254,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isNotEmpty &&
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(v!.trim())
                          ? 'Enter a valid email address'
                          : null,
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Changing mobile or email clears the previous verification.',
                        style: TextStyle(fontSize: 11, color: crmMuted),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () {
                                  if (form.currentState!.validate()) {
                                    save({
                                      'business_phone':
                                          phone.text.trim().isEmpty
                                          ? null
                                          : phone.text.trim(),
                                      'official_email':
                                          email.text.trim().isEmpty
                                          ? null
                                          : email.text.trim(),
                                    });
                                  }
                                },
                          child: Text(
                            busy ? 'Saving…' : 'Save contact details',
                          ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  editing = false;
                                  error = null;
                                }),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else ...[
              contactValue('business_phone', 'Mobile'),
              contactValue('official_email', 'Email'),
            ],
            for (final field in [
              ('whatsapp_number', 'WhatsApp'),
              ('alternate_email', 'Alternate email'),
              ('office_phone', 'Office phone'),
              ('extension', 'Extension'),
              ('department', 'Department'),
              ('reporting_to', 'Reports to'),
              ('office_location', 'Location'),
              ('preferred_channel', 'Preferred channel'),
              ('availability', 'Availability'),
              ('contact_status', 'Status'),
              ('linkedin_url', 'LinkedIn'),
              ('tags', 'Tags'),
              ('notes', 'Notes'),
            ])
              if (present(field.$1))
                if ([
                  'whatsapp_number',
                  'alternate_email',
                  'office_phone',
                ].contains(field.$1))
                  contactValue(field.$1, field.$2)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: SelectableText(
                      '${field.$2}: ${contact[field.$1]}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (present('business_phone'))
                  TextButton.icon(
                    onPressed: () =>
                        widget.launch('tel:${contact['business_phone']}'),
                    icon: const Icon(Icons.call_outlined, size: 16),
                    label: const Text('Call'),
                  ),
                if (present('official_email'))
                  TextButton.icon(
                    onPressed: () =>
                        widget.launch('mailto:${contact['official_email']}'),
                    icon: const Icon(Icons.mail_outline, size: 16),
                    label: const Text('Email'),
                  ),
                if (widget.canEdit && !editing)
                  TextButton.icon(
                    onPressed: busy || widget.busy
                        ? null
                        : () => setState(() {
                            phone.text = '${contact['business_phone'] ?? ''}';
                            email.text = '${contact['official_email'] ?? ''}';
                            editing = true;
                            error = null;
                          }),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit phone & email'),
                  ),
                if (widget.canEdit &&
                    contact['is_primary'] != true &&
                    !inactive)
                  TextButton.icon(
                    onPressed: busy || widget.busy || editing
                        ? null
                        : () => save({'is_primary': true}),
                    icon: const Icon(Icons.star_outline, size: 16),
                    label: const Text('Set primary'),
                  ),
                TextButton(
                  onPressed: widget.open,
                  child: const Text('View contact'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
