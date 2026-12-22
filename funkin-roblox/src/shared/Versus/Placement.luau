--!strict
-- Where each multiplayer pick stands on each background (made by tools/versus_placement:
-- every character was drawn alone and the drawn pixels measured, so empty frame space does not count).
--
-- REF[stage][slot]: the box the background's own character for that side covers (l, t, r, b) and its
-- camera point (fx, fy); unit: how big a Boyfriend-sized character is there (pixel school: 0.85).
-- BOX[character][slot]: the drawn box at scale 1, relative to the character's corner (x, y).

local Placement = {}

Placement.REF = {
	auditorHell = {
		unit = 1.000,
		boy = { l = 1988.0, t = 936.0, r = 2394.0, b = 1328.0, fx = 2059.0, fy = 844.0 }, -- bftricky
		dad = { l = 792.0, t = 354.0, r = 1564.0, b = 1156.0, fx = 1450.0, fy = 716.5 }, -- exTricky
	},
	dpz_kapiArcade = {
		unit = 1.000,
		boy = { l = 751.0, t = 464.0, r = 1157.0, b = 858.0, fx = 829.0, fy = 553.1 }, -- dpz_kapi_boy
		dad = { l = -85.0, t = 334.0, r = 501.0, b = 892.0, fx = 490.0, fy = 500.0 }, -- dpz_kapi
	},
	dpz_kapiArcadeClosed = {
		unit = 1.000,
		boy = { l = 751.0, t = 464.0, r = 1157.0, b = 858.0, fx = 829.0, fy = 553.1 }, -- dpz_kapi_boy
		dad = { l = -85.0, t = 334.0, r = 501.0, b = 892.0, fx = 490.0, fy = 500.0 }, -- dpz_kapi-angry
	},
	dpz_kapiArcadeNew = {
		unit = 1.000,
		boy = { l = 751.0, t = 484.0, r = 1157.0, b = 878.0, fx = 829.0, fy = 573.1 }, -- boy
		dad = { l = -73.0, t = 316.0, r = 493.0, b = 904.0, fx = 490.0, fy = 500.0 }, -- dpz_kapi-new
	},
	dpz_kapiArcadeSunset = {
		unit = 1.000,
		boy = { l = 742.0, t = 398.0, r = 1176.0, b = 858.0, fx = 830.0, fy = 521.9 }, -- dpz_kapi_pico
		dad = { l = -85.0, t = 334.0, r = 501.0, b = 892.0, fx = 490.0, fy = 500.0 }, -- dpz_kapi-angry
	},
	limoRide = {
		unit = 1.000,
		boy = { l = 1018.0, t = 196.0, r = 1426.0, b = 590.0, fx = 917.5, fy = 296.0 }, -- boy-car
		dad = { l = -7.0, t = 36.0, r = 463.0, b = 850.0, fx = 479.5, fy = 374.3 }, -- mom-car
	},
	limoRideHarder = {
		unit = 1.000,
		boy = { l = 1018.0, t = 196.0, r = 1426.0, b = 590.0, fx = 917.5, fy = 296.0 }, -- boy-car
		dad = { l = -7.0, t = 36.0, r = 463.0, b = 850.0, fx = 479.5, fy = 374.3 }, -- mom-car
	},
	mainStage = {
		unit = 1.000,
		boy = { l = 790.0, t = 489.0, r = 1196.0, b = 883.0, fx = 888.5, fy = 578.1 }, -- boy
		dad = { l = 125.0, t = 119.0, r = 549.0, b = 887.0, fx = 509.0, fy = 373.3 }, -- dad
	},
	mainStageHarder = {
		unit = 1.000,
		boy = { l = 770.0, t = 443.0, r = 1204.0, b = 903.0, fx = 807.5, fy = 526.9 }, -- pico-playable
		dad = { l = -170.0, t = 119.0, r = 254.0, b = 887.0, fx = 334.0, fy = 373.3 }, -- dad
	},
	mallXmas = {
		unit = 1.000,
		boy = { l = 977.0, t = 474.0, r = 1383.0, b = 870.0, fx = 877.5, fy = 463.0 }, -- boy-christmas
		dad = { l = -396.0, t = 106.0, r = 492.0, b = 882.0, fx = 192.0, fy = 391.1 }, -- parents-christmas
	},
	mallXmasHarder = {
		unit = 1.000,
		boy = { l = 965.0, t = 410.0, r = 1399.0, b = 870.0, fx = 967.5, fy = 432.3 }, -- pico-christmas
		dad = { l = -396.0, t = 106.0, r = 492.0, b = 882.0, fx = 192.0, fy = 391.1 }, -- parents-christmas
	},
	nevada = {
		unit = 1.000,
		boy = { l = 2078.0, t = 836.0, r = 2484.0, b = 1228.0, fx = 2099.0, fy = 944.0 }, -- bftricky
		dad = { l = 988.0, t = 582.0, r = 1596.0, b = 1198.0, fx = 1530.0, fy = 782.0 }, -- trickyMask
	},
	nevadaM = {
		unit = 1.000,
		boy = { l = 2128.0, t = 876.0, r = 2534.0, b = 1268.0, fx = 2149.0, fy = 984.0 }, -- bftricky
		dad = { l = 1031.0, t = 606.0, r = 1651.0, b = 1254.0, fx = 1490.0, fy = 812.5 }, -- tricky
	},
	nevadaSpook = {
		unit = 1.000,
		boy = { l = 2060.0, t = 848.0, r = 2466.0, b = 1240.0, fx = 2010.0, fy = 674.0 }, -- bfhell
		dad = { l = -345.0, t = -837.0, r = 1343.0, b = 603.0, fx = 1350.0, fy = 353.0 }, -- trickyH
	},
	phillyStreets = {
		unit = 1.000,
		boy = { l = 1943.0, t = 766.0, r = 2377.0, b = 1226.0, fx = 1801.0, fy = 889.9 }, -- pico-playable
		dad = { l = 641.0, t = 722.0, r = 1017.0, b = 1194.0, fx = 1420.0, fy = 876.8 }, -- darnell
	},
	phillyStreetsHarder = {
		unit = 1.000,
		boy = { l = 1952.0, t = 832.0, r = 2358.0, b = 1226.0, fx = 1800.0, fy = 921.1 }, -- boy
		dad = { l = 641.0, t = 722.0, r = 1017.0, b = 1194.0, fx = 1420.0, fy = 876.8 }, -- darnell
	},
	phillyTrain = {
		unit = 1.000,
		boy = { l = 821.0, t = 489.0, r = 1227.0, b = 883.0, fx = 819.5, fy = 578.1 }, -- boy
		dad = { l = 234.0, t = 423.0, r = 668.0, b = 883.0, fx = 668.0, fy = 542.9 }, -- pico
	},
	phillyTrainHarder = {
		unit = 1.000,
		boy = { l = 813.0, t = 423.0, r = 1247.0, b = 883.0, fx = 820.5, fy = 546.9 }, -- pico-playable
		dad = { l = 234.0, t = 423.0, r = 668.0, b = 883.0, fx = 668.0, fy = 542.9 }, -- pico
	},
	school = {
		unit = 0.858,
		boy = { l = 958.0, t = 561.0, r = 1314.0, b = 899.0, fx = 968.0, fy = 587.0 }, -- boy-pixel
		dad = { l = 94.0, t = 179.0, r = 494.0, b = 865.0, fx = 466.0, fy = 471.0 }, -- senpai
	},
	schoolEvil = {
		unit = 0.858,
		boy = { l = 958.0, t = 561.0, r = 1314.0, b = 899.0, fx = 968.0, fy = 587.0 }, -- boy-pixel
		dad = { l = 79.0, t = 226.0, r = 367.0, b = 850.0, fx = 440.0, fy = 534.0 }, -- spirit
	},
	schoolEvilHarder = {
		unit = 0.858,
		boy = { l = 958.0, t = 561.0, r = 1314.0, b = 899.0, fx = 968.0, fy = 587.0 }, -- boy-pixel
		dad = { l = 79.0, t = 226.0, r = 367.0, b = 850.0, fx = 440.0, fy = 534.0 }, -- spirit
	},
	schoolHarder = {
		unit = 0.858,
		boy = { l = 1015.0, t = 467.0, r = 1365.0, b = 871.0, fx = 998.0, fy = 551.0 }, -- pico-pixel
		dad = { l = 94.0, t = 179.0, r = 494.0, b = 865.0, fx = 466.0, fy = 471.0 }, -- senpai
	},
	spookyMansion = {
		unit = 1.000,
		boy = { l = 790.0, t = 489.0, r = 1196.0, b = 883.0, fx = 888.5, fy = 578.1 }, -- boy
		dad = { l = 186.0, t = 316.0, r = 566.0, b = 864.0, fx = 532.0, fy = 490.5 }, -- spooky
	},
	spookyMansionHarder = {
		unit = 1.000,
		boy = { l = 1042.0, t = 394.0, r = 1476.0, b = 854.0, fx = 1150.0, fy = 531.7 }, -- pico-dark
		dad = { l = 186.0, t = 316.0, r = 566.0, b = 864.0, fx = 532.0, fy = 490.5 }, -- spooky-dark
	},
	strangeAlley = {
		unit = 1.000,
		boy = { l = 921.0, t = 524.0, r = 1327.0, b = 918.0, fx = 1019.0, fy = 633.1 }, -- boy
		dad = { l = 336.0, t = 286.0, r = 632.0, b = 926.0, fx = 585.0, fy = 502.9 }, -- garcello
	},
	strangeAlleyHarder = {
		unit = 1.000,
		boy = { l = 822.0, t = 458.0, r = 1256.0, b = 918.0, fx = 930.0, fy = 601.9 }, -- pico-playable
		dad = { l = 81.0, t = 301.0, r = 377.0, b = 941.0, fx = 385.0, fy = 547.9 }, -- garcello
	},
	strangeAlleyHarderRain = {
		unit = 1.000,
		boy = { l = 822.0, t = 458.0, r = 1256.0, b = 918.0, fx = 930.0, fy = 601.9 }, -- pico-playable
		dad = { l = 77.0, t = 300.0, r = 373.0, b = 940.0, fx = 382.8, fy = 547.2 }, -- garcellotired
	},
	strangeAlleyHarderStorming = {
		unit = 1.000,
		boy = { l = 822.0, t = 458.0, r = 1256.0, b = 918.0, fx = 930.0, fy = 601.9 }, -- pico-playable
		dad = { l = 133.0, t = 300.0, r = 467.0, b = 942.0, fx = 437.8, fy = 497.2 }, -- garcellodead
	},
	strangeAlleyHarderSunset = {
		unit = 1.000,
		boy = { l = 822.0, t = 458.0, r = 1256.0, b = 918.0, fx = 930.0, fy = 601.9 }, -- pico-playable
		dad = { l = 133.0, t = 302.0, r = 465.0, b = 942.0, fx = 437.8, fy = 497.2 }, -- garcelloghosty
	},
	strangeAlleyMorning = {
		unit = 1.000,
		boy = { l = 760.0, t = 455.0, r = 1166.0, b = 849.0, fx = 858.5, fy = 564.1 }, -- boy
		dad = { l = 159.0, t = 208.0, r = 491.0, b = 848.0, fx = 463.8, fy = 403.2 }, -- garcelloghosty
	},
	strangeAlleySmokey = {
		unit = 1.000,
		boy = { l = 921.0, t = 524.0, r = 1327.0, b = 918.0, fx = 1019.0, fy = 633.1 }, -- boy
		dad = { l = 283.0, t = 290.0, r = 617.0, b = 932.0, fx = 587.8, fy = 487.2 }, -- garcellodead
	},
	sunky = {
		unit = 1.000,
		boy = { l = 1366.0, t = -262.0, r = 1650.0, b = 54.0, fx = 1500.0, fy = -184.0 }, -- bfsunky
		dad = { l = 709.0, t = -304.0, r = 1053.0, b = 52.0, fx = 1050.0, fy = -180.0 }, -- sunky1
	},
	tankmanBattlefield = {
		unit = 1.000,
		boy = { l = 891.0, t = 489.0, r = 1297.0, b = 883.0, fx = 869.5, fy = 578.1 }, -- boy
		dad = { l = 18.0, t = 343.0, r = 444.0, b = 887.0, fx = 480.5, fy = 559.4 }, -- tankman
	},
	tankmanBattlefieldHarder = {
		unit = 1.000,
		boy = { l = 1133.0, t = 423.0, r = 1567.0, b = 883.0, fx = 1120.5, fy = 546.9 }, -- pico-playable
		dad = { l = 18.0, t = 343.0, r = 444.0, b = 887.0, fx = 480.5, fy = 559.4 }, -- tankman
	},
	theShift = {
		unit = 1.000,
		boy = { l = 937.0, t = 506.0, r = 1343.0, b = 900.0, fx = 1035.5, fy = 595.1 }, -- boy
		dad = { l = 146.0, t = 324.0, r = 508.0, b = 898.0, fx = 485.0, fy = 554.1 }, -- skyanxious
	},
	theShiftDark = {
		unit = 1.000,
		boy = { l = 937.0, t = 506.0, r = 1343.0, b = 900.0, fx = 1035.5, fy = 595.1 }, -- boy
		dad = { l = 146.0, t = 324.0, r = 508.0, b = 898.0, fx = 485.0, fy = 554.1 }, -- skyanxious
	},
	theShiftHarder = {
		unit = 1.000,
		boy = { l = 929.0, t = 440.0, r = 1363.0, b = 900.0, fx = 1036.5, fy = 563.9 }, -- pico-playable
		dad = { l = 133.0, t = 330.0, r = 495.0, b = 904.0, fx = 472.0, fy = 560.1 }, -- sky
	},
	theShiftScenecore = {
		unit = 1.000,
		boy = { l = 782.0, t = 423.0, r = 1216.0, b = 883.0, fx = 889.5, fy = 596.9 }, -- pico-playable
		dad = { l = 57.0, t = 249.0, r = 547.0, b = 877.0, fx = 485.0, fy = 510.1 }, -- scenecoresky
	},
	whittyAlley = {
		unit = 1.000,
		boy = { l = 1006.0, t = 464.0, r = 1412.0, b = 858.0, fx = 1054.0, fy = 553.1 }, -- boy
		dad = { l = 238.0, t = 92.0, r = 650.0, b = 856.0, fx = 580.0, fy = 346.8 }, -- whitty
	},
	woods = {
		unit = 1.000,
		boy = { l = 1193.0, t = -99.0, r = 1409.0, b = 219.0, fx = 1300.0, fy = -150.0 }, -- pump
		dad = { l = 290.0, t = -156.0, r = 576.0, b = 252.0, fx = 675.0, fy = -66.5 }, -- stranger
	},
}

