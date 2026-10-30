# Performance evidence — 30 October 2026

This audit did not rerun a fresh 20,000-student load benchmark. Functional test duration and emulator debug startup are not production performance measurements.

Existing measured workspace results remain available in `.runtime/student-workspace-benchmark.json` and `.runtime/student-workspace-benchmark-search.json`, with methodology in [STUDENT_WORKSPACE_UI.md](STUDENT_WORKSPACE_UI.md). On the prior 20,000-student run, nearest-rank p95 was approximately 6.99 seconds for the directory grid, 8.15 seconds for multiple-column sorting, 5.64 seconds for nested filters, 6.41 seconds for analytics, and 8.76 seconds for a matching search. Do not combine these rich-directory queries with earlier, simpler grid benchmarks.

These latencies remain an improvement opportunity. The current mobile fixes do not claim to resolve database performance. A new run should use the same fixture, query definitions, warm-up, sample count and concurrency, and record hardware and current revision before comparing results.

The emulator's first debug launch took roughly one minute while extracting Dart resources under concurrent builds/tests. This single cold debug observation cannot establish release startup or frame-rate performance. Physical-device release/profile startup, scrolling jank, memory, slow-network behavior and 20,000-row operation timing remain unverified.
