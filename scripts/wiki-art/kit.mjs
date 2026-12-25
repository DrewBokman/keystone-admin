// What every picture is made of: outlined text, the interface's icons, simple shapes, and things that move.
//
//	const art = new Drawing({ width: 1000, height: 148, seconds: 10, still: 4 });
//	art.add(art.text("Panel", { x: 20, y: 40, size: 28, font: "mono" }));
//	art.add(art.move(art.box(0, 0, 20, 20, { fill: color.Accent }), { y: [0, [1, 30, Open]] }));
//	writeFileSync("panel.svg", art.svg("Panel"));
//
// Everything repeats after `seconds`. People who asked for reduced motion see the moment `still`, and so does anything
// that can't animate an SVG.

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import * as fontkit from "fontkit";
import { read, times } from "./motion.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");
const PREVIEW_FONTS = join(ROOT, "Tests/Preview/fonts");

/** The colours of the default theme, read from the theme itself. */
export const color = Object.fromEntries(
	[...readFileSync(join(ROOT, "src/Themes/Graphite.luau"), "utf8").matchAll(/^\t{3}(\w+) = "(#[0-9A-F]{6})",$/gm)].map(
		([, name, hex]) => [name, hex],
	),
);
/** What is behind the selected row. */
color.Selected = mix(color.Base, color.Accent, 0.28);

/** A colour between two others. */
export function mix(from, to, part) {
	const channels = (hex) => [1, 3, 5].map((index) => parseInt(hex.slice(index, index + 2), 16));
	const [a, b] = [channels(from), channels(to)];
	return `#${a.map((value, i) => Math.round(value + (b[i] - value) * part).toString(16).padStart(2, "0")).join("")}`;
}

const n = (value, digits = 2) => String(Number(value.toFixed(digits)));
const paint = ({ fill = "none", stroke, width = 1, opacity, dash, cap }) =>
	` fill="${fill}"` +
	(stroke ? ` stroke="${stroke}" stroke-width="${width}"` : "") +
	(dash ? ` stroke-dasharray="${dash}"` : "") +
	(cap ? ` stroke-linecap="${cap}" stroke-linejoin="${cap}"` : "") +
	(opacity === undefined ? "" : ` opacity="${n(opacity)}"`);

// Text ----------------------------------------------------------------------------------------------------------

const FILES = { sans: "Figtree-Variable.ttf", mono: "RobotoMono-Variable.ttf" };
const opened = {};
function fontOf(name, weight) {
	opened[name] ??= fontkit.openSync(join(PREVIEW_FONTS, FILES[name]));
	return (opened[`${name}${weight}`] ??= opened[name].getVariation({ wght: weight }));
}
/** Units of the font are kept as whole numbers of this many to the size of the text. */
const EM = 1000;

/** How wide a text is. */
export function measure(text, { size, font = "sans", weight = 400 }) {
	const face = fontOf(font, weight);
	return (face.layout(text).advanceWidth * size) / face.unitsPerEm;
}

// Icons ---------------------------------------------------------------------------------------------------------

