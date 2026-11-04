part of '../main.dart';

const workspaceSurface = Color(0xFFF8FAFD);
const workspaceLine = Color(0xFFE3E9F2);

class WorkspaceRail extends StatelessWidget {
  final String selected;
  final List<(String, IconData, String)> destinations;
  final FutureOr<void> Function(String)? onNavigate;
  const WorkspaceRail({
    super.key,
    required this.selected,
    required this.destinations,
    this.onNavigate,
  });
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: Container(
      width: 224,
      decoration: const BoxDecoration(
        border: Border(right: BorderSide(color: workspaceLine)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 26, 14, 8),
              child: Brand(),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(21, 0, 12, 25),
              child: Text(
                'CAMPUS PLACEMENT WORKSPACE',
                style: TextStyle(
                  fontSize: 8.5,
                  letterSpacing: 1.25,
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 0, 12, 12),
              child: Text(
                'WORKSPACE',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.6,
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final item in destinations.where(
                    (d) => canOpenWorkspace(d.$3),
                  ))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Material(
                        color: selected == item.$3
                            ? const Color(0xFFEDF2FF)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        child: ListTile(
                          selected: selected == item.$3,
                          selectedColor: blue,
                          textColor: muted,
                          iconColor: muted,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          minLeadingWidth: 19,
                          horizontalTitleGap: 12,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 13,
                          ),
                          leading: Icon(item.$2, size: 19),
                          title: Text(
                            item.$1,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected == item.$3
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          trailing: selected == item.$3
                              ? Container(
                                  width: 5,
                                  height: 5,
                                  decoration: const BoxDecoration(
                                    color: blue,
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : null,
                          onTap: () {
                            if (Scaffold.maybeOf(context)?.isDrawerOpen ??
                                false) {
                              Scaffold.of(context).closeDrawer();
                            }
                            if (onNavigate != null) {
                              onNavigate!(item.$3);
                            } else {
                              context.go(item.$3);
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Divider(color: workspaceLine),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 18),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFFEDF2FF),
                    child: Text(
                      (api.user?['name'] as String? ?? 'U')
                              .characters
                              .firstOrNull
                              ?.toUpperCase() ??
                          'U',
                      style: const TextStyle(
                        color: blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          api.user?['name'] ?? 'Campus workspace',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: navy,
                          ),
                        ),
                        Text(
                          api.user?['institution_name'] ??
                              'Institution workspace',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Account security',
                    onPressed: () => context.go('/account-security'),
                    icon: const Icon(
                      Icons.settings_outlined,
                      size: 18,
                      color: muted,
                    ),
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

class WorkspaceSearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final bool loading;
  final String label, hint;
  const WorkspaceSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.label,
    required this.hint,
    this.loading = false,
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: focusNode,
    builder: (context, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: blue.withValues(alpha: focusNode.hasFocus ? 0.10 : 0.035),
            blurRadius: focusNode.hasFocus ? 20 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: const TextStyle(fontSize: 14, color: navy),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 12,
          ),
          prefixIcon: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Icon(Icons.manage_search_rounded, size: 20, color: blue),
          ),
          suffixIcon: loading
              ? const Padding(
                  padding: EdgeInsets.all(17),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : MediaQuery.sizeOf(context).width > 700
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: workspaceSurface,
                      border: Border.all(color: workspaceLine),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Ctrl K',
                      style: TextStyle(color: muted, fontSize: 10),
                    ),
                  ),
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: workspaceLine),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD2DCF5)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: blue, width: 1.4),
          ),
        ),
      ),
    ),
  );
}

String workspaceCount(dynamic value) => '$value'.replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (match) => '${match[1]},',
);
