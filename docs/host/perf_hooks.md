# node:perf_hooks

The [common perf_hooks contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/perf_hooks.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/perf_hooks` of node-js.

## Timeline

Pin the native file `src/performance/clock.mojo` from globals-mojo. Its
`Timeline` owns the clock origins, mark and measure entries, optional
string detail and observer registrations. The private declarations and
rules beside it give `node:perf_hooks` access to the timeline. Snapshot
a result before sorting it by start time. Preserve insertion order for
ties. A mark name denotes the most recently inserted mark.

`src/perf_hooks.ts` supplies the public classes. Resolve and validate
measure endpoints before recording. A reversed pair can yield a negative
duration. A negative duration with one endpoint, three fields or a
missing mark fail. With no endpoint, ignore the duration. Copy detail into each returned record. Delivery runs at most
once per queued turn. Disconnect discards queued entries and permits
a later registration. Releasing an observer ends its callback.

Each package instance owns its timeline. On Mojo the two library names
share source code but have separate marks and observers.

## Utilization

The first question enables idle measurement in the loop and records the
start time, with active and idle times both zero. Subsequent snapshots
subtract the loop's nanoseconds in blocking polls from the elapsed
monotonic interval. Subtract integer times before converting durations to
fractional milliseconds. When given a previous result, subtract its
active and idle durations before computing the ratio. A zero interval
has zero utilization.

## Delay

An enabled histogram owns a timer on the loop. Its handler measures
successive wake intervals in nanoseconds. Disable cancels the registration
without clearing samples. Reset clears samples without changing whether
the timer runs. Ending the owner cancels the timer. A program without a
histogram has no timer or sample storage for it. The sampling timer alone
cannot keep the program running after main and all background tasks finish.

Accumulate mean and variance incrementally. Keep exact extrema and count
percentile ranks in logarithmic buckets with ten low bits of precision
after the leading bit. The first 2048 integer values are exact. Allocate
only as far as the greatest sample, bounded by the width of a nanosecond
count. Return a rank within the observed range.

## Native rules and proof

The clock reads use fixed Linux clocks with valid destinations. Each thread owns its timeline.
The origin uses the process start in `/proc/self/stat` or first use when that cannot be read.
Recording, counting and clearing use local state on the calling loop. Observer registration,
delivery and removal require the program loop. An invalid record index gives `ERR_OUT_OF_RANGE`.
Changing observation mode without disconnecting gives `ERR_INVALID_ARG_VALUE` in `nativeObserve`.
Test duplicate and cleared marks, reverse ordering,
negative derived starts, invalid options, delivery and disconnect.

### Files of perf_hooks

- `src/performance/__init__.mojo`
- `src/performance/clock.mojo`, `src/performance/clock.rules.json`, `src/performance/clock.ts`
- `src/perf_hooks.ts`
- `src/perf_hooks/__init__.mojo`
- `src/perf_hooks/entries.ts`
- `src/perf_hooks/records.ts`
- `src/perf_hooks/samples.mojo`, `src/perf_hooks/samples.rules.json`, `src/perf_hooks/samples.ts`
