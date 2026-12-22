extends RefCounted
## Records CanvasItem-style draw calls into one reusable mesh. Strokes get the
## same soft edges as CanvasItem's antialiased lines, so a baked shape replaces
## the calls it was recorded from. Drawing functions take a canvas or a recorder.
const FEATHER := 1.25
static var cache: Dictionary = {}
var points := PackedVector2Array()
var colors := PackedColorArray()

# The mesh for `key`, recorded by `paint` (which gets the recorder) on first use.
static func baked(key: Array, paint: Callable) -> ArrayMesh:
	var mesh: ArrayMesh = cache.get(key)
	if mesh == null:
		var recorder = new()
		paint.call(recorder)
		mesh = recorder.commit()
		cache[key] = mesh
	return mesh

func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func triangle(a: Vector2, b: Vector2, c: Vector2, ink: Color) -> void:
	points.append_array([a,b,c])
	colors.append_array([ink,ink,ink])

# Corners in order around the quad, each with its own colour.
func quad(corners: Array[Vector2], inks: Array[Color]) -> void:
	for i in [0,1,2,0,2,3]:
		points.append(corners[i])
		colors.append(inks[i])

func draw_line(from: Vector2, to: Vector2, ink: Color, width: float = 1.0, soft: bool = false) -> void:
	draw_polyline(PackedVector2Array([from,to]),ink,width,soft)

func draw_arc(center: Vector2, radius: float, start: float, end: float, count: int, ink: Color, width: float = 1.0, soft: bool = false) -> void:
	var path := PackedVector2Array()
	for i in range(count): path.append(center+Vector2.from_angle(lerpf(start,end,float(i)/(count-1)))*radius)
	if absf(absf(end-start)-TAU) < 0.0001: path[-1] = path[0]
	draw_polyline(path,ink,width,soft)

func draw_circle(center: Vector2, radius: float, ink: Color) -> void:
	for i in range(64): triangle(center,center+Vector2.from_angle(i*TAU/64)*radius,center+Vector2.from_angle((i+1)*TAU/64)*radius,ink)

func draw_rect(rect: Rect2, ink: Color) -> void:
	draw_colored_polygon(PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]),ink)

func draw_colored_polygon(outline: PackedVector2Array, ink: Color) -> void:
	var indices := Geometry2D.triangulate_polygon(outline)
	for i in range(0,indices.size(),3): triangle(outline[indices[i]],outline[indices[i+1]],outline[indices[i+2]],ink)

# A stroke as a solid band with a fading border, mitred at its corners.
func draw_polyline(path: PackedVector2Array, ink: Color, width: float = 1.0, soft: bool = false) -> void:
	var softness := minf(width*0.5,1.0) if soft else 0.0
	var feather := FEATHER*softness
	var half := (width-softness)*0.5
	var last := path.size()-1
	var closed := last > 2 and path[0].is_equal_approx(path[last])
	var offsets := PackedVector2Array()
	for i in range(last+1):
		var before := path[i-1].direction_to(path[i]) if i > 0 else (path[last-1].direction_to(path[0]) if closed else path[0].direction_to(path[1]))
		var after := path[i].direction_to(path[i+1]) if i < last else (path[0].direction_to(path[1]) if closed else before)
		var miter := (before.orthogonal()+after.orthogonal()).normalized()
		offsets.append(miter/maxf(miter.dot(after.orthogonal()),0.25))
	var clear := Color(ink,0)
	var rows: Array[float] = [-half-feather,-half,half,half+feather]
	var inks: Array[Color] = [clear,ink,ink,clear]
	for i in range(last):
		for row in range(3):
			if not soft and row != 1: continue
			quad([path[i]+offsets[i]*rows[row],path[i+1]+offsets[i+1]*rows[row],path[i+1]+offsets[i+1]*rows[row+1],path[i]+offsets[i]*rows[row+1]],
				[inks[row],inks[row],inks[row+1],inks[row+1]])
	if closed or not soft: return
	for end in [[0,path[1].direction_to(path[0])],[last,path[last-1].direction_to(path[last])]]:
		var tip: Vector2 = path[end[0]]
		var out: Vector2 = end[1]*feather
		var side: Vector2 = end[1].orthogonal()
		for row in range(3):
			quad([tip+side*rows[row],tip+side*rows[row]+out,tip+side*rows[row+1]+out,tip+side*rows[row+1]],[inks[row],clear,clear,inks[row+1]])