Placement.BOX = {
	["boy"] = {
		boy = { l = 32.07, t = 103.43, r = 438.07, b = 497.43 },
		dad = { l = 92.85, t = 103.43, r = 498.85, b = 497.43 },
	},
	["pico-playable"] = {
		boy = { l = 153.25, t = 79.56, r = 587.25, b = 539.56 },
		dad = { l = 210.65, t = 79.56, r = 644.65, b = 539.56 },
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
		boy = { l = 42.55, t = 166.06, r = 468.55, b = 772.06 },
		dad = { l = 47.00, t = 166.06, r = 473.00, b = 772.06 },
	},
	["senpai"] = {
		boy = { l = 30.67, t = 32.83, r = 97.33, b = 147.17 },
		dad = { l = 26.67, t = 32.83, r = 93.33, b = 147.17 },
	},
	["spirit"] = {
		boy = { l = 70.00, t = 51.00, r = 118.00, b = 155.00 },
		dad = { l = 72.00, t = 51.00, r = 120.00, b = 155.00 },
	},
	["tankman"] = {
		boy = { l = 112.41, t = 40.26, r = 538.41, b = 584.26 },
		dad = { l = 102.15, t = 40.26, r = 528.15, b = 584.26 },
	},
	["darnell"] = {
		boy = { l = 326.44, t = 117.84, r = 702.44, b = 589.84 },
		dad = { l = 72.48, t = 117.84, r = 448.48, b = 589.84 },
	},
	["whitty"] = {
		boy = { l = 129.96, t = 108.05, r = 541.96, b = 872.05 },
		dad = { l = 57.02, t = 108.05, r = 469.02, b = 872.05 },
	},
	["dpz_kapi"] = {
		boy = { l = 136.50, t = 374.50, r = 722.50, b = 932.50 },
		dad = { l = -147.50, t = 374.50, r = 438.50, b = 932.50 },
	},
	["sky"] = {
		boy = { l = 175.51, t = 82.33, r = 537.51, b = 656.33 },
		dad = { l = 161.14, t = 82.33, r = 523.14, b = 656.33 },
	},
	["boy-pixel"] = {
		boy = { l = 1.50, t = 16.50, r = 60.83, b = 72.83 },
		dad = { l = 11.83, t = 16.50, r = 71.17, b = 72.83 },
	},
	["boy-christmas"] = {
		boy = { l = 5.00, t = 19.50, r = 411.00, b = 415.50 },
		dad = { l = 8.00, t = 19.50, r = 414.00, b = 415.50 },
	},
	["boy-car"] = {
		boy = { l = 32.84, t = 71.36, r = 440.84, b = 465.36 },
		dad = { l = 91.44, t = 71.36, r = 499.44, b = 465.36 },
	},
	["pico"] = {
		boy = { l = 111.25, t = 79.56, r = 545.25, b = 539.56 },
		dad = { l = 168.65, t = 79.56, r = 602.65, b = 539.56 },
	},
	["pico-christmas"] = {
		boy = { l = 276.10, t = 311.98, r = 710.10, b = 771.98 },
		dad = { l = 438.90, t = 311.98, r = 872.90, b = 771.98 },
	},
	["pico-pixel"] = {
		boy = { l = 40.00, t = 12.83, r = 98.33, b = 80.17 },
		dad = { l = 67.67, t = 12.83, r = 126.00, b = 80.17 },
	},
	["mom-car"] = {
		boy = { l = 205.74, t = 2.64, r = 675.74, b = 816.64 },
		dad = { l = 2.14, t = 2.64, r = 472.14, b = 816.64 },
	},
	["parents-christmas"] = {
		boy = { l = 41.68, t = 35.04, r = 929.68, b = 811.04 },
		dad = { l = 49.42, t = 35.04, r = 937.42, b = 811.04 },
	},
	["monster-christmas"] = {
		boy = { l = 42.55, t = 133.15, r = 468.55, b = 771.15 },
		dad = { l = 47.00, t = 133.15, r = 473.00, b = 771.15 },
	},
	["senpai-angry"] = {
		boy = { l = 30.83, t = 34.67, r = 97.17, b = 147.00 },
		dad = { l = 27.50, t = 34.67, r = 93.83, b = 147.00 },
	},
	["whitty-ballistic"] = {
		boy = { l = 327.14, t = 168.90, r = 927.14, b = 910.90 },
		dad = { l = 130.01, t = 168.90, r = 730.01, b = 910.90 },
	},
	["pico-whitty"] = {
		boy = { l = 153.25, t = 79.56, r = 587.25, b = 539.56 },
		dad = { l = 210.65, t = 79.56, r = 644.65, b = 539.56 },
	},
	["dpz_kapi-angry"] = {
		boy = { l = 136.50, t = 374.50, r = 722.50, b = 932.50 },
		dad = { l = -147.50, t = 374.50, r = 438.50, b = 932.50 },
	},
	["dpz_kapi-new"] = {
		boy = { l = 144.50, t = 356.50, r = 710.50, b = 944.50 },
		dad = { l = -135.50, t = 356.50, r = 430.50, b = 944.50 },
	},
	["dpz_kapi_gnw"] = {
		boy = { l = 99.00, t = 248.00, r = 419.00, b = 608.00 },
		dad = { l = 75.00, t = 248.00, r = 395.00, b = 608.00 },
	},
	["skyanxious"] = {
		boy = { l = 175.51, t = 92.38, r = 537.51, b = 666.38 },
		dad = { l = 161.14, t = 92.38, r = 523.14, b = 666.38 },
	},
	["skymanifest"] = {
		boy = { l = 149.68, t = 222.62, r = 691.68, b = 660.62 },
		dad = { l = 623.75, t = 222.62, r = 1165.75, b = 660.62 },
	},
	["scenecoresky"] = {
		boy = { l = 139.69, t = 53.26, r = 629.69, b = 681.26 },
		dad = { l = 73.33, t = 53.26, r = 563.33, b = 681.26 },
	},
	["skymanifest-wet"] = {
		boy = { l = 149.68, t = 222.62, r = 691.68, b = 660.62 },
		dad = { l = 623.75, t = 222.62, r = 1165.75, b = 660.62 },
	},
	["tankman-bloody"] = {
		boy = { l = 112.41, t = 40.26, r = 538.41, b = 584.26 },
		dad = { l = 102.15, t = 40.26, r = 528.15, b = 584.26 },
	},
	["boy-whitty"] = {
		boy = { l = 32.07, t = 103.43, r = 438.07, b = 497.43 },
		dad = { l = 92.85, t = 103.43, r = 498.85, b = 497.43 },
	},
	["dpz_kapi_boy"] = {
		boy = { l = 32.07, t = 103.43, r = 438.07, b = 497.43 },
		dad = { l = 92.85, t = 103.43, r = 498.85, b = 497.43 },
	},
	["dpz_kapi_pico"] = {
		boy = { l = 153.25, t = 79.56, r = 587.25, b = 539.56 },
		dad = { l = 210.65, t = 79.56, r = 644.65, b = 539.56 },
	},
	["BFrerunEXE"] = {
		boy = { l = 140.45, t = 227.18, r = 522.27, b = 669.00 },
		dad = { l = 147.73, t = 227.18, r = 529.55, b = 669.00 },
	},
	["sunky1"] = {
		boy = { l = 487.00, t = 266.50, r = 831.00, b = 622.50 },
		dad = { l = 449.00, t = 266.50, r = 793.00, b = 622.50 },
	},
	["bfsunky"] = {
		boy = { l = 725.50, t = 365.50, r = 1009.50, b = 681.50 },
		dad = { l = 910.50, t = 365.50, r = 1194.50, b = 681.50 },
	},
	["stranger"] = {
		boy = { l = 186.00, t = 273.50, r = 472.00, b = 681.50 },
		dad = { l = 204.00, t = 273.50, r = 490.00, b = 681.50 },
	},
	["pump"] = {
		boy = { l = 179.00, t = 263.00, r = 395.00, b = 581.00 },
		dad = { l = 177.00, t = 263.00, r = 393.00, b = 581.00 },
	},
	["ct"] = {
		boy = { l = 588.00, t = -183.32, r = 1086.82, b = 227.26 },
		dad = { l = 729.18, t = -183.32, r = 1228.00, b = 227.26 },
	},
	["sonicexePerspective"] = {
		boy = { l = 26.31, t = 8.42, r = 287.85, b = 419.19 },
		dad = { l = 20.15, t = 8.42, r = 281.69, b = 419.19 },
	},
	["piracy-sonic"] = {
		boy = { l = -98.00, t = 134.00, r = 370.00, b = 798.00 },
		dad = { l = -121.00, t = 134.00, r = 347.00, b = 798.00 },
	},
	["danger"] = {
		boy = { l = 248.50, t = 358.00, r = 1254.50, b = 1210.00 },
		dad = { l = 354.50, t = 358.00, r = 1360.50, b = 1210.00 },
	},
	["markiplier"] = {
		boy = { l = 0.00, t = 0.00, r = 644.00, b = 536.00 },
		dad = { l = 0.00, t = 0.00, r = 644.00, b = 536.00 },
	},
	["nes"] = {
		boy = { l = 26.00, t = 12.00, r = 49.00, b = 45.00 },
		dad = { l = 41.00, t = 12.00, r = 64.00, b = 45.00 },
	},
	["neseggman"] = {
		boy = { l = 18.75, t = 8.75, r = 112.25, b = 83.25 },
		dad = { l = 18.75, t = 8.75, r = 112.25, b = 83.25 },
	},
	["diablo"] = {
		boy = { l = 239.44, t = 207.22, r = 670.56, b = 922.78 },
		dad = { l = 254.44, t = 207.22, r = 685.56, b = 922.78 },
	},
	["sunshinesonic"] = {
		boy = { l = 17.50, t = 9.50, r = 41.50, b = 39.50 },
		dad = { l = 48.50, t = 9.50, r = 72.50, b = 39.50 },
	},
	["sunshinetails"] = {
		boy = { l = 26.50, t = 19.00, r = 52.50, b = 43.00 },
		dad = { l = 19.50, t = 19.00, r = 45.50, b = 43.00 },
	},
	["sunshineeggman"] = {
		boy = { l = 16.50, t = 8.50, r = 42.50, b = 42.50 },
		dad = { l = 18.50, t = 8.50, r = 44.50, b = 42.50 },
	},
	["zalgosonic"] = {
		boy = { l = 33.50, t = 19.00, r = 53.50, b = 51.00 },
		dad = { l = 36.50, t = 19.00, r = 56.50, b = 51.00 },
	},
	["zalgotails"] = {
		boy = { l = 66.50, t = 108.00, r = 90.50, b = 132.00 },
		dad = { l = 69.50, t = 108.00, r = 93.50, b = 132.00 },
	},
	["fakerzalgotails"] = {
		boy = { l = 18.00, t = 18.00, r = 40.00, b = 42.00 },
		dad = { l = 18.00, t = 18.00, r = 40.00, b = 42.00 },
	},
	["beastzalgosonic"] = {
		boy = { l = 47.50, t = 32.50, r = 95.50, b = 94.50 },
		dad = { l = 46.50, t = 32.50, r = 94.50, b = 94.50 },
	},
	["beastzalgotails"] = {
		boy = { l = 86.00, t = 60.50, r = 170.00, b = 112.50 },
		dad = { l = 60.00, t = 60.50, r = 144.00, b = 112.50 },
	},
	["bfexe"] = {
		boy = { l = 12.00, t = 21.50, r = 362.00, b = 407.50 },
		dad = { l = 44.00, t = 21.50, r = 394.00, b = 407.50 },
	},
	["boy-sh"] = {
		boy = { l = 478.34, t = 148.21, r = 845.71, b = 659.79 },
		dad = { l = 445.34, t = 148.21, r = 812.71, b = 659.79 },
	},
	["ct-crazy"] = {
		boy = { l = 207.00, t = 181.00, r = 693.67, b = 545.00 },
		dad = { l = 199.00, t = 181.00, r = 685.67, b = 545.00 },
	},
	["sonic-rerun"] = {
		boy = { l = 329.18, t = 130.45, r = 772.82, b = 719.55 },
		dad = { l = 305.18, t = 130.45, r = 748.82, b = 719.55 },
	},
	["diabloreverse"] = {
		boy = { l = 254.44, t = 207.22, r = 685.56, b = 922.78 },
		dad = { l = 239.44, t = 207.22, r = 670.56, b = 922.78 },
	},
	["sunky2"] = {
		boy = { l = 494.00, t = 276.50, r = 894.00, b = 628.50 },
		dad = { l = 396.00, t = 276.50, r = 796.00, b = 628.50 },
	},
	["sunshineExe"] = {
		boy = { l = 13.25, t = 2.50, r = 199.50, b = 338.75 },
		dad = { l = 8.25, t = 2.50, r = 194.50, b = 338.75 },
	},
	["beastzalgosonic2"] = {
		boy = { l = -8.50, t = 97.00, r = 255.50, b = 347.00 },
		dad = { l = -1.50, t = 97.00, r = 262.50, b = 347.00 },
	},
	["garcello"] = {
		boy = { l = 540.00, t = 32.47, r = 962.86, b = 946.76 },
		dad = { l = 37.14, t = 32.47, r = 460.00, b = 946.76 },
	},
	["garcellotired"] = {
		boy = { l = 537.75, t = 31.82, r = 960.61, b = 946.10 },
		dad = { l = 34.90, t = 31.82, r = 457.75, b = 946.10 },
	},
	["garcelloghosty"] = {
		boy = { l = 333.75, t = 125.25, r = 665.75, b = 765.25 },
		dad = { l = 129.75, t = 125.25, r = 461.75, b = 765.25 },
	},
	["tricky"] = {
		boy = { l = 31.50, t = 111.50, r = 651.50, b = 759.50 },
		dad = { l = 13.50, t = 111.50, r = 633.50, b = 759.50 },
	},
	["trickyMask"] = {
		boy = { l = 17.50, t = 157.50, r = 625.50, b = 773.50 },
		dad = { l = 0.50, t = 157.50, r = 608.50, b = 773.50 },
	},
	["trickyH"] = {
		boy = { l = -268.50, t = 637.00, r = 1419.50, b = 2077.00 },
		dad = { l = -120.50, t = 637.00, r = 1567.50, b = 2077.00 },
	},
	["exTricky"] = {
		boy = { l = 95.00, t = 21.00, r = 867.00, b = 823.00 },
		dad = { l = 151.00, t = 21.00, r = 923.00, b = 823.00 },
	},
	["bftricky"] = {
		boy = { l = 17.00, t = 34.00, r = 423.00, b = 426.00 },
		dad = { l = 20.00, t = 34.00, r = 426.00, b = 426.00 },
	},
	["bfhell"] = {
		boy = { l = 5.00, t = 20.00, r = 411.00, b = 412.00 },
		dad = { l = 8.00, t = 20.00, r = 414.00, b = 412.00 },
	},
}

return Placement
