// The banner of the README and the wiki: four commands, and what they do to a small street.

import { Drawing, color, mix } from "./kit.mjs";
import { Close, Fade, Heavy, Open, Pop, Slow, Step } from "./motion.mjs";
import { avatar, figure, house, person, toast, tree } from "./parts.mjs";
import { commandBar, question } from "./bar.mjs";

const [WIDTH, HEIGHT] = [900, 540];
const SECONDS = 33;
/** Where people stand, and how far the street is moved down as a whole. */
const GROUND = 444;
const LOWER = HEIGHT - 480;
/** The interface is drawn larger than it is, because a phone shows the banner at 40% of its size. */
const LARGER = 1.34;

/** Before anything is typed. */
const EMPTY = {
	at: 0, height: 211, still: true, hint: "Common",
	rows: [
		["kick", "", "Removes players from this server. They can join again."],
		["ban", "", "Bans someone from the whole experience, even if they are offline.", { alert: true }],
		["mute", "", "Stops players from using text and voice chat, also after they rejoin."],
	],
};

/** Keys pressed one after another, `step` seconds apart, from what is there already. */
const typed = (from, before, text, step) => [...text].map((_, i) => [from + i * step, before + text.slice(0, i + 1)]);

export function hero() {
	const art = new Drawing({ width: WIDTH, height: HEIGHT, seconds: SECONDS, still: 4.75 });
	const { Accent, Base, Text, Secondary, SyntaxPlayer, SyntaxSelector, SyntaxValue } = color;

	const lines = [
		{
			open: 0.6, run: 5.4, close: 5.55,
			command: "kick", args: "<players> [reason]",
			ghosts: { kick: " <players> [reason]", "kick ": "<players> [reason]", "kick a": "da_Lovelace [reason]", "kick ad": "a_Lovelace [reason]", "kick ada": "_Lovelace [reason]", "kick ada ": "[reason]" },
			values: { ada: SyntaxPlayer },
			keys: [[0, ""], [1.15, "k"], [1.28, "ki"], [2.1, "kick "], [2.5, "kick a"], [3.05, "kick ad"], [3.17, "kick ada"], [3.42, "kick ada "], ...typed(3.5, "kick ada ", "spamming in chat", 0.055)],
			views: [
				EMPTY,
				{ at: 1.2, height: 175, rows: [["kick", "ki", "Removes players from this server. They can join again."], ["kill", "ki", "Kills players, even in god mode."]] },
				{
					at: 2.5, height: 247,
					readback: { name: "Kick", about: "Removes players from this server. They can join again." },
					signature: { parts: ["players", "[reason]"], active: 0, about: "Players, such as bob, all, others or %red." },
					rows: [["Ada", "A", "@Ada_Lovelace", { avatar: (x, y) => avatar(art, x, y, 20, person.Ada) }], ["Alan", "A", "@alanturing", { avatar: (x, y) => avatar(art, x, y, 20, person.Alan) }]],
				},
				{
					at: 3.17, height: 170, ready: true, still: true,
					readback: { name: "Kick", player: ["Ada", person.Ada, 3.17], rest: [[3.55, SECONDS, "reason: spamming in chat"]] },
					signature: { parts: ["players", "[reason]"], active: 1, about: "Shown to them. Text. Up to 200 characters. Can be left out." },
				},
			],
			pinned: 2.1,
		},
		{
			open: 8.4, run: 11.5, close: 12.75,
			command: "tornado", args: "[strength] [target] [deadly]",
			ghosts: { "tornado ": "[strength] [target] [deadly]", "tornado e": " [target] [deadly]", "tornado e5": " [target] [deadly]" },
			values: { e5: SyntaxValue, e: SyntaxValue },
			keys: [[0, ""], ...typed(8.95, "", "torn", 0.12), [10.1, "tornado "], [10.45, "tornado e"], [10.58, "tornado e5"]],
			views: [
				EMPTY,
				{ at: 9.17, height: 175, rows: [["tornado", "tor", "Sends a tornado over the map. People are only thrown around, unless deadly…", { alert: true }], ["stoptornado", "tor", "Ends a tornado at once and cleans up after it."]] },
				{ at: 9.35, height: 175, still: true, rows: [["tornado", "torn", "Sends a tornado over the map. People are only thrown around, unless deadly…", { alert: true }], ["stoptornado", "torn", "Ends a tornado at once and cleans up after it."]] },
				{
					at: 10.5, height: 170, ready: true,
					readback: { name: "Tornado", rest: [[0, SECONDS, "strength: e5, deadly: off"]] },
					signature: { parts: ["[strength]", "[target]", "[deadly]"], active: 0, about: "One of: e1, e2, e3, e4, e5. e3 if left out." },
				},
			],
			pinned: 10.1,
		},
		{
			open: 17, run: 19.75, close: 20.9,
			command: "earthquake", args: "[strength] [target]",
			ghosts: { "earthquake ": "[strength] [target]", "earthquake 7": " [target]" },
			values: { 7: SyntaxValue },
			keys: [[0, ""], ...typed(17.5, "", "earthq", 0.09), [18.65, "earthquake "], [18.95, "earthquake 7"]],
			views: [
				EMPTY,
				{ at: 17.55, height: 175, rows: [["earthquake", "ea", "Shakes the whole server. From 5 on the ground cracks, and from 6 on…", { alert: true }], ["stopearthquake", "ea", "Lets an earthquake calm down right now, and the ground close."]] },
				{ at: 17.95, height: 175, still: true, rows: [["earthquake", "earthq", "Shakes the whole server. From 5 on the ground cracks, and from 6 on…", { alert: true }], ["stopearthquake", "earthq", "Lets an earthquake calm down right now, and the ground close."]] },
				{
					at: 18.9, height: 170, ready: true,
					readback: { name: "Earthquake", rest: [[0, SECONDS, "strength: 7"]] },
					signature: { parts: ["[strength]", "[target]"], active: 0, about: "One of: 1, 2, 3, 4, 5, 6, 7, 8, 9. 6 if left out." },
				},
			],
			pinned: 18.65,
		},
		{
			open: 24.1, run: 26.35, close: 26.5,
			command: "clone", args: "[players] [count] [duration]",
			ghosts: { "clone ": "[players] [count] [duration]", "clone m": "e [count] [duration]", "clone me": " [count] [duration]", "clone me ": "[count] [duration]", "clone me 1": " [duration]", "clone me 12": " [duration]" },
			values: { me: SyntaxSelector, 12: SyntaxValue, "1": SyntaxValue },
			keys: [[0, ""], ...typed(24.6, "", "clone me 12", 0.09)],
			views: [
				EMPTY,
				{
					at: 25, height: 170, ready: true,
					readback: { name: "Clone", player: ["You", person.Me, 25], rest: [[0, 25.6, "count: 1, duration: permanently"], [25.6, SECONDS, "count: 12, duration: permanently"]] },
					signature: { parts: ["[players]", "[count]", "[duration]"], active: 1, about: "Whole number from 1 to 100. How many for each player." },
				},
			],
			pinned: 25,
		},
	];

	const scene = street(art, { kick: 5.65, back: 31.4, tornado: 13.4, quake: 21.05, clones: 26.65, cleared: 31 });

	const answers = [
		[["Kicked Ada."], 5.8, 8.3],
		[["An e5 tornado touches down in front", "of you in 9 seconds. Nobody gets hurt."], 12.8, 16.9],
		[["An earthquake of strength 7 begins: the", "ground tears open, and people fall."], 21.1, 24],
		[["Made 12 dancing clones of you.", "They stay until you use clearclones."], 26.8, 31],
	].map(([text, from, until]) => {
		const height = 28 + text.length * 16;
		const drawn = toast(art, text, { width: 290, drawn: [0, [from + 0.1, 1, { speed: 13, bounce: 0 }]], left: [1, [from, 0, until - from]] });
		const x = WIDTH - 16 - 290 * LARGER;
		return art.move(art.group(drawn, { scale: LARGER }), {
			x: [x + 56, [from, x, Open], [until, x + 40, Close], [until + 0.5, x + 56, Step]],
			y: [430 - height * LARGER],
			opacity: [0, [from, 1, Fade], [until, 0, Close]],
		});
	});

	const questions = [
		{ from: 11.6, press: 12.6, until: 12.75, title: "Run tornado?", text: ["Sends a tornado over the map. People are only thrown around,", "unless deadly is on."], command: "tornado e5", label: "Run tornado" },
		{ from: 19.85, press: 20.75, until: 20.9, title: "Run earthquake?", text: ["Shakes the whole server. From 5 on the ground cracks, and", "from 6 on people stumble. Nobody gets hurt."], command: "earthquake 7", label: "Run earthquake" },
	];
	const dim = art.move(art.box(0, 0, WIDTH, HEIGHT, { fill: color.Backdrop }), {
		opacity: [0, ...questions.flatMap(({ from, until }) => [[from, 0.5, Fade], [until, 0, Close]])],
	});

	const title =
		art.icon("Prompt", 346, 47, 42, Accent) +
		art.text("Keystone", { x: 380, y: 62, size: 45, weight: 700, fill: Text }) +
		art.text("Tells you what a command will do before it runs.", { x: 450, y: 102, size: 25, fill: Secondary, at: 0.5 });

	art.add(
		art.clip(
			scene +
				title +
				art.group(commandBar(art, lines), { x: 450 - 320 * LARGER, y: 128, scale: LARGER }) +
				answers.join("") +
				dim +
				art.group(questions.map((one) => question(art, one)).join(""), { x: 450 - 210 * LARGER, y: 128, scale: LARGER }),
			0, 0, WIDTH, HEIGHT, 16,
		),
		art.surface(0, 0, WIDTH, HEIGHT, { radius: 16, fill: "none", line: mix(Base, color.Line, 0.9) }),
	);
	return art.svg("Keystone. Commands are typed into its command bar: a kick with a reason, a tornado, an earthquake and twelve clones. Each says what it will do before it runs.");
}