/** Drawn on a grid of 16 with the same numbers as in src/Client/Components/Icon.luau. l is a line, f filled, o an outline. */
const ICONS = {
	Search: "o1.5 1.5 10.5 10.5 5.25 l10.8 10.8 14 14",
	Close: "l3.75 3.75 12.25 12.25 l12.25 3.75 3.75 12.25",
	ChevronRight: "l6 3.75 10.25 8 l10.25 8 6 12.25",
	ChevronDown: "l3.75 6 8 10.25 l8 10.25 12.25 6",
	Check: "l3 8.5 6.5 12 l6.5 12 13 4.5",
	Info: "o1 1 14 14 7 f7.1 4.2 1.8 1.8 f7.25 7.25 1.5 4.5 .75",
	Warning: "l8 1.75 15 14 l15 14 1 14 l1 14 8 1.75 f7.25 5.75 1.5 4 .75 f7.1 10.6 1.8 1.8",
	Error: "o1 1 14 14 7 l5.75 5.75 10.25 10.25 l10.25 5.75 5.75 10.25",
	Alert: "o1 1 14 14 7 f7.25 4.25 1.5 4.75 .75 f7.1 10.25 1.8 1.8",
	Person: "f5 1.5 6 6 s2.5 11",
	People: "f2.25 2 5.5 5.5 s0 10 f10 3 4.5 4.5 s11 5",
	List: "f1.5 3.25 1.5 1.5 f5 3.25 9.5 1.5 f1.5 7.25 1.5 1.5 f5 7.25 9.5 1.5 f1.5 11.25 1.5 1.5 f5 11.25 9.5 1.5",
	Clock: "o1 1 14 14 7 l8 4.5 8 8 l8 8 10.5 9.5",
	Ban: "o1 1 14 14 7 l3.8 3.8 12.2 12.2",
	Key: "o1 4 8 8 4 l9 8 14.25 8 l14.25 8 14.25 11 l11.25 8 11.25 10.25",
	Server: "o1 2 14 5.5 2 f3.75 4 1.5 1.5 o1 8.5 14 5.5 2 f3.75 10.5 1.5 1.5",
	Prompt: "l2.5 4 6.5 8 l6.5 8 2.5 12 f8 11.5 6 1.5",
	Panel: "o1 2 14 12 3 f5.5 2.75 1.5 10.5 0",
	Gear:
		"o3.25 3.25 9.5 9.5 4.75 f6.75 6.75 2.5 2.5 " +
		[...Array(8).keys()]
			.map((turn) => {
				const [x, y] = [Math.cos((turn * Math.PI) / 4), Math.sin((turn * Math.PI) / 4)];
				return `l${n(8 + x * 5)} ${n(8 + y * 5)} ${n(8 + x * 6.5)} ${n(8 + y * 6.5)}`;
			})
			.join(" "),
	Plus: "f2.5 7.25 11 1.5 f7.25 2.5 1.5 11 .75",
	Lock: "o4.75 1.75 6.5 9 3.25 f3 7 10 7 1.75",
	Code: "l5 4 1.5 8 l1.5 8 5 12 l11 4 14.5 8 l14.5 8 11 12 l9 3.5 7 12.5",
	Stop: "o3.5 3.5 9 9 2",
	Play: "l4.5 3 12.5 8 l12.5 8 4.5 13 l4.5 13 4.5 3",
	Pause: "f4 3 2.5 10 1 f9.5 3 2.5 10 1",
	SkipBack: "l3.5 3.5 3.5 12.5 l12 3.5 6.5 8 l6.5 8 12 12.5",
	SkipForward: "l12.5 3.5 12.5 12.5 l4 3.5 9.5 8 l9.5 8 4 12.5",
	Flag: "l3.75 2 3.75 14 l3.75 2.75 13 2.75 l13 2.75 10.75 6 l10.75 6 13 9.25 l13 9.25 3.75 9.25",
	Eye: "l1.5 8 4.5 4.75 l4.5 4.75 8 3.75 l8 3.75 11.5 4.75 l11.5 4.75 14.5 8 l14.5 8 11.5 11.25 l11.5 11.25 8 12.25 l8 12.25 4.5 11.25 l4.5 11.25 1.5 8 f6 6 4 4",
	Replay: "o2 2.75 12 11.5 5.75 l6.75 6 10.25 8.5 l10.25 8.5 6.75 11 l6.75 11 6.75 6",
	Pin: "o5 1.5 6 6 2 l3.5 9.5 12.5 9.5 l5.5 7.5 3.5 9.5 l10.5 7.5 12.5 9.5 l8 9.5 8 14.5",
	Chat: "o1.5 2 13 9.5 3 l4.5 11.5 4.5 14.25 l4.5 14.25 7.75 11.5 f4.5 6 1.5 1.5 f7.25 6 1.5 1.5 f10 6 1.5 1.5",
	Bolt: "l9 1.5 3.5 9 l3.5 9 8 9 l8 9 7 14.5 l7 14.5 12.5 7 l12.5 7 8 7 l8 7 9 1.5",
	Shield:
		"l8 1.75 2.5 3.75 l2.5 3.75 2.5 8 l2.5 8 4 11.5 l4 11.5 8 14.5 l8 14.5 12 11.5 l12 11.5 13.5 8 l13.5 8 13.5 3.75 l13.5 3.75 8 1.75",
	Camera: "o1 4 14 10 2 l5.25 4 6.25 2.25 l6.25 2.25 9.75 2.25 l9.75 2.25 10.75 4 o5 6 6 6 3",
	More: "f1.5 6.75 2.5 2.5 f6.75 6.75 2.5 2.5 f12 6.75 2.5 2.5",
};

