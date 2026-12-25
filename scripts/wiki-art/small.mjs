// The small pictures: a quiet line between parts of a page, and keys for the middle of a sentence.

import { Drawing, color, measure } from "./kit.mjs";
import { Step } from "./motion.mjs";

export function divider() {
	const art = new Drawing({ width: 900, height: 12, seconds: 11, still: 0 });
	const fade = (tone, alpha) => art.gradient([[0, tone, 0], [0.5, tone, alpha], [1, tone, 0]], { across: true });
	art.add(
		art.box(0, 5, 900, 2, { radius: 1, fill: fade(color.Accent, 0.75) }),
		art.move(art.box(0, 4.5, 150, 3, { radius: 1.5, fill: fade("#C9F4EE", 0.9) }), { x: [-150, [1, 900, 2.6], [4, -150, Step]] }),
	);
	return art.svg("");
}

/** Where the folder belongs in Studio's Explorer. Nothing in it moves. */
export function explorer() {
	const [width, height, row] = [640, 268, 32];
	const art = new Drawing({ width, height, seconds: 1, still: 0 });
	const lines = [
		["Workspace", 0, "Not here: every player can read it", color.Danger],
		["ReplicatedStorage", 0, "Not here either", color.Danger],
		["ServerScriptService", 0],
		["Keystone", 1, "The folder belongs here", color.Accent],
		["API", 2],
		["Client", 2],
		["Config", 2, "Your settings and your staff", color.Accent],
	];
	art.add(art.surface(0.5, 0.5, width - 1, height - 1, { radius: 12 }));
	lines.forEach(([name, depth, note, tone], i) => {
		const [x, middle] = [22 + depth * 26, 22 + (i + 0.5) * row];
		const isOurs = tone === color.Accent;
		if (isOurs) art.add(art.box(x - 8, middle - 14, width - x - 6, 28, { radius: 7, fill: color.Selected }));
		const inFolder = i < 4;
		if (inFolder) {
			const turned = i === 2 || i === 3;
			art.add(art.path(turned ? `M${x} ${middle - 2.5}l4.5 5l4.5 -5` : `M${x + 2} ${middle - 4.5}l5 4.5l-5 4.5`, { stroke: color.Secondary, width: 1.8 }));
		}
		art.add(art.text(name, { x: x + 18, y: middle + 5.6, size: 16, weight: isOurs ? 600 : 500, fill: color.Text }));
		if (note) art.add(art.text(note, { x: width - 24, y: middle + 5.2, size: 15, fill: isOurs ? color.Text : tone, at: 1 }));
	});
	return art.svg("Studio's Explorer: the folder Keystone is in ServerScriptService, and Config is in it");
}

/** A key as the interface draws it, 20 high, so that it sits on a line of text. */
function key(name) {
	const size = name.length === 1 ? 14 : 11.5;
	const width = Math.max(Math.ceil(measure(name, { size, weight: 600 }) + 13), 22);
	const art = new Drawing({ width, height: 20, seconds: 1, still: 0 });
	art.add(
		art.box(0, 0, width, 20, { radius: 6, fill: "#0E1113" }),
		art.box(0, 0, width, 18, { radius: 6, fill: color.Pressed }),
		art.box(1, 1, width - 2, 16, { radius: 5, fill: color.Hover }),
		art.text(name, { x: width / 2, y: name.length === 1 ? 12 : 13, size, weight: 600, fill: color.Text, at: 0.5 }),
	);
	return art.svg(`${name} key`);
}

const NAMES = { semicolon: ";", f4: "F4", tab: "Tab", enter: "Enter", esc: "Esc", up: "Up", down: "Down", right: "Right", "ctrl-enter": "Ctrl Enter", "ctrl-1": "Ctrl 1", "ctrl-8": "Ctrl 8", "ctrl-f": "Ctrl F" };
export const keys = Object.fromEntries(Object.entries(NAMES).map(([name, label]) => [`key-${name}`, () => key(label)]));
