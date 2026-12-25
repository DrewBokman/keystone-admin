// The command bar as Tests/Preview shows it, playing lines that somebody types.
//
// Its left upper corner is 0, 0, and it is 640 wide. A line is
//
//	{ open, run, close,                      times in seconds
//	  words: ["kick", "ada"], ...            how the parts of the line are coloured, see `inkOf`
//	  keys: [[1, "k"], [1.1, "ki"], ...],    what is in the field from then on
//	  views: [{ at, height, ...what is below the field }] }
//
// Heights are those of the real bar. The row with keys at its bottom is left out, since it is too small to read here.

import { color, measure } from "./kit.mjs";
import { Close, Fade, Fold, Glide, Open, Pop, Step } from "./motion.mjs";
import { key, playerChip } from "./parts.mjs";

export const WIDTH = 640;
const TALLEST = 380;
/** The row with keys at the bottom, which isn't drawn. */
const KEYS = 36;
const LETTER = 9.1;
const TEXT_X = 47;

const mono = (art, text, x, y, options = {}) => art.text(text, { x, y, size: 15.165, font: "mono", ...options });
const small = (art, text, x, y, options = {}) => art.text(text, { x, y, size: 11.667, fill: color.Secondary, ...options });

/** What is written in the field, as letters with a colour each, once `text` was typed. */
function inkOf(line, text) {
	const { command, args = "", values = {}, ghosts = {} } = line;
	const cells = [...text].map((letter) => [letter, color.Text]);
	let ghost = "";
	if (text.length < command.length) ghost = `${command.slice(text.length)} ${args}`;
	else {
		cells.slice(0, command.length).forEach((cell) => (cell[1] = color.Accent));
		ghost = ghosts[text] ?? (text === command ? ` ${args}` : "");
		for (const [value, tone] of Object.entries(values)) {
			const start = text.indexOf(` ${value}`) + 1;
			if (start > 0) for (let i = start; i < start + value.length; i++) cells[i][1] = tone;
		}
	}
	return [...cells, ...[...ghost].map((letter) => [letter, color.SyntaxGhost])];
}

/** Letters that stay while more is typed are drawn once. */
function ink(art, line) {
	const spans = new Map();
	line.keys.forEach(([from, text], index) => {
		if (!text) return;
		const until = line.keys[index + 1]?.[0] ?? line.close + 0.3;
		inkOf(line, text).forEach(([letter, tone], place) => {
			if (letter === " ") return;
			const list = spans.get(`${place}|${letter}|${tone}`) ?? spans.set(`${place}|${letter}|${tone}`, []).get(`${place}|${letter}|${tone}`);
			const last = list[list.length - 1];
			if (last?.until === from) last.until = until;
			else list.push({ from, until, place, letter, tone });
		});
	});
	const groups = new Map();
	for (const span of [...spans.values()].flat()) {
		const name = `${span.from}|${span.until}|${span.tone}`;
		groups.set(name, [...(groups.get(name) ?? []), span]);
	}
	const placeholder = art.show(art.text("Type a command", { x: 50, y: 33.5, size: 13.333, fill: color.Secondary }), 0, line.keys[1][0]);
	return placeholder + [...groups.values()]
		.map((letters) => {
			const [{ from, until, tone }] = letters;
			letters.sort((a, b) => a.place - b.place);
			const start = letters[0].place;
			const text = Array(letters[letters.length - 1].place - start + 1).fill(" ");
			for (const { place, letter } of letters) text[place - start] = letter;
			return art.show(mono(art, text.join(""), TEXT_X + start * LETTER, 33.9, { fill: tone }), from, until);
		})
		.join("");
}

function caret(art, line) {
	const track = [TEXT_X];
	for (const [at, text] of line.keys) track.push([at, TEXT_X + text.length * LETTER, { speed: 70, bounce: 0 }]);
	const blink = art.move(art.box(-1, 16, 2, 24, { radius: 1, fill: color.Accent }), {
		seconds: 1.1,
		opacity: [1, [0.45, 0.15, 0.2], [0.85, 1, 0.2]],
	});
	return art.move(blink, { x: track });
}