/** An icon as a picture of 16 by 16. */
function iconShapes(name, tone) {
	let [lines, solid, outlines] = ["", "", ""];
	for (const [, kind, numbers] of ICONS[name].matchAll(/([lfos])([-\d. ]+)/g)) {
		const [a, b, c, d, r] = numbers.trim().split(" ").map(Number);
		if (kind === "l") lines += `M${a} ${b}L${c} ${d}`;
		else if (kind === "o")
			outlines += `<rect x="${a}" y="${b}" width="${c}" height="${d}" rx="${r}" fill="none" stroke="${tone}" stroke-width="1.5"/>`;
		else if (kind === "f")
			solid += `<rect x="${a}" y="${b}" width="${c}" height="${d}" rx="${r ?? Math.min(c, d) / 2}" fill="${tone}"/>`;
		else solid += `<path d="M${a} 14.5v-.6a4.9 4.9 0 0 1 4.9-4.9h${n(b - 9.8)}a4.9 4.9 0 0 1 4.9 4.9v.6z" fill="${tone}"/>`;
	}
	const path = lines && `<path d="${lines}" stroke="${tone}" stroke-width="1.5" stroke-linecap="round" fill="none"/>`;
	return outlines + path + solid;
}

// Drawing -------------------------------------------------------------------------------------------------------

/** How exactly each kind of movement is written down. */
const ERRORS = { x: 0.12, y: 0.12, scale: 0.0015, scaleX: 0.0015, scaleY: 0.0015, rotate: 0.12, opacity: 0.008, draw: 0.004 };
const REST = { x: 0, y: 0, scale: 1, scaleX: 1, scaleY: 1, rotate: 0, opacity: 1, draw: 1 };

export class Drawing {
	constructor({ width, height, seconds, still }) {
		Object.assign(this, { width, height, seconds, still });
		this.body = "";
		this.defs = new Map();
		this.rules = new Map();
		this.classes = "";
		this.glyphs = new Map();
	}

	add(...content) {
		this.body += content.join("");
	}

	/** Something shared, such as a gradient. Returns its address. */
	define(key, build) {
		if (!this.defs.has(key)) this.defs.set(key, build(`d${this.defs.size}`));
		return `url(#${/id="(\w+)"/.exec(this.defs.get(key))[1]})`;
	}

	/** Colours are [part, colour, opacity]. Goes from the top to the bottom, or from the left with `across`. */
	gradient(stops, { across = false } = {}) {
		return this.define(`g${across}${JSON.stringify(stops)}`, (id) => {
			const points = stops.map(([at, tone, alpha = 1]) => `<stop offset="${at}" stop-color="${tone}" stop-opacity="${alpha}"/>`);
			return `<linearGradient id="${id}" ${across ? 'x2="1"' : 'x2="0" y2="1"'}>${points.join("")}</linearGradient>`;
		});
	}

	/** A soft round light, as a colour to fill a shape with. */
	glow(tone, alpha) {
		return this.define(`r${tone}${alpha}`, (id) => {
			const points = [0, 0.25, 0.5, 0.75, 1].map(
				(at) => `<stop offset="${at}" stop-color="${tone}" stop-opacity="${n(alpha * (1 - at) ** 2, 4)}"/>`,
			);
			return `<radialGradient id="${id}">${points.join("")}</radialGradient>`;
		});
	}

