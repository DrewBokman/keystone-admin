// Pieces of the interface, and the blocky people and houses that stand behind it. Sizes are those of the real thing, as
// Tests/Preview shows it.

import { color, measure, mix } from "./kit.mjs";

const { Accent, Base, Danger, Hover, Line, Primary, Raised, Secondary, Success, Text } = color;

export const person = {
	Ada: { shirt: "#7A56B5", skin: "#E9C39B", hair: "#4A3026" },
	Alan: { shirt: "#3F78BD", skin: "#D9A877", hair: "#A8453C", cap: true },
	Grace: { shirt: "#4C9A5F", skin: "#8D5F3F", hair: "#C9A24B" },
	Me: { shirt: "#2A9187", skin: "#E0B088", hair: "#3A2620" },
};

/** Somebody who stands on x, y. One unit is about the width of an arm. `arms` turns both, in degrees. */
export function figure(art, x, y, look, { unit = 11, dance, face = true } = {}) {
	const u = unit;
	const trousers = "#27324A";
	const part = (px, py, w, h, fill, radius = 1.2) => art.box(px * u, py * u, w * u, h * u, { radius, fill });
	const limb = (side) => {
		const at = side < 0 ? -2 : 1;
		const arm = part(at, -4, 1, 1.05, mix(look.shirt, "#000000", 0.12)) + part(at, -3, 1, 1, look.skin);
		return dance ? art.move(arm, { around: [(at + 0.5) * u, -3.75 * u], seconds: dance, rotate: armSwing(side, dance) }) : arm;
	};
	const head =
		part(-0.6, -5.25, 1.2, 1.2, look.skin, u * 0.28) +
		(face
			? art.circle(-0.22 * u, -4.72 * u, 0.09 * u, { fill: "#20242A" }) +
				art.circle(0.22 * u, -4.72 * u, 0.09 * u, { fill: "#20242A" }) +
				art.path(`M${-0.22 * u} ${-4.45 * u}q${0.22 * u} ${0.18 * u} ${0.44 * u} 0`, { stroke: "#20242A", width: 0.09 * u, cap: "round" })
			: "") +
		(look.cap
			? art.path(`M${-0.68 * u} ${-4.98 * u}v${-0.12 * u}a${0.35 * u} ${0.35 * u} 0 0 1 ${0.35 * u} ${-0.35 * u}h${0.66 * u}a${0.35 * u} ${0.35 * u} 0 0 1 ${0.35 * u} ${0.35 * u}v${0.12 * u}z`, { fill: look.hair })
			: art.path(
					`M${-0.7 * u} ${-4.75 * u}v${-0.35 * u}a${0.42 * u} ${0.42 * u} 0 0 1 ${0.42 * u} ${-0.42 * u}h${0.56 * u}a${0.42 * u} ${0.42 * u} 0 0 1 ${0.42 * u} ${0.42 * u}v${0.35 * u}l${-0.2 * u} ${-0.25 * u}h${-1 * u}z`,
					{ fill: look.hair },
				));
	const legs = part(-1, -2, 0.97, 2, trousers) + part(0.03, -2, 0.97, 2, trousers) + part(-1, -0.25, 0.97, 0.25, "#C7CDD3") + part(0.03, -0.25, 0.97, 0.25, "#C7CDD3");
	return art.group(legs + limb(-1) + limb(1) + part(-1, -4, 2, 2.05, look.shirt) + head, { x, y });
}

/** Both arms go up and down, one after the other. */
function armSwing(side, seconds) {
	const [low, high] = side < 0 ? [15, 150] : [-15, -150];
	return side < 0
		? [low, [0, high, seconds * 0.5], [seconds * 0.5, low, seconds * 0.5]]
		: [high, [0, low, seconds * 0.5], [seconds * 0.5, high, seconds * 0.5]];
}

/** The round picture of a player. */
export function avatar(art, x, y, size, look) {
	const s = size / 100;
	const inside =
		art.circle(50, 50, 50, { fill: Line }) +
		art.path("M14 100V88q0-14 14-14h44q14 0 14 14v12z", { fill: look.shirt }) +
		art.box(42, 64, 16, 14, { fill: mix(look.skin, "#000000", 0.15) }) +
		art.box(28, 22, 44, 48, { radius: 13, fill: look.skin }) +
		art.path("M25 40V30q0-16 16-16h18q16 0 16 16v10l-6-9H31z", { fill: look.hair }) +
		art.circle(41, 46, 3, { fill: "#222222" }) +
		art.circle(59, 46, 3, { fill: "#222222" }) +
		art.path("M41 56q9 7 18 0", { stroke: "#222222", width: 2.6, cap: "round" });
	return art.group(art.clip(inside, 0, 0, 100, 100, 50), { x: x - size / 2, y: y - size / 2, scale: s });
}

