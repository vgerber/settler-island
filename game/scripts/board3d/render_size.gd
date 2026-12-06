class_name RenderSize
## The pixel size a 3D SubViewport renders at for a control: its size times the window stretch (which includes the
## screen's device pixel ratio), so the picture is never upscaled. Shared by the game table and the welcome backdrop.

## Screens denser than this (phones at 3x) render at 2 pixels per point; the difference is hard to see and costs
## more than twice the fill rate.
const MAX_PIXEL_RATIO := 2.0
## Samples per pixel of both 3D renders: at 2 the hex rims, sea grid and chip digits still showed stair steps (the
## error against a supersampled reference drops by a third at 4); 4 is the most WebGL2 guarantees.
const MSAA := Viewport.MSAA_4X
## A side beyond what every GPU can allocate as a render target is clamped; the container scales it back up.
const MAX_SIDE := 8192


## `stretch` maps the control's units to window pixels; `pixel_ratio` is the screen's scale (devicePixelRatio on
## the web). A size below one pixel stays zero, so the caller can skip it.
static func physical(size: Vector2, stretch: Vector2, pixel_ratio: float) -> Vector2i:
	var cap := minf(1.0, MAX_PIXEL_RATIO / maxf(pixel_ratio, 1.0))
	return Vector2i((size * stretch * cap).round()).min(Vector2i.ONE * MAX_SIDE)


## The render size of `control` in the current window and screen.
static func of(control: Control) -> Vector2i:
	var stretch := (control.get_viewport().get_stretch_transform() * control.get_global_transform_with_canvas()).get_scale()
	return physical(control.size, stretch, DisplayServer.screen_get_scale())
