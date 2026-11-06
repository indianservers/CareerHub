part of '../../main.dart';

Future<void> previewPrivateDocument(BuildContext context, String path) async {
  try {
    final data = await api.request(
      '$path${path.contains('?') ? '&' : '?'}preview=true',
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${data['filename']} · Preview'),
        content: SizedBox(
          width: 760,
          height: 520,
          child: SingleChildScrollView(
            child: data['image_base64'] != null
                ? Image.memory(base64Decode(data['image_base64']))
                : SelectableText(data['text'] ?? 'Preview unavailable'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

String listContactText(dynamic row) {
  final email =
      '${row['email'] ?? row['official_email'] ?? row['primary_hr_email'] ?? ''}'
          .trim();
  final phone =
      '${row['phone'] ?? row['mobile'] ?? row['business_phone'] ?? row['primary_hr_phone'] ?? ''}'
          .trim();
  return 'Email: ${email.isEmpty ? '—' : email}\nMobile: ${phone.isEmpty ? '—' : phone}';
}

class ListContactDetails extends StatelessWidget {
  final dynamic row;
  const ListContactDetails(this.row, {super.key});
  @override
  Widget build(BuildContext context) => Text(
    listContactText(row),
    style: const TextStyle(fontSize: 12, height: 1.5),
    softWrap: true,
  );
}

class ProfileTag extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const ProfileTag(this.label, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(4),
      side: const BorderSide(color: Color(0xFFE0E4EC)),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: onTap == null
                ? const Color(0xFF536581)
                : const Color(0xFF245DFF),
          ),
        ),
      ),
    ),
  );
}

class ProfileListCard extends StatelessWidget {
  final String title;
  final String? location, subtitle;
  final Widget avatar;
  final Widget? selection, trailing;
  final List<Widget> tags, details;
  final VoidCallback? onTap;
  final bool selected;
  const ProfileListCard({
    super.key,
    required this.title,
    required this.avatar,
    this.location,
    this.subtitle,
    this.selection,
    this.trailing,
    this.tags = const [],
    this.details = const [],
    this.onTap,
    this.selected = false,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Container(
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFF0F5FF) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? const Color(0xFF4064FF) : const Color(0xFFE0E4EC),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: Color(0xFF4064FF), width: 3),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ?selection,
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: ClipOval(child: avatar),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 4,
                            runSpacing: 2,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF10233F),
                                ),
                              ),
                              if (location?.trim().isNotEmpty == true)
                                Text(
                                  '· $location',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: Color(0xFF536581),
                                  ),
                                ),
                            ],
                          ),
                          if (subtitle?.trim().isNotEmpty == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                subtitle!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: Color(0xFF536581),
                                ),
                              ),
                            ),
                          if (tags.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: tags,
                              ),
                            ),
                          for (final detail in details)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: detail,
                            ),
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ImportTemplateButtons extends StatefulWidget {
  final String path, filename;
  final bool enabled;
  final Map<String, dynamic> query;
  final List<String> formats;
  const ImportTemplateButtons({
    super.key,
    required this.path,
    required this.filename,
    this.enabled = true,
    this.query = const {},
    this.formats = const ['csv', 'xlsx'],
  });
  @override
  State<ImportTemplateButtons> createState() => _ImportTemplateButtonsState();
}

class _ImportTemplateButtonsState extends State<ImportTemplateButtons> {
  bool downloading = false;
  Future<void> download(String format) async {
    final filename = widget.filename;
    setState(() => downloading = true);
    try {
      final bytes = await api.request(
        widget.path,
        query: {...widget.query, 'format': format},
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), '$filename.$format');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final format in widget.formats)
        OutlinedButton.icon(
          onPressed: widget.enabled && !downloading
              ? () => download(format)
              : null,
          icon: const Icon(Icons.download_outlined),
          label: Text(
            'Download ${format == 'xlsx' ? 'Excel' : 'CSV'} template',
          ),
        ),
    ],
  );
}

class Brand extends StatelessWidget {
  final bool light;
  const Brand({super.key, this.light = false});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: blue,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          'CampusHub',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 22,
            color: light ? Colors.white : navy,
          ),
        ),
      ),
    ],
  );
}

class Remote extends StatefulWidget {
  final String path;
  final String method;
  final Map<String, dynamic>? data;
  final Widget Function(dynamic, VoidCallback) builder;
  const Remote({
    super.key,
    required this.path,
    required this.builder,
    this.method = 'GET',
    this.data,
  });
  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> {
  Map<String, Future<dynamic>>? cache;
  bool initialized = false, loading = true, hasValue = false;
  dynamic value;
  Object? error;
  int generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    cache = context
        .dependOnInheritedWidgetOfExactType<DetailRequestScope>()
        ?.requests;
    if (!initialized) {
      initialized = true;
      load();
    }
  }

  String get requestKey =>
      '${widget.method}:${widget.path}:${jsonEncode(widget.data)}';

  Future<void> load() async {
    final ticket = ++generation;
    final key = requestKey;
    Future<dynamic> request() =>
        api.request(widget.path, method: widget.method, data: widget.data);
    try {
      final result = await (widget.method == 'GET' && cache != null
          ? cache!.putIfAbsent(key, request)
          : request());
      if (!mounted || ticket != generation) return;
      setState(() {
        value = result;
        hasValue = true;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        error = e;
      });
    }
  }

