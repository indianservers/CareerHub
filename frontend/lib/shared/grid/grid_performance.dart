part of '../../main.dart';

final gridFrameMetrics = GridFrameMetrics();

class GridFrameMetrics {
  bool started = false;
  final samples = <Map<String, double>>[];
  void start() {
    if (started) return;
    started = true;
    SchedulerBinding.instance.addTimingsCallback((frames) {
      for (final frame in frames) {
        samples.add({
          'build_ms': frame.buildDuration.inMicroseconds / 1000,
          'raster_ms': frame.rasterDuration.inMicroseconds / 1000,
          'total_span_ms': frame.totalSpan.inMicroseconds / 1000,
        });
      }
      if (samples.length > 600) samples.removeRange(0, samples.length - 600);
    });
  }

  Map<String, dynamic> report() {
    double percentile(String key) {
      final values = samples.map((sample) => sample[key]!).toList()..sort();
      return values.isEmpty ? 0 : values[((values.length - 1) * .95).ceil()];
    }

    return {
      'frames': samples.length,
      'build_p95_ms': percentile('build_ms'),
      'raster_p95_ms': percentile('raster_ms'),
      'total_span_p95_ms': percentile('total_span_ms'),
      'scope': 'Last 600 Flutter frame timings in this browser. Frame cost does not establish display FPS.',
    };
  }
}

class GridPerformancePage extends StatefulWidget {
  const GridPerformancePage({super.key});
  @override
  State<GridPerformancePage> createState() => _GridPerformancePageState();
}

class _GridPerformancePageState extends State<GridPerformancePage> {
  late Map<String, dynamic> snapshot;
  @override
  void initState() {
    super.initState();
    snapshot = gridFrameMetrics.report();
  }

  @override
  Widget build(BuildContext context) => PageContent(
    children: [
      Heading(
        'Grid rendering measurements',
        'Record actual Flutter frame costs while navigating and scrolling.',
        action: OutlinedButton(
          onPressed: () => setState(() => snapshot = gridFrameMetrics.report()),
          child: const Text('Refresh measurements'),
        ),
      ),
      Panel(
        'Local browser frame timings',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in snapshot.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text('${fieldLabel(entry.key)}: ${entry.value}'),
              ),
            const Text(
              'These are frame timing samples, not a claim of 60 FPS or superiority to another vendor. An unavailable/empty callback is reported as zero samples.',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              children: [
                OutlinedButton(
                  onPressed: () {
                    gridFrameMetrics.samples.clear();
                    setState(() => snapshot = gridFrameMetrics.report());
                  },
                  child: const Text('Reset samples'),
                ),
                FilledButton(
                  onPressed: () => saveDownload(
                    utf8.encode(jsonEncode(snapshot)),
                    'grid-frame-metrics.json',
                  ),
                  child: const Text('Export measurements'),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
