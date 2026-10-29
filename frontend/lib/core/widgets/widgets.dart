part of '../../main.dart';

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
      Text(
        'CampusHub',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 22,
          color: light ? Colors.white : navy,
        ),
      ),
    ],
  );
}

class Remote extends StatefulWidget {
  final String path;
  final Widget Function(dynamic, VoidCallback) builder;
  const Remote({super.key, required this.path, required this.builder});
  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> {
  late Future<dynamic> future;
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(Remote old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      reload();
    }
  }

  void reload() {
    setState(() {
      future = api.request(widget.path);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, color: muted, size: 40),
              const SizedBox(height: 16),
              Text(errorText(snapshot.error!)),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: reload, child: const Text('Try again')),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return widget.builder(snapshot.data, reload);
    },
  );
}

class PageContent extends StatelessWidget {
  final List<Widget> children;
  const PageContent({super.key, required this.children});
  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 18 : 36),
    children: children,
  );
}

class Heading extends StatelessWidget {
  final String title, subtitle;
  final Widget? action;
  const Heading(this.title, this.subtitle, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 7),
            Text(subtitle, style: const TextStyle(color: muted, fontSize: 13)),
          ],
        ),
        ?action,
      ],
    ),
  );
}

class Panel extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const Panel(this.title, {super.key, required this.child, this.trailing});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 20),
          child,
        ],
      ),
    ),
  );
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
    final positive = [
      'active',
      'verified',
      'confirmed',
      'cleared',
    ].contains(value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: positive ? const Color(0xFFE7F7F0) : const Color(0xFFEEF2FE),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        value.replaceAll('_', ' '),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: positive ? const Color(0xFF17835F) : blue,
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