/** Rows with what could follow: [name, how much of it was typed and from where, description, more]. */
function rows(art, list, top, hint) {
	return list
		.map(([name, typed, about, { icon, avatar, alert } = {}], index) => {
			const middle = top + 18 + index * 36;
			let out = index === 0 && hint === "Enter" ? art.box(6, middle - 18, 628, 36, { radius: 8, fill: color.Selected }) : "";
			const people = icon || avatar;
			const look = people ? { size: 13.333, font: "sans" } : { size: 12.132, font: "mono" };
			let x = people ? 48 : 18;
			const start = name.indexOf(typed);
			for (const [part, weight] of [[name.slice(0, start), 500], [typed, 700], [name.slice(start + typed.length), 500]]) {
				if (!part) continue;
				out += art.text(part, { x, y: middle + 4.7, ...look, weight: people || weight === 700 ? weight : 400 });
				x += people ? measure(part, { ...look, weight }) : part.length * 7.28;
			}
			if (avatar) out += avatar(28, middle);
			if (icon) out += icon(28, middle);
			out += people ? art.text(about, { x: x + 4, y: middle + 4.7, size: about[0] === "@" ? 13.333 : 11.667, weight: about[0] === "@" ? 500 : 400, fill: color.Secondary }) : small(art, about, 144, middle + 4.1);
			if (alert) out += art.icon("Alert", hint === "Enter" ? 567 : 614, middle, 14, color.Danger);
			if (index === 0) {
				out += hint === "Enter" ? key(art, "Enter", 585, middle)[0] : key(art, "Tab", 594, middle)[0];
				if (hint === "Common") out += small(art, "Common", 534, middle + 4.1);
			}
			return out;
		})
		.join("");
}

/** What the line will do, as a sentence with chips. */
function readback(art, { name, about, player, rest }, line) {
	let out = art.text(name, { x: 16, y: 80.7, size: 13.333, weight: 600 });
	let x = 16 + measure(name, { size: 13.333, weight: 600 }) + 9;
	if (player) {
		const [chip, width] = playerChip(art, player[0], player[1], x, 76);
		// The chip pops up when it is clear who is meant.
		out += art.move(chip, { around: [x + width / 2, 76], scale: [0.6, [player[2], 1, Pop]] });
		x += width + 14;
	}
	if (about) out += art.text(about, { x, y: 80.7, size: 13.333, fill: color.Secondary });
	if (rest) out += rest.map(([from, until, text]) => art.show(art.text(text, { x, y: 80.7, size: 13.333, fill: color.Secondary }), from, until)).join("");
	if (!about) out += key(art, "Enter", 560, 76)[0] + small(art, "Run", 603, 80.1);
	return out;
}

/** The parts of the command, with the one that is being typed marked. */
function signature(art, { parts, active, about }) {
	let [out, x] = ["", 8];
	parts.forEach((part, index) => {
		const width = part.length * 6.37 + 16;
		if (index === active) out += art.box(x, 100, width, 24, { radius: 6, fill: color.Selected });
		out += art.text(part, { x: x + 8, y: 116.1, size: 10.615, font: "mono", fill: index === active ? color.Text : color.Secondary });
		x += width;
	});
	return out + small(art, about, x + 10, 116.1);
}

/** What is below the field from one time to another. */
function view(art, line, now, until) {
	const { at, rows: list, hint = "Enter", readback: sentence, signature: parts } = now;
	const inside = (sentence ? readback(art, sentence, line) : "") + (parts ? signature(art, parts) : "") + (list ? rows(art, list, now.top ?? (sentence ? 134 : 62), hint) : "");
	return art.move(inside, {
		opacity: [0, [at, 1, Fade], [until, 0, { speed: 80, bounce: 0 }]],
		y: [now.still ? 0 : 6, [at, 0, Open]],
	});
}

