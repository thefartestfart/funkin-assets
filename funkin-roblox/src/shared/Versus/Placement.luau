--!strict
-- Where each multiplayer pick stands on each background (made by tools/versus_placement:
-- every character was drawn alone and the drawn pixels measured, so empty frame space does not count).
--
-- REF[stage][slot]: the box the background's own character for that side covers (l, t, r, b) and its
-- camera point (fx, fy); unit: how big a Boyfriend-sized character is there (pixel school: 0.85).
-- BOX[character][slot]: the drawn box at scale 1, relative to the character's corner (x, y).

local Placement = {}

Placement.REF = {
	dpz_kapiArcade = {
		unit = 1.000,
		boy = { l = 751.0, t = 464.0, r = 1157.0, b = 858.0, fx = 829.0, fy = 553.1 }, -- dpz_kapi_boy
		dad = { l = -85.0, t = 334.0, r = 501.0, b = 894.0, fx = 490.0, fy = 500.0 }, -- dpz_kapi
	},
	limoRide = {
		unit = 1.000,
		boy = { l = 1018.0, t = 196.0, r = 1426.0, b = 590.0, fx = 917.5, fy = 296.0 }, -- boy-car
		dad = { l = -7.0, t = 36.0, r = 465.0, b = 850.0, fx = 479.5, fy = 374.3 }, -- mom-car
	},
	mainStage = {
		unit = 1.000,
		boy = { l = 790.0, t = 489.0, r = 1196.0, b = 883.0, fx = 888.5, fy = 578.1 }, -- boy
		dad = { l = 125.0, t = 119.0, r = 549.0, b = 887.0, fx = 509.0, fy = 373.3 }, -- dad
	},
	mallXmas = {
		unit = 1.000,
		boy = { l = 977.0, t = 474.0, r = 1383.0, b = 870.0, fx = 877.5, fy = 463.0 }, -- boy-christmas
		dad = { l = -396.0, t = 106.0, r = 492.0, b = 882.0, fx = 192.0, fy = 391.1 }, -- parents-christmas
	},
	phillyStreets = {
		unit = 1.000,
		boy = { l = 1943.0, t = 764.0, r = 2377.0, b = 1226.0, fx = 1801.0, fy = 889.9 }, -- pico-playable
		dad = { l = 641.0, t = 720.0, r = 1017.0, b = 1194.0, fx = 1420.0, fy = 876.8 }, -- darnell
	},
	phillyTrain = {
		unit = 1.000,
		boy = { l = 821.0, t = 489.0, r = 1227.0, b = 883.0, fx = 819.5, fy = 578.1 }, -- boy
		dad = { l = 234.0, t = 421.0, r = 668.0, b = 883.0, fx = 668.0, fy = 542.9 }, -- pico
	},
	school = {
		unit = 0.853,
		boy = { l = 950.0, t = 561.0, r = 1316.0, b = 897.0, fx = 968.0, fy = 587.0 }, -- boy-pixel
		dad = { l = 94.0, t = 179.0, r = 494.0, b = 867.0, fx = 466.0, fy = 471.0 }, -- senpai
	},
	schoolEvil = {
		unit = 0.853,
		boy = { l = 950.0, t = 561.0, r = 1316.0, b = 897.0, fx = 968.0, fy = 587.0 }, -- boy-pixel
		dad = { l = 77.0, t = 224.0, r = 369.0, b = 852.0, fx = 440.0, fy = 534.0 }, -- spirit
	},
	spookyMansion = {
		unit = 1.000,
		boy = { l = 790.0, t = 489.0, r = 1196.0, b = 883.0, fx = 888.5, fy = 578.1 }, -- boy
		dad = { l = 186.0, t = 316.0, r = 566.0, b = 864.0, fx = 532.0, fy = 490.5 }, -- spooky
	},
	tankmanBattlefield = {
		unit = 1.000,
		boy = { l = 891.0, t = 489.0, r = 1297.0, b = 883.0, fx = 869.5, fy = 578.1 }, -- boy
		dad = { l = 18.0, t = 341.0, r = 446.0, b = 897.0, fx = 480.5, fy = 559.4 }, -- tankman
	},
	theShift = {
		unit = 1.000,
		boy = { l = 937.0, t = 506.0, r = 1343.0, b = 900.0, fx = 1035.5, fy = 595.1 }, -- boy
		dad = { l = 146.0, t = 322.0, r = 508.0, b = 898.0, fx = 485.0, fy = 554.1 }, -- skyanxious
	},
	whittyAlley = {
		unit = 1.000,
		boy = { l = 1006.0, t = 464.0, r = 1412.0, b = 858.0, fx = 1054.0, fy = 553.1 }, -- boy
		dad = { l = 238.0, t = 92.0, r = 650.0, b = 856.0, fx = 580.0, fy = 346.8 }, -- whitty
	},
}

