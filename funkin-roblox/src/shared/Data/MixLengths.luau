-- How long each one-file song audio (songs_<song>_Mix) really plays: its music's length, in seconds.
-- Some mixes run longer than the music because a vocals file had silence padded on the end;
-- Funkin ends a song when its music ends, so SongAudio stops these here.
-- Made from the separate music files the mixes were made from (tools/merge_song_audio.py).
return {
	["songs_black-sun_Mix"] = 164.8,
	["songs_execution_Mix"] = 121.58,
	["songs_fading_Mix"] = 43.2,
	["songs_faker_Mix"] = 129.393,
	["songs_headache_Mix-pico"] = 112.469,
	["songs_headache_Mix"] = 108.0,
	["songs_milk-og_Mix"] = 194.577,
	["songs_milk_Mix"] = 158.469,
	["songs_relax_Mix"] = 158.421,
	["songs_release_Mix-harder"] = 114.909,
	["songs_round-a-bout_Mix"] = 164.019,
	["songs_spike-trap_Mix"] = 177.081,
	["songs_sunshine_Mix"] = 183.429,
	["songs_third-party_Mix"] = 162.56,
}
