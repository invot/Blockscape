class_name MusicLibrary
extends RefCounted
## The background-music catalogue: every track in res://music/, sorted into three
## energy sets. Pure data, so the flyout and the tests read it without a player.
##
## The sets were measured, not guessed by title: median loudness, onset density,
## spectral centroid and beat strength per track (ffmpeg + numpy, 2026-12-08), then
## hand-checked. Moving a track between sets is a one-line edit in TRACKS.
##
## All tracks are by Kevin MacLeod (incompetech.com) under CC BY 4.0, which requires
## the ATTRIBUTION line to be shown in game; the Music tabs carry it.

const DIR := "res://music/"
const EXTENSION := ".mp3"

const CALM := &"calm"
const STEADY := &"steady"
const UPBEAT := &"upbeat"

## Display order of the sets, lowest energy first.
const ENERGIES: Array[StringName] = [CALM, STEADY, UPBEAT]

const ENERGY_LABELS := {
	CALM: "Calm",
	STEADY: "Steady",
	UPBEAT: "Upbeat",
}

const ENERGY_BLURBS := {
	CALM: "Quiet, ambient pieces for slow planning",
	STEADY: "Mid-tempo grooves that keep things moving",
	UPBEAT: "Driving, high-energy tracks for building fast",
}

## Title -> [energy, length in seconds]. The title is the file name without .mp3.
const TRACKS := {
	"Americana": [CALM, 202],
	"Decline": [CALM, 207],
	"Division": [CALM, 66],
	"Enchanted Valley": [CALM, 190],
	"Equatorial Complex": [CALM, 240],
	"Floating Cities": [CALM, 184],
	"Lost Frontier": [CALM, 265],
	"Minima": [CALM, 214],
	"On the Shore": [CALM, 101],
	"Unanswered Questions": [CALM, 166],
	"Hidden Agenda": [STEADY, 135],
	"Hiding Your Reality": [STEADY, 193],
	"March of the Spoons": [STEADY, 186],
	"Marty Gots a Plan": [STEADY, 168],
	"Phantom from Space": [STEADY, 156],
	"River of Io": [STEADY, 249],
	"Simplex": [STEADY, 183],
	"The Builder": [STEADY, 118],
	"Twisting": [STEADY, 318],
	"Wholesome": [STEADY, 364],
	"Breakdown": [UPBEAT, 204],
	"Crowd Hammer": [UPBEAT, 207],
	"Fearless First": [UPBEAT, 196],
	"Industrious Ferret": [UPBEAT, 217],
	"On My Way": [UPBEAT, 253],
	"Take a Chance": [UPBEAT, 37],
	"The Complex": [UPBEAT, 268],
	"Urban Gauntlet": [UPBEAT, 209],
}

const ATTRIBUTION := "Music: Kevin MacLeod (incompetech.com) · CC BY 4.0"


static func is_energy(energy: StringName) -> bool:
	return ENERGY_LABELS.has(energy)


static func has_track(title: String) -> bool:
	return TRACKS.has(title)


static func energy_label(energy: StringName) -> String:
	return String(ENERGY_LABELS.get(energy, String(energy).capitalize()))


static func energy_blurb(energy: StringName) -> String:
	return String(ENERGY_BLURBS.get(energy, ""))


## Every track in one set, alphabetical.
static func tracks_for(energy: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for title: String in TRACKS:
		if StringName(TRACKS[title][0]) == energy:
			out.append(title)
	out.sort()
	return out


static func energy_of(title: String) -> StringName:
	if not TRACKS.has(title):
		return &""
	return StringName(TRACKS[title][0])


static func length_of(title: String) -> int:
	if not TRACKS.has(title):
		return 0
	return int(TRACKS[title][1])


static func path_for(title: String) -> String:
	return DIR + title + EXTENSION


## "3:27"
static func format_length(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]
