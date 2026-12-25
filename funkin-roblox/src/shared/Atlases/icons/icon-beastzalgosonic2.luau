-- Made for this port from beastzalgosonic2's own idle frame (the mod has no health icon for it), cut into 150x150 frames.
-- x, y, w, h: where the frame is on its page (page pixels)
-- ox, oy, ow, oh: where it sits inside its full frame box, and its size (game pixels)
-- fw, fh: the full frame box size (game pixels)
return {
	source = "images/icons/icon-beastzalgosonic2",
	scale = 1.0,
	pages = {
		{ key = "icons_icon-beastzalgosonic2_1", w = 302, h = 150 },
	},
	frames = {
		{ name = "0", page = 1, x = 0, y = 0, w = 150, h = 150, ox = 0, oy = 0, ow = 150, oh = 150, fw = 150, fh = 150 },
		{ name = "1", page = 1, x = 152, y = 0, w = 150, h = 150, ox = 0, oy = 0, ow = 150, oh = 150, fw = 150, fh = 150 },
	},
}
