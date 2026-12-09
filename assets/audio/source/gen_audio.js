// Generates the placeholder UI cue and ambience WAVs shipped in assets/audio/.
// Node is the only generator on this machine (the `python` shim is a Store stub).
// Every file is 16-bit PCM mono at 22 050 Hz. Run from the project root:
//   node assets/audio/source/gen_audio.js
// The output is project-generated, so the licence is CC0-1.0 (see ../CREDITS.md).
"use strict";

const fs = require("fs");
const path = require("path");

const RATE = 22050;
const OUT = path.join(__dirname, "..");

/** @param {number} seconds */
function frames(seconds) {
	return Math.round(seconds * RATE);
}

function silence(seconds) {
	return new Float32Array(frames(seconds));
}

function envelope(t, attack, decay) {
	if (t < attack) return t / attack;
	const d = Math.max(0, 1 - (t - attack) / decay);
	return d * d;
}

/** One sine burst with an attack/decay envelope. */
function tone(seconds, hz, amp, attack = 0.004) {
	const n = frames(seconds);
	const out = new Float32Array(n);
	for (let i = 0; i < n; i++) {
		const t = i / RATE;
		out[i] = Math.sin(2 * Math.PI * hz * t) * amp * envelope(t, attack, seconds - attack);
	}
	return out;
}

function mix(target, source, offsetSeconds = 0, gain = 1) {
	const start = frames(offsetSeconds);
	for (let i = 0; i < source.length && start + i < target.length; i++) {
		target[start + i] += source[i] * gain;
	}
	return target;
}

function writeWav(relativePath, samples) {
	const file = path.join(OUT, relativePath);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	const data = Buffer.alloc(samples.length * 2);
	let peak = 0;
	for (let i = 0; i < samples.length; i++) peak = Math.max(peak, Math.abs(samples[i]));
	const normalise = peak > 0.98 ? 0.98 / peak : 1;
	for (let i = 0; i < samples.length; i++) {
		const value = Math.max(-1, Math.min(1, samples[i] * normalise));
		data.writeInt16LE(Math.round(value * 32767), i * 2);
	}
	const header = Buffer.alloc(44);
	header.write("RIFF", 0, "ascii");
	header.writeUInt32LE(36 + data.length, 4);
	header.write("WAVE", 8, "ascii");
	header.write("fmt ", 12, "ascii");
	header.writeUInt32LE(16, 16);
	header.writeUInt16LE(1, 20); // PCM
	header.writeUInt16LE(1, 22); // mono
	header.writeUInt32LE(RATE, 24);
	header.writeUInt32LE(RATE * 2, 28);
	header.writeUInt16LE(2, 32);
	header.writeUInt16LE(16, 34);
	header.write("data", 36, "ascii");
	header.writeUInt32LE(data.length, 40);
	fs.writeFileSync(file, Buffer.concat([header, data]));
	console.log(`${relativePath}  ${(samples.length / RATE).toFixed(3)} s  ${(44 + data.length)} bytes`);
}

// --- UI cues ---------------------------------------------------------------

writeWav("ui/ui_click.wav", mix(silence(0.09), tone(0.05, 1180, 0.22)));
writeWav("ui/ui_hover.wav", mix(silence(0.05), tone(0.03, 1760, 0.07)));
writeWav(
	"ui/ui_confirm.wav",
	mix(mix(silence(0.20), tone(0.08, 660, 0.18)), tone(0.12, 990, 0.16), 0.08)
);
writeWav(
	"ui/ui_cancel.wav",
	mix(mix(silence(0.20), tone(0.08, 520, 0.16)), tone(0.12, 390, 0.14), 0.08)
);

// --- build cues ------------------------------------------------------------

const place = mix(silence(0.24), tone(0.18, 170, 0.28, 0.01));
for (let i = 0; i < place.length; i++) {
	if (i < frames(0.03)) place[i] += (Math.random() * 2 - 1) * 0.06 * (1 - i / frames(0.03));
}
writeWav("build/build_place.wav", place);
writeWav(
	"build/build_undo.wav",
	mix(mix(silence(0.18), tone(0.06, 900, 0.14)), tone(0.10, 600, 0.12), 0.06)
);

// --- ambience --------------------------------------------------------------

// Seam-free 8 s loop: every partial is an integer multiple of 1/8 Hz, and the
// amplitude breathes once per loop. A quiet city bed, not a hiss.
const LOOP = 8;
const ambience = new Float32Array(frames(LOOP));
const partials = [
	[41.25, 0.05],
	[55.0, 0.055],
	[82.5, 0.028],
	[110.0, 0.014],
	[165.0, 0.007],
];
for (let i = 0; i < ambience.length; i++) {
	const t = i / RATE;
	const breathe = 0.75 + 0.25 * Math.sin((2 * Math.PI * t) / LOOP);
	let value = 0;
	for (const [hz, amp] of partials) value += Math.sin(2 * Math.PI * hz * t) * amp;
	ambience[i] = value * breathe;
}
writeWav("ambience/ambience_city_day.wav", ambience);