// The street ------------------------------------------------------------------------------------------------------

function street(art, at) {
	const sky =
		art.box(0, 0, WIDTH, HEIGHT, { fill: art.gradient([[0, "#0F1214"], [0.55, "#151B1E"], [0.9, "#1D2B2E"]]) }) +
		art.ellipse(450, 420 + LOWER, 620, 210, { fill: art.glow(color.Accent, 0.26) });
	const stars = [...Array(34).keys()]
		.map((i) => art.circle((i * 263.7 + 31) % WIDTH, (i * 97.3 + 14) % 300, 0.6 + (i % 3) * 0.3, { fill: "#C9D6DA", opacity: 0.12 + (i % 5) * 0.06 }))
		.join("");
	const far = [[40, 60, 34], [150, 74, 28], [262, 52, 40], [352, 60, 26], [470, 70, 34], [580, 54, 28], [668, 66, 38], [786, 78, 30]]
		.map(([x, w, h]) => house(art, x, 414, w, h, { wall: "#1C2529", roof: "#182024", lights: [[w * 0.3, 10, x % 4 === 0], [w * 0.62, 10, x % 3 === 0]] }))
		.join("");

	/** Everything on the ground sways a little when the tornado passes, and is shaken by the earthquake. */
	const sways = (content, x, much) =>
		art.move(content, {
			around: [x, 424],
			rotate: [0, [at.tornado + 0.6, much, Slow], [at.tornado + 2, -much * 0.7, Slow], [at.tornado + 3.2, 0, Slow], ...tremble(at.quake, much * 0.35, 3)],
		});
	const near =
		sways(house(art, 46, 424, 104, 74, { wall: "#273136", roof: "#1B2226", lights: [[20, 18, true], [70, 18, false], [20, 44, false], [70, 44, true]] }), 98, 0.8) +
		sways(house(art, 752, 424, 112, 66, { wall: "#2A3034", roof: "#1E2427", lights: [[22, 20, false], [50, 20, true], [80, 20, true]] }), 808, -0.8) +
		sways(tree(art, 196, 426, 0.92, "#1F3431"), 196, 5) +
		sways(tree(art, 706, 426, 1.05, "#1E312F"), 706, 5) +
		sways(tree(art, 14, 428, 0.8, "#1C2E2C"), 14, 4) +
		sways(tree(art, 886, 428, 0.86, "#1D302D"), 886, 4);
	const ground =
		art.box(0, 418, WIDTH, 70, { fill: art.gradient([[0, "#1D2628"], [1, "#141A1C"]]) }) +
		art.box(0, 432, WIDTH, 26, { fill: "#15191C" }) +
		[...Array(16).keys()].map((i) => art.box(14 + i * 60, 444.2, 26, 1.8, { radius: 0.9, fill: "#3A4349" })).join("");

	return sky + stars + art.group(art.move(far + near + ground + crack(art, at.quake) + people(art, at) + ring(art, at.quake), { x: [0, ...tremble(at.quake, 5, 2.5)], y: [0, ...tremble(at.quake + 0.02, 3, 2.5)] }) + tornado(art, at.tornado), { y: LOWER });
}

