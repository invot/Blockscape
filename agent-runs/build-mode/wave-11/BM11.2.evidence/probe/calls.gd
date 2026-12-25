extends "bench.gd"
## calls.gd: how much of drawing is asking the plan and how much is making corners.

class Empty extends "res://systems/building_editor/build_mode/bm4_3_b/GroundSink.gd":
	var n := {"box": 0, "face": 0, "quad": 0, "tri": 0, "blob": 0}
	func box(_f: Transform3D, _c: Vector3, _s: Vector3, _m: StringName, _b: bool = false) -> void: n["box"] += 1
	func face(_f: Transform3D, _a: float, _b: float, _c: float, _d: float, _w: float, _m: StringName) -> void: n["face"] += 1
	func quad(_a: Vector3, _b: Vector3, _c: Vector3, _d: Vector3, _n: Vector3, _m: StringName) -> void: n["quad"] += 1
	func tri(_a: Vector3, _b: Vector3, _c: Vector3, _n: Vector3, _m: StringName) -> void: n["tri"] += 1
	func blob(_c: Vector3, _r: Vector3, _m: StringName, _t: float = 0.0) -> void: n["blob"] += 1


func run() -> void:
	for one: Array in [["2 floors", styled(2)], ["wrap", hang(styled(2), &"porch_wrap")], ["cottage", cottage()], ["apartment", apartment()], ["mixed", complex_property()]]:
		var counted := Empty.new()
		BlockMeshBuilder.append(one[1], counted, Vector2.ZERO)
		print("RESULT %s empty %.2f real %.2f %s" % [one[0], med(func(_i: int) -> void: BlockMeshBuilder.append(one[1], Empty.new(), Vector2.ZERO)),
			med(func(_i: int) -> void: BlockMeshBuilder.append(one[1], BlockMeshBuilder.GroundSink.new(), Vector2.ZERO)), counted.n])
	var sink := BlockMeshBuilder.GroundSink.new()
	var f := Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
	var g := Transform3D(Basis(Vector3.UP, 0.3), Vector3(1, 2, 3))
	for row: Array in [["box", func() -> void: sink.box(f, Vector3(1, 2, 0), Vector3(2, 0.1, 0.1), &"a")], ["turned box", func() -> void: sink.box(g, Vector3(1, 2, 0), Vector3(2, 0.1, 0.1), &"a")],
			["face", func() -> void: sink.face(f, 0, 1, 0, 1, 0.1, &"a")], ["quad", func() -> void: sink.quad(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3.BACK, &"a")],
			["tri", func() -> void: sink.tri(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3.BACK, &"a")], ["blob", func() -> void: sink.blob(Vector3.ZERO, Vector3.ONE, &"a")]]:
		var call: Callable = row[1]
		print("RESULT %s us %.2f" % [row[0], med(func(_i: int) -> void:
			for k in 200:
				call.call()) * 5.0])