	blur(radius) {
		return this.define(
			`b${radius}`,
			(id) =>
				`<filter id="${id}" x="-30%" y="-60%" width="160%" height="220%"><feGaussianBlur stdDeviation="${radius}"/></filter>`,
		);
	}

	// Shapes ------------------------------------------------------------------------------------------------

	box(x, y, width, height, { radius = 0, ...look } = {}) {
		return `<rect x="${n(x)}" y="${n(y)}" width="${n(width)}" height="${n(height)}"${radius ? ` rx="${radius}"` : ""}${paint(look)}/>`;
	}

	/** A box with a line of one pixel inside its edge, as the interface draws its surfaces. */
	surface(x, y, width, height, { radius = 12, fill = color.Base, line = color.Line, opacity } = {}) {
		return this.box(x + 0.5, y + 0.5, width - 1, height - 1, { radius: radius - 0.5, fill, stroke: line, opacity });
	}

	circle(x, y, radius, look = {}) {
		return `<circle cx="${n(x)}" cy="${n(y)}" r="${n(radius)}"${paint(look)}/>`;
	}

	ellipse(x, y, rx, ry, look = {}) {
		return `<ellipse cx="${n(x)}" cy="${n(y)}" rx="${n(rx)}" ry="${n(ry)}"${paint(look)}/>`;
	}

	path(d, look = {}) {
		return `<path d="${d}"${paint(look)}/>`;
	}

	group(content, { x = 0, y = 0, scale = 1, rotate = 0, opacity, clip } = {}) {
		const steps = [];
		if (x || y) steps.push(`translate(${n(x)} ${n(y)})`);
		if (rotate) steps.push(`rotate(${n(rotate)})`);
		if (scale !== 1) steps.push(`scale(${n(scale, 4)})`);
		return (
			`<g${steps.length ? ` transform="${steps.join("")}"` : ""}` +
			`${opacity === undefined ? "" : ` opacity="${opacity}"`}${clip ? ` clip-path="${clip}"` : ""}>${content}</g>`
		);
	}

	/** Shows only what is inside a rounded box. */
	clip(content, x, y, width, height, radius = 0) {
		const address = this.define(
			`c${[x, y, width, height, radius]}`,
			(id) => `<clipPath id="${id}">${this.box(x, y, width, height, { radius, fill: "#000" })}</clipPath>`,
		);
		return this.group(content, { clip: address });
	}

	/** Text on a baseline. `at` is where x is in it: 0 at its left, 0.5 in the middle, 1 at its right. */
	text(text, { x = 0, y = 0, size, font = "sans", weight = 400, fill = color.Text, at = 0, opacity }) {
		const face = fontOf(font, weight);
		const run = face.layout(text);
		const unit = EM / face.unitsPerEm;
		let [cursor, glyphs] = [0, ""];
		run.glyphs.forEach((glyph, index) => {
			const key = `${font}${weight}/${glyph.id}`;
			if (glyph.path.commands.length > 0) {
				if (!this.glyphs.has(key)) {
					const shape = glyph.path.scale(unit, -unit).toSVG().replace(/-?\d+\.\d+/g, (value) => Math.round(value));
					this.glyphs.set(key, { id: `t${this.glyphs.size}`, shape });
				}
				glyphs += `<use href="#${this.glyphs.get(key).id}"${cursor ? ` x="${Math.round(cursor)}"` : ""}/>`;
			}
			cursor += run.positions[index].xAdvance * unit;
		});
		const left = x - ((cursor * size) / EM) * at;
		return (
			`<g transform="translate(${n(left)} ${n(y)})scale(${n(size / EM, 5)})" fill="${fill}"` +
			`${opacity === undefined ? "" : ` opacity="${opacity}"`}>${glyphs}</g>`
		);
	}

	/** One of the interface's icons, by its middle. */
	icon(name, x, y, size = 16, tone = color.Secondary) {
		return this.group(iconShapes(name, tone), { x: x - size / 2, y: y - size / 2, scale: size / 16 });
	}

	// Movement ----------------------------------------------------------------------------------------------