/** Shaking that dies away. */
function tremble(from, much, seconds) {
	const steps = Math.round(seconds / 0.07);
	return [...Array(steps + 1).keys()].map((i) => {
		const left = 1 - i / steps;
		return [from + i * 0.07, i === steps ? 0 : much * left ** 1.5 * Math.sin(i * 2.4) * (0.75 + 0.25 * Math.cos(i * 1.7)), 0.07];
	});
}

function crack(art, from) {
	const line = "M450 462l-22 -7l-30 5l-26 -10l-34 4l-28 -9l-40 3";
	const other = "M450 462l26 -9l24 6l34 -11l30 5l36 -8l44 4";
	const draw = [0, [from + 0.15, 1, { speed: 9, bounce: 0 }]];
	const opacity = [0, [from + 0.1, 1, Step], [from + 2.9, 0, 0.8]];
	const cut = (d, width, stroke) => `<path d="${d}" pathLength="1" stroke-dasharray="1 1" fill="none" stroke="${stroke}" stroke-width="${width}" stroke-linejoin="round"/>`;
	return art.move(art.move(cut(line, 7, "#07090A") + cut(other, 7, "#07090A") + cut(line, 1.6, color.Accent) + cut(other, 1.6, color.Accent), { draw }), { opacity });
}

/** Three rings that spread over the ground. */
function ring(art, from) {
	return [0, 0.28, 0.56]
		.map((later) =>
			art.move(art.ellipse(0, 0, 100, 17, { stroke: color.Accent, width: 2 }), {
				x: [450],
				y: [456],
				scale: [0.05, [from + later, 5, 1.7], [from + later + 1.8, 0.05, Step]],
				opacity: [0, [from + later, 0.7, Step], [from + later + 0.1, 0, 1.6]],
			}),
		)
		.join("");
}