Placement.BOX = {
	["boy"] = {
		boy = { l = 32.07, t = 103.43, r = 438.07, b = 497.43 },
		dad = { l = 92.85, t = 103.43, r = 498.85, b = 497.43 },
	},
	["pico-playable"] = {
		boy = { l = 153.25, t = 77.56, r = 587.25, b = 539.56 },
		dad = { l = 210.65, t = 77.56, r = 644.65, b = 539.56 },
	},
	["girl"] = {
		boy = { l = -10.35, t = 43.27, r = 689.65, b = 677.27 },
		dad = { l = 35.15, t = 43.27, r = 735.15, b = 677.27 },
	},
	["dad"] = {
		boy = { l = 108.18, t = 72.23, r = 532.17, b = 840.23 },
		dad = { l = 60.61, t = 72.23, r = 484.61, b = 840.23 },
	},
	["spooky"] = {
		boy = { l = 61.50, t = 0.50, r = 441.50, b = 548.50 },
		dad = { l = 50.50, t = 0.50, r = 430.50, b = 548.50 },
	},
	["monster"] = {
		boy = { l = 42.55, t = 133.15, r = 468.55, b = 771.15 },
		dad = { l = 47.00, t = 133.15, r = 473.00, b = 771.15 },
	},
	["senpai"] = {
		boy = { l = 30.67, t = 32.83, r = 97.33, b = 147.50 },
		dad = { l = 26.67, t = 32.83, r = 93.33, b = 147.50 },
	},
	["spirit"] = {
		boy = { l = 69.67, t = 50.67, r = 118.33, b = 155.33 },
		dad = { l = 71.67, t = 50.67, r = 120.33, b = 155.33 },
	},
	["tankman"] = {
		boy = { l = 110.41, t = 38.26, r = 538.41, b = 594.26 },
		dad = { l = 102.15, t = 38.26, r = 530.15, b = 594.26 },
	},
	["darnell"] = {
		boy = { l = 326.44, t = 115.84, r = 702.44, b = 589.84 },
		dad = { l = 72.48, t = 115.84, r = 448.48, b = 589.84 },
	},
	["whitty"] = {
		boy = { l = 129.96, t = 108.05, r = 541.96, b = 872.05 },
		dad = { l = 57.02, t = 108.05, r = 469.02, b = 872.05 },
	},
	["dpz_kapi"] = {
		boy = { l = 136.50, t = 374.50, r = 722.50, b = 934.50 },
		dad = { l = -147.50, t = 374.50, r = 438.50, b = 934.50 },
	},
	["sky"] = {
		boy = { l = 175.51, t = 80.33, r = 537.51, b = 656.33 },
		dad = { l = 161.14, t = 80.33, r = 523.14, b = 656.33 },
	},
	["sonic"] = {
		boy = { l = 385.50, t = 330.00, r = 969.50, b = 952.00 },
		dad = { l = 426.50, t = 330.00, r = 1010.50, b = 952.00 },
	},
	["shadow"] = {
		boy = { l = 213.50, t = 334.00, r = 1053.50, b = 994.00 },
		dad = { l = 212.50, t = 334.00, r = 1052.50, b = 994.00 },
	},
}

return Placement
