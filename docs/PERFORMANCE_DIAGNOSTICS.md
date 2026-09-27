# Performance diagnostics

IMC records an aggregated Online performance sample every 300 simulation updates (about 10 seconds at full speed).

`PERF_STATE` contains:

- effective update rate (`tps`) and render rate (`fps`);
- maximum update/render gap and slow-frame counts;
- Lua heap size and growth during the interval;
- room entity totals by broad category;
- the six most numerous entity type/variant pairs.

`PERF_HOT` lists the most expensive measured groups. Fiend Folio and StageAPI callback wrappers are sampled once per 64 invocations so profiling does not time every callback. `estimated_ms_s` is an estimate based on sampled average duration and total call count, not an exact engine-wide CPU measurement.

Commands:

- `imc perf` or `imc perf now`: write a report immediately;
- `imc perf off`: disable performance collection;
- `imc perf on`: enable it again.

Regular entity snapshots now run every 300 updates instead of every 30. Effect diagnostics scan every 120 updates. Full snapshots are still written at run start, connection and room transitions.
