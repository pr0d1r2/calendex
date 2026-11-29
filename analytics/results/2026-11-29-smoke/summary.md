# Analytics timings (2026-11-29, 3 runs each)

median (min-max). Machine and versions: machine.txt. Parity: parity.txt.

Smoke only (analytics T4): 3 runs at 1m while another agent worked on the same machine, so the numbers are noisy. pyspark starts a JVM per run; connect reuses one warm server JVM (its first run includes JIT warm-up). sql CPU is the Python client (`engine_sql`, psycopg) plus every postgres process; its RSS is not comparable. CPU here is the last ps sample, which missed what ran after it (analytics B5): an undercount, worst for the short Go runs. The timed runs are analytics T5 (`run.sh` on a quiet machine).

| size | engine | wall s | CPU s | peak RSS MiB |
|---|---|---|---|---|
| 1m | sql | 1.226 (1.118-1.251) | 1.12 (1.05-1.18) | - |
| 1m | go | 0.249 (0.247-0.749) | 0.76 (0.76-0.79) | 129 (122-142) |
| 1m | pyspark | 6.625 (6.161-7.060) | 19.00 (18.53-19.65) | 1358 (1291-1796) |
| 1m | connect | 1.665 (1.468-4.298) | 9.39 (7.79-16.82) | 1437 (1385-1560) |
