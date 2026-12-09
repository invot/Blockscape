class_name TrafficOverlayProvider
extends RefCounted
## The &"traffic" overlay (P3.3). OverlayService asks for a heatmap; the HUD's
## catalogue already lists &"traffic" as an info overlay, so nothing under ui/
## changes for this lane.
##
## The image is district-sized: 4 m cells over GridManager.DISTRICT_BOUNDS is
## 100 x 100, the same lattice as the metric fields. The bounds come from
## GridManager, so a district resize cannot leave this overlay behind. Each road segment stamps its
## own cells along its plan polyline, coloured by the slower direction's speed as a
## fraction of free flow:
##
##   >= 0.97 of free flow  green
##   0.90 .. 0.97          amber
##   <= 0.85               red        (full red at ~0.7, i.e. heavy congestion)
##
## Cells with no road stay transparent, so the overlay reads as a network, not a
## field. Rebuilds are cached and refreshed at 2 Hz, not on every 10 Hz step.

const OVERLAY_ID := &"traffic"
const OVERLAY_GROUP := &"info"
const CELL_SIZE_M := 4.0
const STAMP_RADIUS := 1 ## cells; a 3 x 3 stamp covers a 12 m road width
const ALPHA := 0.72
## Refresh at 2 Hz: the HUD polls at 0.5 s, so a finer cache only burns CPU.
const REFRESH_REVISION_STEP := 5
const GREEN := Color(0.22, 0.74, 0.36, ALPHA)
const AMBER := Color(0.96, 0.72, 0.16, ALPHA)
const RED := Color(0.88, 0.24, 0.22, ALPHA)

var _traffic: TrafficSim = null
var _segments: Array[RoadSegment] = []
var _texture: ImageTexture = null
var _cache_key := ""
var _segments_revision := 0


## Hand the provider the current traffic model and the segments it should draw.
## Called from MobilityRoot on every road rebuild.
func setup(traffic: TrafficSim, segments: Array[RoadSegment]) -> void:
	_traffic = traffic
	_segments = segments.duplicate()
	_segments_revision += 1
	_texture = null
	_cache_key = ""


func get_overlay_group() -> StringName:
	return OVERLAY_GROUP


func get_overlay_label() -> String:
	return "Traffic"


## OverlayService contract §5c: null means "no data yet", never an error. A network
## of lane-less paths carries no motor traffic, so it answers null rather than a
## blank swatch the legend would call live data.
func get_heatmap() -> Texture2D:
	if _traffic == null or _segments.is_empty():
		return null
	var step := maxi(1, int(_traffic.get_revision() / REFRESH_REVISION_STEP))
	var key := "%d:%d" % [_segments_revision, step]
	if key == _cache_key and _texture != null:
		return _texture
	var image := build_image()
	if image == null:
		return null
	_texture = ImageTexture.create_from_image(image)
	_cache_key = key
	return _texture


## The image without the cache, so a test can inspect pixels.
func build_image() -> Image:
	if _traffic == null or _segments.is_empty():
		return null
	var bounds := GridManager.get_bounds()
	var cells := int(bounds.size.x / CELL_SIZE_M)
	if cells <= 0:
		return null
	var image := Image.create(cells, cells, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var painted := false
	for raw in _segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		painted = true
		var colour := _colour(_traffic.get_edge_speed_ratio(segment.id))
		for point in segment.get_plan_polyline(2.0):
			_stamp(image, bounds, point, colour)
	if not painted:
		return null
	return image


## Colour for a speed ratio, 0 (stopped) .. 1 (free flow).
func _colour(ratio: float) -> Color:
	if ratio >= 0.97:
		return GREEN
	if ratio >= 0.90:
		return GREEN.lerp(AMBER, (0.97 - ratio) / 0.07)
	if ratio <= 0.85:
		return RED
	return AMBER.lerp(RED, (0.90 - ratio) / 0.05)


func _stamp(image: Image, bounds: Rect2, xz: Vector2, colour: Color) -> void:
	var cells := image.get_width()
	var cell_x := int(floor((xz.x - bounds.position.x) / CELL_SIZE_M))
	var cell_y := int(floor((xz.y - bounds.position.y) / CELL_SIZE_M))
	for dx in range(-STAMP_RADIUS, STAMP_RADIUS + 1):
		for dy in range(-STAMP_RADIUS, STAMP_RADIUS + 1):
			var x := cell_x + dx
			var y := cell_y + dy
			if x < 0 or y < 0 or x >= cells or y >= image.get_height():
				continue
			image.set_pixel(x, y, colour)