/** The bar playing all lines, one after another. */
export function commandBar(art, lines) {
	return lines
		.map((line) => {
			const { views } = line;
			const height = [views[0].height - KEYS];
			for (const next of views.slice(1)) height.push([next.at, next.height - KEYS, Fold]);
			// Its lower edge moves with the content: a tall panel is pushed down behind the edge of a mask.
			const lower = height.map((step, i) => (i === 0 ? step - TALLEST : [step[0], step[1] - TALLEST, step[2]]));
			const body =
				art.clip(shade(art, WIDTH, TALLEST), -20, -20, WIDTH + 40, 80) +
				art.clip(art.move(shade(art, WIDTH, TALLEST), { y: lower }), -20, 60, WIDTH + 40, TALLEST) +
				art.clip(art.surface(0, 0, WIDTH, 60, { opacity: 0.97 }), 0, 0, WIDTH, 20) +
				art.clip(art.move(art.surface(0, 0, WIDTH, TALLEST, { opacity: 0.97 }), { y: lower }), 0, 20, WIDTH, TALLEST);
			const field =
				art.surface(8, 8, 624, 40, { radius: 8, fill: color.Raised }) +
				art.icon("Prompt", 28, 28, 16, color.Accent) +
				art.move(art.icon("Pin", 612, 28, 15), { opacity: [0, [line.pinned ?? views[1]?.at ?? 0, 1, Fade]] }) +
				ink(art, line) +
				caret(art, line);
			// The light that runs along the line when it is sent.
			const sweep = art.clip(
				art.move(art.box(-260, 9, 260, 38, { fill: art.gradient([[0, color.Accent, 0], [1, color.Accent, 0.5]], { across: true }) }), {
					x: [0, [line.run, 930, { speed: 15, bounce: 0 }]],
				}),
				8, 8, 624, 40, 8,
			);
			const below =
				views.map((now, i) => view(art, line, now, views[i + 1]?.at ?? line.close + 0.4)).join("");
			return art.move(body + field + sweep + below, {
				around: [WIDTH / 2, 28],
				opacity: [0, [line.open, 1, Fade], [line.close, 0, Close]],
				scale: [0.94, [line.open, 1, Open], [line.close, 0.97, Close]],
				y: [14, [line.open, 0, Open], [line.close, -8, Close]],
			});
		})
		.join("");
}

/** The soft shadow under something that floats. */
function shade(art, width, height) {
	const layers = [0, 4, 8, 12, 16].map((grow) => art.box(-grow, 8 - grow, width + 2 * grow, height + 2 * grow, { radius: 12 + grow, fill: "#050607", opacity: 0.11 }));
	return layers.join("");
}

/** The question before a dangerous command, at the middle of its upper edge. */
export function question(art, { title, text, command, label, from, press, until }) {
	const width = 420;
	const height = 184 + text.length * 16;
	let out = shade(art, width, height) + art.surface(0, 0, width, height);
	out += art.icon("Warning", 32, 34, 22, color.Danger) + art.text(title, { x: 20, y: 72, size: 16.667, weight: 600 });
	text.forEach((line, i) => (out += art.text(line, { x: 20, y: 96.7 + i * 16, size: 13.333, fill: color.Secondary })));
	const below = 82 + text.length * 16 + 12;
	out += art.box(20, below, width - 40, 32, { radius: 8, fill: color.Raised }) + art.text(command, { x: 32, y: below + 19.6, size: 10.615, font: "mono" });
	const wide = measure(label, { size: 13.333, weight: 600 }) + 28;
	const row = below + 44;
	const run = art.box(width - 20 - wide, row, wide, 32, { radius: 8, fill: color.Danger }) + art.text(label, { x: width - 20 - wide / 2, y: row + 20.7, size: 13.333, weight: 600, fill: color.OnDanger, at: 0.5 });
	out += art.surface(width - 28 - wide - 70, row, 70, 32, { radius: 8, fill: color.Raised }) + art.text("Cancel", { x: width - 28 - wide - 35, y: row + 20.7, size: 13.333, weight: 600, at: 0.5 });
	out += art.move(run, { around: [width - 20 - wide / 2, row + 16], scale: [1, [press, 0.93, Fade], [press + 0.09, 1, Open]] });
	const [cap, capWidth] = key(art, "Esc", 20, row + 16);
	out += cap + small(art, "Cancel", 26 + capWidth, row + 20.1);
	return art.move(out, {
		around: [width / 2, height / 2],
		opacity: [0, [from, 1, Fade], [until, 0, Close]],
		scale: [0.9, [from, 1, { speed: 17, bounce: 0.3 }], [until, 0.96, Close]],
	});
}

export { Glide, Step };