function people(art, at) {
	const { Ada, Alan, Grace, Me } = person;
	const shadow = (x, y = GROUND + 1) => art.ellipse(x, y, 17, 3, { fill: "#07090A", opacity: 0.5 });
	const puff = (x, from) =>
		art.move(art.circle(0, 0, 20, { stroke: color.Accent, width: 2.5 }), {
			x: [x],
			y: [GROUND - 28],
			scale: [0.4, [from, 2.1, { speed: 9, bounce: 0 }], [from + 1, 0.4, Step]],
			opacity: [0, [from, 0.9, Step], [from + 0.02, 0, 0.45]],
		});
	/** Falls over and gets up again. */
	const falls = (side, later) => [0, [at.quake + 0.35 + later, 86 * side, { speed: 11, bounce: 0.35 }], [at.quake + 2.3 + later, 0, { speed: 10, bounce: 0.2 }]];

	// Ada is thrown out, and joins again at the end.
	const ada = art.move(figure(art, 0, 0, Ada), {
		around: [0, -28],
		x: [282, [at.kick, 40, 0.75], [at.kick + 1.2, 282, Step]],
		y: [GROUND, [at.kick, GROUND - 330, { speed: 5.5, bounce: 0 }], [at.kick + 1.2, GROUND, Step]],
		rotate: [0, [at.kick, -420, 0.75], [at.kick + 1.2, 0, Step]],
		scale: [1, [at.kick + 1.2, 0, Step], [at.back, 1, Pop]],
		opacity: [1, [at.kick + 0.35, 0, 0.35], [at.back, 1, Step]],
	});

	// Alan is lifted by the tornado and carried around it.
	const orbit = { x: [600], y: [GROUND], rotate: [0] };
	const turns = 22;
	for (let i = 1; i <= turns; i++) {
		const part = i / turns;
		const angle = part * Math.PI * 5;
		const middle = 250 + 330 * Math.min(part * 1.12, 1);
		const wide = 40 + 60 * Math.sin(part * Math.PI);
		const time = at.tornado + 0.75 + (i - 1) * 0.115;
		orbit.x.push([time, i === turns ? 600 : middle + Math.cos(angle) * wide, 0.115]);
		orbit.y.push([time, i === turns ? GROUND : GROUND - 165 * Math.sin(part * Math.PI) ** 0.8, 0.115]);
		orbit.rotate.push([time, i === turns ? 720 : part * 700, 0.115]);
	}
	const alan = art.move(art.move(figure(art, 0, 0, Alan), { around: [0, -28], ...orbit }), { around: [600, GROUND], rotate: falls(-1, 0.1) });
	const grace = art.move(figure(art, 684, GROUND, Grace), { around: [684, GROUND], rotate: falls(1, 0.25) });
	const me = figure(art, 450, GROUND, Me);

	// They come up from the middle to both sides.
	const clones = [...Array(12).keys()].map((i) => {
		const step = Math.floor(i / 2) + 1;
		const x = 450 + (i % 2 ? 1 : -1) * step * 39;
		const from = at.clones + 0.07 * i;
		const bounce = [0, [0, -5, 0.25], [0.25, 0, 0.25], [0.5, -5, 0.25], [0.75, 0, 0.25]];
		const dancer = art.move(figure(art, 0, 0, Me, { dance: 1 }), { seconds: 1, y: bounce });
		return art.move(shadow(0, 1) + dancer, {
			x: [x],
			y: [GROUND + (step % 2 ? 7 : 0)],
			scale: [0, [from, 1, Pop], [at.cleared + 0.03 * i, 0, Close]],
		});
	});
	const others = shadow(600) + shadow(684) + alan + grace;
	return puff(282, at.kick) + puff(282, at.back) + ada + art.move(others, { opacity: [1, [at.clones - 0.1, 0.25, Fade], [at.cleared + 0.3, 1, Fade]] }) + clones.filter((_, i) => Math.floor(i / 2) % 2).join("") + shadow(450) + me + clones.filter((_, i) => !(Math.floor(i / 2) % 2)).join("");
}