export function house(art, x, y, width, height, { wall, roof, lights = [] }) {
	const top = height * 0.42;
	return art.group(
		art.box(0, -height, width, height, { fill: wall }) +
			art.path(`M-7 ${-height}L${width / 2 - width * 0.12} ${-height - top}h${width * 0.24}L${width + 7} ${-height}z`, { fill: roof }) +
			lights.map(([lx, ly, on]) => art.box(lx, -height + ly, 10, 12, { radius: 1.5, fill: on ? "#D9A548" : "#33404A", opacity: on ? 0.85 : 1 })).join(""),
		{ x, y },
	);
}

export function tree(art, x, y, size, tone) {
	return art.group(
		art.box(-4, -30, 8, 30, { fill: "#2B2422" }) +
			art.ellipse(0, -46, 27, 23, { fill: tone }) +
			art.ellipse(-5, -66, 21, 19, { fill: mix(tone, "#FFFFFF", 0.05) }) +
			art.ellipse(4, -83, 14, 13, { fill: mix(tone, "#FFFFFF", 0.09) }),
		{ x, y, scale: size },
	);
}

// Interface -----------------------------------------------------------------------------------------------------

/** A key with its name on it. Returns the picture and its width. */
export function key(art, name, x, middle, { size = 10, height = 20, fill = Hover, tone = Secondary } = {}) {
	const width = Math.max(measure(name, { size, weight: 500 }) + height * 0.6, height);
	const label = art.text(name, { x: x + width / 2, y: middle + size * 0.35, size, weight: 500, fill: tone, at: 0.5 });
	return [art.box(x, middle - height / 2, width, height, { radius: 6, fill }) + label, width];
}

/** A chip with a player's picture. Returns the picture and its width. */
export function playerChip(art, name, look, x, middle) {
	const width = 27 + measure(name, { size: 11.67, weight: 500 }) + 8;
	return [
		art.box(x, middle - 12, width, 24, { radius: 6, fill: Hover }) +
			avatar(art, x + 12, middle, 18, look) +
			art.text(name, { x: x + 27, y: middle + 4.1, size: 11.67, weight: 500 }),
		width,
	];
}

/** What an answer looks like. `lines` are its lines of text. Its left upper corner is 0, 0. */
export function toast(art, lines, { width = 300, kind = "Check", tone = Success, drawn, left } = {}) {
	const height = 28 + lines.length * 16;
	let mark = art.icon(kind, 22, height / 2, 16, tone);
	if (drawn) {
		const line = `M17 ${height / 2 + 0.5}l3.5 3.5l6.5 -7.5`;
		mark = art.move(`<path d="${line}" pathLength="1" stroke-dasharray="1 1" stroke="${tone}" stroke-width="1.6" fill="none"/>`, { draw: drawn });
	}
	const time = art.box(12, height - 2.5, width - 24, 1.5, { fill: tone, opacity: 0.55 });
	return (
		art.box(2, 6, width - 4, height - 2, { radius: 12, fill: "#0A0C0D", opacity: 0.35 }) +
		art.surface(0, 0, width, height, { opacity: 0.97 }) +
		mark +
		lines.map((line, i) => art.text(line, { x: 40, y: 25.5 + i * 16, size: 13, weight: 400 })).join("") +
		(left ? art.move(time, { around: [12, 0], scaleX: left }) : time)
	);
}

export function button(art, label, x, y, { fill = Raised, tone = Text, line = Line, height = 32 } = {}) {
	const width = measure(label, { size: 13.3, weight: 600 }) + 28;
	return [
		(line ? art.surface(x, y, width, height, { radius: 8, fill, line }) : art.box(x, y, width, height, { radius: 8, fill })) +
			art.text(label, { x: x + width / 2, y: y + height / 2 + 4.7, size: 13.3, weight: 600, fill: tone, at: 0.5 }),
		width,
	];
}

/** Turned on and off by a track from 0 to 1. */
export function toggle(art, x, middle, on) {
	const knob = (track) => track.map((step, i) => (i === 0 ? step * 16 : [step[0], step[1] * 16, step[2]]));
	return art.group(
		art.box(0, -10, 36, 20, { radius: 10, fill: color.Pressed }) +
			art.move(art.box(0, -10, 36, 20, { radius: 10, fill: Accent }), { opacity: on }) +
			art.move(art.circle(10, 0, 7, { fill: Primary }), { x: knob(on) }),
		{ x, y: middle },
	);
}

export { Accent, Base, Danger, Hover, Line, Primary, Raised, Secondary, Success, Text };
