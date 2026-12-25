# RB0.3 · Road and path geometry

Baseline cae99c19, contract v12. These rows are proposals for review before use. They add no keys to any provider in Wave 0.

* A station references the original oriented segment, its revision and its 3D arc distance in metres. An example is `{host: &"main", revision: 9, s_m: 20.0, side: 1}`. Positive means right from start to end, given by tangent × up. A reverse driver sees the opposite side. Derive position, grade using horizontal run, frame and band bounds. Never persist a sample index.
* A curve records `{id: &"bend", start: &"junction", end: &"east", through: Vector3(30,0,8), tangent_in: Vector3.RIGHT, tangent_out: Vector3.RIGHT}`. Keep samples derived. Absent intent keeps the exact legacy polyline, bridge and path handles.
* A directed lane records `{id: &"main_f0", host: &"main", direction: 1, from_m: 0.0, to_m: 60.0, center_m: 1.7, width_m: 3.4, successors: []}`. Keep interval bounds increasing in host orientation even for direction −1. Retain IDs through an edit via explicit old interval → new host interval mappings. A branch owns a new ID. Continue beside has independent successors. Only a merge terminates at a target lane. An absent direction contributes zero reverse edges.
* Example split at 23 m maps [0,23] to the first child at 0, [23,60] to the second at 0 with 23 m phase carry. Use the downstream child for ownership of the shared point. Shared endpoints may appear in both rendered strips. Keep physical support and paint ownership singular.

RoadRoot owns RoadTraffic. StreetCircuit builds closed cosmetic loops with an independent three-probe tire height and no route demand. Through cars have another sampler. Feet use TerrainService → TerrainCanvas → PathRelief, backed by StreetHeights and PathRibbons. See the producer inventory in [evidence](RB0.3.evidence/producers.md).
