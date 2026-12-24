extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
var tag := "bank"
func run() -> void:
	percent = 100
	await start_sandbox(true)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	slope(-0.12, lot)
	await frames(30)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	hud.visible = false
	var sheet := Image.create(1280, 1080, false, Image.FORMAT_RGB8)
	await view(PI + 0.4, 0.45, 12.0, Vector3(5, 0.6, 9))
	await snap(sheet, 0)
	session.request_action(&"set_attachment_tool", {"preset": &"deck_raised"})
	await frames(3)
	await click(at_plan(Vector3(5.4, 1.5, 7)))
	await frames(12)
	print("INFO ", session.plan.attachments.size(), " ", issues_of(session.selected_attachment), " cents ", session.plan.grade.cents if session.plan.grade != null else -1)
	session.select_attachment(0)
	session.select_mass(0)
	await view(PI + 0.4, 0.45, 12.0, Vector3(5, 0.6, 9))
	await snap(sheet, 1)
	await view(PI + 0.9, 0.12, 9.0, Vector3(5, 0.6, 9))
	await snap(sheet, 2)
	await view(0.3, 0.7, 14.0, Vector3(5, 0.6, 9))
	await snap(sheet, 3)
	await view(PI + 0.4, 1.2, 14.0, Vector3(5, 0.6, 9))
	await snap(sheet, 4)
	hud.visible = true
	print("INFO apply ", session.build_status(session.site_blueprint()))
	print("INFO same ", TerrainService.get_canvas().get_revision()); session.request_action(&"build", {})
	await frames(30)
	hud.visible = false
	await view(PI + 0.4, 0.45, 12.0, Vector3(5, 0.6, 9))
	await snap(sheet, 5)
	sheet.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % tag, 0.9)
	print("RESULT finished")
func snap(sheet: Image, n: int) -> void:
	await drawn(4)
	var image := get_tree().root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	image.resize(640, 360, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(image, Rect2i(0, 0, 640, 360), Vector2i(n % 2 * 640, n / 2 * 360))