  @override
  void didUpdateWidget(Remote old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path ||
        old.method != widget.method ||
        jsonEncode(old.data) != jsonEncode(widget.data)) {
      // A different resource must never display the previous resource's data.
      hasValue = false;
      value = null;
      reload();
    }
  }

  void reload() {
    setState(() {
      loading = true;
      error = null;
      cache?.remove(requestKey);
    });
    load();
  }

  Widget failure() => Material(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_outlined),
          const SizedBox(width: 12),
          Expanded(child: Text(errorText(error!))),
          TextButton(onPressed: reload, child: const Text('Try again')),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!hasValue) {
      if (error != null) {
        return SingleChildScrollView(child: failure());
      }
      return const ContentSkeleton();
    }
    // Keep the content at the same tree position so scroll, focus, and local
    // widget state survive refreshes, including failed refresh requests.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.builder(value, reload),
        if (loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              minHeight: 2,
              semanticsLabel: 'Refreshing content',
            ),
          ),
        if (error != null)
          Positioned(bottom: 0, left: 0, right: 0, child: failure()),
      ],
    );
  }
}

class PageContent extends StatelessWidget {
  final List<Widget> children;
  const PageContent({super.key, required this.children});
  @override
  Widget build(BuildContext context) =>
      ListView(padding: UiLayout.pagePadding(context), children: children);
}

class ContentSkeleton extends StatelessWidget {
  const ContentSkeleton({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading content',
    liveRegion: true,
    child: ExcludeSemantics(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 20),
              for (final width in [
                180.0,
                double.infinity,
                double.infinity,
                double.infinity,
              ])
                Container(
                  height: 28,
                  width: width,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDF1F7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ImportErrorDownload extends StatelessWidget {
  final List<dynamic> errors;
  final String filename;
  const ImportErrorDownload({
    super.key,
    required this.errors,
    this.filename = 'student-import-errors.json',
  });
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.download_outlined, size: 18),
    label: Text('Download error report (${errors.length})'),
    onPressed: () async {
      try {
        await saveDownload(
          utf8.encode(
            const JsonEncoder.withIndent('  ').convert({'errors': errors}),
          ),
          filename,
        );
      } catch (error) {
        if (context.mounted) toast(context, errorText(error));
      }
    },
  );
}

class Heading extends StatelessWidget {
  final String title, subtitle;
  final Widget? action;
  const Heading(this.title, this.subtitle, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: LayoutBuilder(
      builder: (context, box) {
        final text = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontSize: box.maxWidth < 600 ? 22 : null),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ],
        );
        if (box.maxWidth < 600 && action is ButtonStyleButton) {
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                child: action!,
              ),
            ],
          );
        }
        if (box.maxWidth < 600 && (action == null || action is IconButton)) {
          return Row(
            children: [
              Expanded(child: text),
              ?action,
            ],
          );
        }
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: box.maxWidth < 600 ? box.maxWidth : box.maxWidth * .65,
              child: text,
            ),
            ?action,
          ],
        );
      },
    ),
  );
}

class Panel extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const Panel(this.title, {super.key, required this.child, this.trailing});
  @override
  Widget build(BuildContext context) {
    if (UiLayout.mobile(context) &&
        (title == 'Report & filters' || title == 'File storage')) {
      return Card(
        child: ExpansionTile(
          title: Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          trailing: trailing,
          maintainState: true,
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [child],
        ),
      );
    }
    return Card(
      child: Padding(
        padding: EdgeInsets.all(UiLayout.mobile(context) ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final String title, message;
  final IconData icon;
  const Empty(
    this.title,
    this.message, {
    super.key,
    this.icon = Icons.inbox_outlined,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
    child: Center(
      child: Column(
        children: [
          Icon(icon, color: const Color(0xFF9DB0D4), size: 38),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, fontSize: 12, height: 1.6),
          ),
        ],
      ),
    ),
  );
}

class Status extends StatelessWidget {
  final String value;
  const Status(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final normalized = value.toLowerCase().replaceAll(' ', '_');
    final positive = {
      'active',
      'verified',
      'confirmed',
      'cleared',
      'eligible',
      'selected',
      'placed',
      'accepted',
      'joined',
      'present',
      'passed',
    };
    final negative = {
      'ineligible',
      'rejected',
      'failed',
      'absent',
      'declined',
      'withdrawn',
      'cancelled',
    };
    final waiting = {
      'pending',
      'data_incomplete',
      'incomplete',
      'verification_pending',
      'on_hold',
      'draft',
      'not_marked',
      'expired',
    };
    final purple = {'shortlisted', 'offer_released', 'released', 'approved'};
    final color = positive.contains(normalized)
        ? const Color(0xFF087F5B)
        : negative.contains(normalized)
        ? const Color(0xFFBC3347)
        : waiting.contains(normalized)
        ? const Color(0xFF8C5B00)
        : purple.contains(normalized)
        ? const Color(0xFF7043BD)
        : blue;
    final label = normalized == 'pending' ? 'Pending' : fieldLabel(value);
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

class Info extends StatelessWidget {
  final String label, value;
  const Info(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 190,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 12)),
        const SizedBox(height: 7),
        SelectableText(
          value,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ],
    ),
  );
}

class AdaptivePair extends StatelessWidget {
  final Widget left, right;
  const AdaptivePair({super.key, required this.left, required this.right});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => box.maxWidth > 750
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 24),
              Expanded(child: right),
            ],
          )
        : Column(children: [left, const SizedBox(height: 20), right]),
  );
}