/** A wide funnel out of rings that turn, each swaying a little later than the one above it. */
function tornado(art, from) {
	const count = 14;
	const top = 122;
	let bands = "";
	for (let i = 0; i < count; i++) {
		const part = i / (count - 1);
		const y = top + (GROUND - 4 - top) * part;
		const wide = 26 + 136 * (1 - part) ** 1.7;
		const tall = wide * 0.2 + 5;
		const tone = mix("#39464B", "#6A665E", part);
		const turn = 0.62 + 0.5 * (1 - part);
		const spin = (radius, dash, stroke, width, opacity) =>
			art.move(
				`<ellipse cx="0" cy="0" rx="${(wide * radius).toFixed(1)}" ry="${(tall * radius).toFixed(1)}" pathLength="1" fill="none" stroke="${stroke}" stroke-width="${width}" stroke-dasharray="${dash}" stroke-linecap="round" opacity="${opacity}"/>`,
				{ seconds: turn, draw: [1, [0, 2, turn]] },
			);
		const band =
			art.ellipse(0, 0, wide, tall + 9, { fill: art.gradient([[0, mix(tone, "#0B0E10", 0.62), 0.6], [0.35, tone, 0.62], [1, mix(tone, "#0B0E10", 0.45), 0.6]], { across: true }) }) +
			spin(0.95, ".28 .72", "#A9BCC0", 1.6, 0.4) +
			spin(0.72, ".2 .3 .14 .36", "#D3DEDF", 1.1, 0.28) +
			(i % 4 === 1 ? spin(1.02, ".1 .9", color.Accent, 2, 0.7) : "");
		const sway = 3 + 11 * part;
		const phase = -part * 1.1;
		const wave = [Math.sin(phase * 6) * sway];
		for (let step = 1; step <= 8; step++) wave.push([(step - 1) * 0.2, Math.sin(phase * 6 + (step / 8) * 2 * Math.PI) * sway, 0.2]);
		bands += art.group(art.move(band, { seconds: 1.6, x: wave }), { y });
	}
	const dust = [-1, 1]
		.map((side) => art.move(art.ellipse(side * 34, GROUND - 4, 46, 11, { fill: "#7A7468", opacity: 0.34 }), { seconds: 0.9, x: [0, [0, side * 9, 0.45], [0.45, 0, 0.45]] }))
		.join("");
	const debris = [[96, 270, 0], [70, 330, 0.4], [126, 205, 0.7], [54, 390, 0.2], [104, 230, 0.85]]
		.map(([wide, y, later]) => {
			const seconds = 1.15 + later * 0.4;
			const [xs, ys] = [[], []];
			for (let step = 0; step <= 12; step++) {
				const angle = (step / 12 + later) * 2 * Math.PI;
				const [x, up] = [Math.cos(angle) * wide, y + Math.sin(angle) * wide * 0.2];
				if (step === 0) xs.push(x), ys.push(up);
				else xs.push([((step - 1) * seconds) / 12, x, seconds / 12]), ys.push([((step - 1) * seconds) / 12, up, seconds / 12]);
			}
			return art.move(art.box(-4, -3, 8, 6, { radius: 1, fill: later > 0.5 ? "#8A6A4C" : "#3E4A50" }), { seconds, x: xs, y: ys, rotate: [0, [0, 360, seconds]] });
		})
		.join("");
	const cloud = [[0, 0, 300, 44], [-150, 6, 190, 30], [160, 4, 200, 32], [-50, -8, 170, 26], [70, 14, 180, 28]]
		.map(([x, y, rx, ry]) => art.ellipse(x, 116 + y, rx, ry, { fill: art.glow("#3D4B50", 0.8) }))
		.join("");
	return art.move(cloud + dust + bands + debris, {
		around: [0, 112],
		x: [210, [from, 610, 3.8]],
		scaleY: [0.1, [from, 1, { speed: 6, bounce: 0.05 }], [from + 3.1, 0.1, { speed: 5, bounce: 0 }]],
		opacity: [0, [from, 1, 0.5], [from + 3.2, 0, 0.7]],
	});
}