	/**
	 * Moves things: x and y in pixels, scale, scaleX, scaleY, rotate in degrees around `around`, and opacity, each as a
	 * track (see motion.mjs). `draw` is how much of the lines is there, for paths that have pathLength="1".
	 * With `seconds` it repeats on its own, sooner than the picture does, and stands still at time 0 of its own.
	 */
	move(content, { around = [0, 0], seconds, once = false, ...tracks }) {
		const length = seconds ?? this.seconds;
		const names = Object.keys(tracks);
		const values = Object.fromEntries(names.map((name) => [name, read(tracks[name])]));
		const marks = [...new Set(names.flatMap((name) => times(values[name], length, ERRORS[name])))].sort((a, b) => a - b);

		const turns = names.some((name) => name in REST && name !== "opacity" && name !== "draw");
		const look = (time) => {
			const get = (name) => (values[name] ? values[name](time) : REST[name]);
			let css = "";
			if (turns) {
				const steps = [];
				if (values.x || values.y) steps.push(`translate(${n(get("x"), 1)}px,${n(get("y"), 1)}px)`);
				if (values.rotate) steps.push(`rotate(${n(get("rotate"), 1)}deg)`);
				if (values.scale || values.scaleX || values.scaleY) {
					const [x, y] = [get("scale") * get("scaleX"), get("scale") * get("scaleY")].map((v) => n(v, 3));
					steps.push(x === y ? `scale(${x})` : `scale(${x},${y})`);
				}
				css += `transform:${steps.join(" ")};`;
			}
			if (values.opacity) css += `opacity:${n(Math.min(Math.max(get("opacity"), 0), 1))};`;
			if (values.draw) css += `stroke-dashoffset:${n(1 - get("draw"), 3)};`;
			return css.slice(0, -1);
		};

		let frames = marks.map((time) => [n((time / length) * 100, 3), look(time)]);
		// What stays the same for a while needs only its two ends.
		frames = frames.filter(([, css], i) => !(i > 0 && i < frames.length - 1 && css === frames[i - 1][1] && css === frames[i + 1][1]));
		const rule = frames.map(([at, css]) => `${at}%{${css}}`).join("");
		if (!this.rules.has(rule)) this.rules.set(rule, `k${this.rules.size}`);
		const name = `a${this.classes.length ? this.classes.split("}").length - 1 : 0}`;
		const pivot = turns && (around[0] || around[1]) ? `transform-origin:${n(around[0])}px ${n(around[1])}px;` : "";
		this.classes += `.${name}{${pivot}animation:${this.rules.get(rule)} ${n(length)}s linear ${once ? "both" : "infinite"}}`;
		const rest = `${pivot}${look(seconds ? 0 : this.still)}`;
		return `<g class="${name}" style="${rest}">${content}</g>`;
	}

	/** Moves something when the picture appears, and never again. */
	once(content, tracks) {
		return this.move(content, { ...tracks, once: true });
	}

	/** There from one time to another. */
	show(content, from, to) {
		const step = "step";
		return this.move(content, { opacity: from <= 0 ? [1, [to, 0, step]] : [0, [from, 1, step], ...(to < this.seconds ? [[to, 0, step]] : [])] });
	}

	/** The whole picture. The title is read out to people who can't see it. */
	svg(title) {
		const glyphs = [...this.glyphs.values()].map(({ id, shape }) => `<path id="${id}" d="${shape}"/>`).join("");
		const keyframes = [...this.rules].map(([rule, name]) => `@keyframes ${name}{${rule}}`).join("");
		const style = keyframes && `<style>@media(prefers-reduced-motion:no-preference){${this.classes}}${keyframes}</style>`;
		return (
			`<svg xmlns="http://www.w3.org/2000/svg" width="${this.width}" height="${this.height}" ` +
			`viewBox="0 0 ${this.width} ${this.height}" role="img"><title>${title.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</title>` +
			`${style}<defs>${[...this.defs.values()].join("")}${glyphs}</defs>${this.body}</svg>\n`
		);
	}
}
