// The header of each page: its name typed into the command bar, and a small scene that belongs to it. There is nothing
// small to read on it, because a phone shows it at 40% of its size.
//
// A scene draws into a space of 270 by 116. Its movement repeats after SECONDS and rests for most of that time. The
// name is only typed once.

import { Drawing, color, measure, mix } from "./kit.mjs";
import { Close, Fade, Glide, Heavy, Open, Pop, Press, Size, Slow, Step } from "./motion.mjs";
import { avatar, button, figure, key, person, playerChip, toast, toggle } from "./parts.mjs";

const [WIDTH, HEIGHT] = [900, 148];
const SECONDS = 9;
const { Accent, Danger, Hover, Line, Pressed, Raised, Secondary, Selected, Success, Text, Warning } = color;
const { Ada, Alan, Grace, Me } = person;

// Small pieces ----------------------------------------------------------------------------------------------------

const sans = (art, text, x, y, options = {}) => art.text(text, { x, y, size: 13, weight: 500, ...options });
const mono = (art, text, x, y, options = {}) => art.text(text, { x, y, size: 12, font: "mono", ...options });
/** A line of the interface with something in it. */
const row = (art, x, y, width, content = "", { height = 30, fill = Raised, line = Line } = {}) =>
	art.surface(x, y, width, height, { radius: 8, fill, line }) + content;
const window = (art, x, y, width, height) => art.surface(x, y, width, height, { radius: 10, fill: color.Base });
/** A line that draws itself when `drawn` goes to 1. */
const stroke = (art, d, drawn, { tone = Accent, width = 2 } = {}) =>
	art.move(`<path d="${d}" pathLength="1" stroke-dasharray="1 1" fill="none" stroke="${tone}" stroke-width="${width}" stroke-linejoin="round"/>`, { draw: drawn });
const tick = (art, x, y, from, tone = Success) => stroke(art, `M${x - 5} ${y + 0.5}l3.6 3.6l6.6 -7.8`, [0, [from, 1, { speed: 13, bounce: 0 }], [SECONDS - 0.4, 0, Step]], { tone, width: 1.8 });
/** Comes in at a time and leaves shortly before the end. */
const pops = (art, content, from, around, preset = Pop) =>
	art.move(content, { around, opacity: [0, [from, 1, Fade], [SECONDS - 0.5, 0, Close]], scale: [0.7, [from, 1, preset], [SECONDS - 0.2, 0.7, Step]] });
const falls = (art, content, from, height = 40, preset = Open) =>
	art.move(content, { opacity: [0, [from, 1, Fade], [SECONDS - 0.5, 0, Close]], y: [-height, [from, 0, preset], [SECONDS - 0.2, -height, Step]] });
/** Bars instead of words. */
const words = (art, x, y, ...widths) =>
	widths.map((width, i) => art.box(x + widths.slice(0, i).reduce((sum, one) => sum + one + 6, 0), y, width, 5, { radius: 2.5, fill: i === 0 ? color.Faint : Pressed })).join("");

// Pages -----------------------------------------------------------------------------------------------------------

/** Name, icon, what a screen reader says about it, scene, and the moment that is shown when nothing may move (4 seconds if left out). */
const PAGES = {
	home: ["Home", "Prompt", "Everything about Keystone, from the first command to your own.", (art) => {
		// The stones of an arch, with the one in the middle that holds it last.
		let out = "";
		const [cx, cy, inner, outer] = [135, 112, 46, 78];
		const count = 7;
		const order = [0, 6, 1, 5, 2, 4, 3];
		for (let i = 0; i < count; i++) {
			const [a, b] = [i, i + 1].map((n) => Math.PI - (n * Math.PI) / count);
			const gap = 0.018;
			const middle = i === 3;
			const far = middle ? outer + 12 : outer;
			const near = middle ? inner - 5 : inner;
			const at = (angle, radius) => `${(cx + Math.cos(angle) * radius).toFixed(1)} ${(cy - Math.sin(angle) * radius).toFixed(1)}`;
			const stone = art.path(`M${at(a - gap, near)}L${at(a - gap, far)}L${at(b + gap, far)}L${at(b + gap, near)}z`, { fill: middle ? Accent : mix(Pressed, "#FFFFFF", i % 2 ? 0.03 : 0.08) });
			const from = middle ? 1.7 : 0.4 + order.indexOf(i) * 0.16;
			out += falls(art, stone, from, middle ? 70 : 30, middle ? Heavy : Open);
		}
		return out + art.box(20, 112, 230, 2, { radius: 1, fill: Line });
	}],

	"getting-started": ["Getting started", "Play", "From an empty place to your first command.", (art) => {
		const line = (name, x, y, icon, tone = Secondary) => art.icon(icon, x, y, 14, tone) + sans(art, name, x + 14, y + 4.5, { size: 12.5 });
		return (
			window(art, 10, 6, 250, 104) +
			line("Workspace", 32, 28, "Server") +
			line("ServerScriptService", 32, 54, "Server") +
			falls(art, art.box(38, 67, 212, 30, { radius: 7, fill: Selected }) + line("Keystone", 58, 82, "Prompt", Accent), 0.8, 46, Heavy) +
			tick(art, 234, 82, 1.5)
		);
	}],

	settings: ["Settings", "Gear", "Change how Keystone works, in Config or while you play.", (art) => {
		const on = (from) => [0, [from, 1, Glide], [from + 5, 0, Glide]];
		const lines = [["Anti-cheat", on(0.9)], ["Replays", [1]], ["Screen shake", on(1.6)]];
		return lines.map(([name, track], i) => row(art, 14, 6 + i * 36, 242, sans(art, name, 28, 25.7 + i * 36) + toggle(art, 210, 21 + i * 36, track), { height: 31 })).join("");
	}],

	"roles-and-permissions": ["Roles and permissions", "Key", "Choose your staff, and what each of them may do.", (art) => {
		const badge = (name, tone, x, y) => {
			const width = measure(name, { size: 12.5, weight: 600 }) + 32;
			return [art.box(x, y - 12, width, 24, { radius: 12, fill: mix(color.Base, tone, 0.24) }) + art.circle(x + 13, y, 3.5, { fill: tone }) + sans(art, name, x + 22, y + 4.4, { size: 12.5, weight: 600 }), width];
		};
		const [admin, width] = badge("Admin", Danger, 0, 0);
		const one = (look, name, y) => row(art, 14, y, 242, avatar(art, 38, y + 23, 30, look) + sans(art, name, 62, y + 27.5, { size: 14, weight: 600 }), { height: 46 });
		return one(Grace, "Grace", 6) + badge("Moderator", "#8FA8E8", 148, 29)[0] + one(Ada, "Ada", 62) + art.group(falls(art, admin, 0.9, 74, Heavy), { x: 244 - width, y: 85 });
	}],

	troubleshooting: ["Troubleshooting", "Search", "What goes wrong most often, and how to put it right.", (art) => {
		const checks = [["Commands", 0.7], ["Roles are saved", 1.2], ["Config", 2.6]];
		return checks
			.map(([name, from], i) => {
				const y = 6 + i * 36;
				const wrong = i === 2 ? art.move(art.icon("Warning", 236, y + 15.5, 15, Warning), { around: [236, y + 15.5], opacity: [0, [1.6, 1, Fade], [2.5, 0, Close]], scale: [0.6, [1.6, 1, Pop], [2.7, 0.6, Step]] }) : "";
				return row(art, 14, y, 242, sans(art, name, 28, y + 20) + wrong + tick(art, 236, y + 15.5, from), { height: 31 });
			})
			.join("");
	}],

	"command-bar": ["Command bar", "Prompt", "Type what you want. It finishes the words for you.", (art) => {
		const y = [0, [1, 34, Glide], [1.7, 68, Glide], [2.8, 34, Glide], [3.5, 0, Glide]];
		const about = [96, 128, 70];
		return (
			window(art, 10, 4, 250, 108) +
			art.move(art.box(15, 9, 240, 30, { radius: 7, fill: Selected }), { y }) +
			["kick", "kill", "jail"].map((name, i) => mono(art, name, 28, 28.3 + i * 34, { size: 13.5, weight: 500 }) + words(art, 86, 21.5 + i * 34, about[i])).join("") +
			art.move(key(art, "Enter", 208, 24)[0], { y })
		);
	}],

	panel: ["Panel", "Panel", "Everything Keystone can do, for clicking.", (art) => {
		const tabs = ["People", "List", "Shield", "Gear"];
		const y = [0, [1, 24, Glide], [2.6, 48, Glide], [4.4, 0, Glide]];
		const card = (x, top, width, height) => art.box(x, top, width, height, { radius: 6, fill: Raised });
		const page = (from, until, content) => art.move(content, { opacity: from === 0 ? [1, [until, 0, { speed: 80, bounce: 0 }], [4.4, 1, Fade]] : [0, [from, 1, Fade], [until, 0, { speed: 80, bounce: 0 }]], y: from === 0 ? [0, [until + 0.2, 8, Step], [4.4, 0, Open]] : [8, [from, 0, Open], [until + 0.2, 8, Step]] });
		return (
			window(art, 10, 4, 250, 108) +
			art.box(46, 5, 1, 106, { fill: Line }) +
			art.move(art.box(16, 10, 24, 22, { radius: 6, fill: Selected }), { y }) +
			tabs.map((name, i) => art.icon(name, 28, 21 + i * 24, 13, Text)).join("") +
			page(0, 1, [Ada, Alan, Grace].map((look, i) => card(56, 13 + i * 31, 194, 27) + avatar(art, 72, 26.5 + i * 31, 19, look) + words(art, 90, 24 + i * 31, 60, 34)).join("")) +
			page(1, 2.6, [0, 1, 2, 3].map((i) => card(56, 13 + i * 23.4, 194, 19) + words(art, 66, 20 + i * 23.4, [70, 46, 88, 58][i], [40, 80, 30, 52][i])).join("")) +
			page(2.6, 4.4, card(56, 13, 93, 42) + card(157, 13, 93, 42) + card(56, 63, 194, 41) + stroke(art, "M66 92l22 -8l20 4l24 -14l26 9l28 -12l26 6l26 -5", [0, [2.7, 1, { speed: 7, bounce: 0 }], [4.8, 0, Step]]) + words(art, 66, 24, 40) + words(art, 66, 38, 24) + words(art, 167, 24, 52) + words(art, 167, 38, 30))
		);
	}],

	"choosing-players": ["Choosing players", "People", "One person, a team, or everybody except somebody.", (art) => {
		const looks = [Ada, Me, Alan, Grace, { shirt: "#B0623D", skin: "#F2D7B6", hair: "#5B4A3A" }];
		const picks = [["me", [1]], ["ada,alan", [0, 2]], ["others", [0, 2, 3, 4]], ["all", [0, 1, 2, 3, 4]]];
		const spots = looks.map((look, i) => {
			const lit = picks.map(([, who]) => (who.includes(i) ? 1 : 0));
			const track = [lit[3], [0.8, lit[0], Fade], [2.3, lit[1], Fade], [3.8, lit[2], Fade], [5.3, lit[3], Fade]];
			const x = 34 + i * 50;
			const grown = track.map((step, n) => (n === 0 ? 0.9 + step * 0.1 : [step[0], 0.9 + step[1] * 0.1, Pop]));
			return art.move(art.circle(x, 40, 23, { stroke: Accent, width: 2.5 }), { opacity: track }) + art.move(avatar(art, x, 40, 36, look), { around: [x, 40], scale: grown, opacity: track.map((step, n) => (n === 0 ? 0.35 + step * 0.65 : [step[0], 0.35 + step[1] * 0.65, Fade])) });
		});
		const names = picks.map(([name], i) => {
			const text = mono(art, name, 135, 99.5, { size: 14, at: 0.5, fill: color.SyntaxSelector });
			const [from, until] = [0.8 + i * 1.5, 0.8 + (i + 1) * 1.5];
			return i === 3 ? art.move(text, { opacity: [1, [0.8, 0, Step], [from, 1, Fade]] }) : art.move(text, { opacity: [0, [from, 1, Fade], [until, 0, Step]] });
		});
		return spots.join("") + row(art, 75, 80, 120, "", { height: 29 }) + names.join("");
	}],

	moderation: ["Moderation", "Ban", "Warn, mute, kick, jail and ban, and how to take it back.", (art) => {
		const [chip, width] = playerChip(art, "Alan", Alan, 0, 0);
		const fall = 1.3;
		return (
			art.box(14, 98, 242, 2, { radius: 1, fill: Line }) +
			art.move(figure(art, 0, 0, Alan, { unit: 13 }), {
				around: [0, -34], x: [70, [fall, 230, 0.8], [6.5, 70, Step]], y: [98, [fall, -20, { speed: 5, bounce: 0 }], [6.5, 98, Step]],
				rotate: [0, [fall, 400, 0.8], [6.5, 0, Step]], opacity: [1, [fall + 0.4, 0, 0.3], [6.5, 1, 0.4]],
			}) +
			art.move(art.circle(70, 62, 20, { stroke: Danger, width: 2.5 }), { around: [70, 62], scale: [0.5, [fall, 1.9, { speed: 9, bounce: 0 }], [4, 0.5, Step]], opacity: [0, [fall, 0.9, Step], [fall + 0.02, 0, 0.5]] }) +
			art.group(art.move(toast(art, ["Kicked Alan."], { width: 150, drawn: [0, [fall + 0.3, 1, { speed: 13, bounce: 0 }], [7, 0, Step]] }), { opacity: [0, [fall + 0.15, 1, Fade], [6, 0, Close]], x: [40, [fall + 0.15, 0, Open], [6.6, 40, Step]] }), { x: 110, y: 30 })
		);
	}],

	"reports-and-replays": ["Reports and replays", "Flag", "Players tell you what happened, and a replay shows it.", (art) => {
		const path = "M30 62c28 -40 52 -40 78 -14s44 18 62 -8s44 -26 66 4";
		const points = [[30, 62], [52, 38], [74, 31], [92, 36], [108, 48], [126, 58], [146, 58], [170, 40], [190, 27], [212, 29], [236, 44]];
		const [xs, ys] = [[points[0][0]], [points[0][1]]];
		const each = 0.42;
		points.slice(1).forEach(([x, y], i) => (xs.push([0.8 + i * each, x, each]), ys.push([0.8 + i * each, y, each])));
		xs.push([7.8, 30, Glide]);
		ys.push([7.8, 62, Glide]);
		const long = (points.length - 1) * each;
		return (
			`<path d="${path}" fill="none" stroke="${Pressed}" stroke-width="2.5" stroke-dasharray="1 7" stroke-linecap="round"/>` +
			stroke(art, path, [0, [0.8, 1, long], [7.8, 0, Glide]], { width: 2.5 }) +
			art.move(art.circle(0, 0, 12, { fill: Accent, opacity: 0.22 }) + avatar(art, 0, 0, 18, Ada), { x: xs, y: ys }) +
			row(art, 14, 80, 242, art.icon("Play", 32, 95.5, 14, Text) + art.box(50, 94, 190, 3, { radius: 1.5, fill: Pressed }) + art.move(art.box(50, 94, 190, 3, { radius: 1.5, fill: Accent }), { around: [50, 0], scaleX: [0, [0.8, 1, long], [7.8, 0, Glide]] }) + art.box(148, 89, 2, 13, { radius: 1, fill: Danger }) + art.move(art.circle(50, 95.5, 5.5, { fill: Text }), { x: [0, [0.8, 190, long], [7.8, 0, Glide]] }), { height: 31 })
		);
	}],

	"disasters-and-effects": ["Disasters and effects", "Bolt", "Nukes, tornadoes, earthquakes, weather and fireworks.", (art) => {
		const rings = [0, 0.3, 0.6].map((later) => art.move(art.ellipse(0, 0, 100, 25, { stroke: Accent, width: 2 }), { x: [135], y: [80], scale: [0.05, [0.9 + later, 1.3, 1.9], [4, 0.05, Step]], opacity: [0, [0.9 + later, 0.9, Step], [0.95 + later, 0, 1.7]] }));
		const shake = (much) => [0, ...[...Array(22).keys()].map((i) => [0.95 + i * 0.07, i === 21 ? 0 : much * (1 - i / 21) * Math.sin(i * 2.4), 0.07])];
		const block = (x, y, width, height, tone) => art.move(art.box(x, y - height, width, height, { radius: 3, fill: tone }) + [0, 1].map((i) => art.box(x + 6 + i * (width - 20), y - height + 8, 8, 8, { radius: 1.5, fill: i ? "#D9A548" : "#33404A" })).join(""), { around: [x + width / 2, y], rotate: shake(x < 135 ? 5 : -5) });
		return art.ellipse(135, 80, 130, 30, { fill: art.glow(Accent, 0.3) }) + block(24, 82, 40, 48, "#2A3439") + block(206, 82, 42, 40, "#2A3439") + rings.join("") + stroke(art, "M135 80l-16 -5l-15 6l-18 -7l-20 4M135 80l18 6l14 -8l20 7l20 -4", [0, [1, 1, { speed: 9, bounce: 0 }], [6.5, 0, { speed: 9, bounce: 0 }]]) + art.move(art.circle(135, 80, 5, { fill: Text }), { around: [135, 80], y: [0], scale: [1, [0.85, 1.8, Press], [1.1, 1, Slow]] });
	}],

	"tools-clones-and-bots": ["Tools, clones and bots", "Person", "Gadgets to hand out, dancing clones, and bots that walk.", (art) => {
		const spots = [[-96, 0], [-64, 6], [-32, 0], [32, 0], [64, 6], [96, 0]];
		const order = [2, 3, 1, 4, 0, 5];
		const clones = spots.map(([x, y], i) => {
			const from = 0.8 + order.indexOf(i) * 0.11;
			const bounce = [0, [0, -4, 0.25], [0.25, 0, 0.25], [0.5, -4, 0.25], [0.75, 0, 0.25]];
			return art.move(art.move(figure(art, 0, 0, Me, { unit: 11, dance: 1 }), { seconds: 1, y: bounce }), { x: [135 + x], y: [100 + y], scale: [0, [from, 1, Pop], [6.4 + order.indexOf(i) * 0.05, 0, Close]] });
		});
		return art.box(14, 100, 242, 2, { radius: 1, fill: Line }) + clones.join("") + figure(art, 135, 102, Me, { unit: 13 });
	}],

	games: ["Games", "Flag", "Hide and seek, tag and races, without building anything.", (art) => {
		const lanes = [[Ada, 25, 3.0], [Me, 61, 2.55], [Alan, 97, 3.35]];
		const flag = [...Array(24).keys()].map((i) => art.box(228 + (i % 2) * 7, 5 + Math.floor(i / 2) * 9, 7, 9, { fill: (i + Math.floor(i / 2)) % 2 ? "#E6EAEC" : "#2A3136" })).join("");
		const runners = lanes.map(([look, y, long], i) => {
			const bounce = [0, [0, -4, 0.11], [0.11, 0, 0.11]];
			return art.move(art.move(avatar(art, 0, 0, 26, look), { seconds: 0.22, y: bounce }), { x: [28, [0.9, 212, long], [7.6, 28, Glide]], y: [y] });
		});
		const win = art.move(art.icon("Check", 252, 61, 14, Success), { around: [252, 61], opacity: [0, [3.45, 1, Fade], [7.4, 0, Close]], scale: [0.4, [3.45, 1, Pop], [7.7, 0.4, Step]] });
		return [0, 1, 2].map((i) => art.box(14, 8 + i * 36, 206, 32, { radius: 8, fill: Hover })).join("") + flag + runners.join("") + win;
	}],

	"films-and-photos": ["Films and photos", "Camera", "The camera flies along points that you set, and photo mode stops the moment.", (art) => {
		// Around somebody in the middle, always turned towards them.
		const [middle, wide, tall] = [[135, 62], 104, 40];
		const spots = [...Array(17).keys()].map((i) => {
			const turn = Math.PI * (0.9 + i * 0.075);
			return [middle[0] + Math.cos(turn) * wide, middle[1] - 6 - Math.sin(turn) * tall];
		});
		const way = `M${spots.map(([x, y]) => `${x.toFixed(1)} ${y.toFixed(1)}`).join("L")}`;
		const each = 0.25;
		const track = (list) => [list[0], ...list.slice(1).map((value, i) => [1.2 + i * each, value, each]), [7.6, list[0], Glide]];
		const angles = spots.map(([x, y]) => (Math.atan2(middle[1] - y, middle[0] - x) * 180) / Math.PI);
		const camera = art.box(-9, -6, 13, 12, { radius: 3, fill: Text }) + `<path d="M5 0l7 -5v10z" fill="${Text}"/>`;
		const points = [0, 8, 16].map((i) => art.circle(spots[i][0], spots[i][1], 5, { fill: color.Base, stroke: Accent, width: 2 }));
		return (
			art.ellipse(middle[0], 100, 60, 9, { fill: art.glow(Accent, 0.25) }) + figure(art, middle[0], 100, Me, { unit: 13 }) +
			`<path d="${way}" fill="none" stroke="${Pressed}" stroke-width="2.5" stroke-dasharray="1 7" stroke-linecap="round"/>` +
			stroke(art, way, [0, [1.2, 1, each * 16], [7.6, 0, Glide]], { width: 2.5 }) + points.join("") +
			art.move(art.move(camera, { around: [0, 0], rotate: track(angles) }), { x: track(spots.map(([x]) => x)), y: track(spots.map(([, y]) => y)) })
		);
	}],

	automation: ["Automation", "Clock", "Put commands on a key, under one name, or on a clock.", (art) => {
		const box = (x, y, width, icon, name) => row(art, x, y, width, art.icon(icon, x + 17, y + 16, 14, Accent) + mono(art, name, x + 30, y + 20, { size: 12 }), { height: 32 });
		const wire = (d, from) => art.path(d, { stroke: Line, width: 2 }) + stroke(art, d, [0, [from, 1, 0.45], [6.6, 0, Fade]], { width: 2 });
		const lights = (from) => (content, around) => art.move(content, { around, scale: [1, [from, 1.07, Press], [from + 0.12, 1, Open]] });
		return (
			wire("M100 58h19v-36h19", 1) + wire("M100 58h38", 1) + wire("M100 58h19v36h19", 1) +
			lights(0.85)(row(art, 8, 40, 92, art.icon("Clock", 26, 58, 17, Accent) + sans(art, "20:00", 43, 62.7, { size: 14, weight: 600 }), { height: 36 }), [63, 58]) +
			lights(1.45)(box(138, 6, 122, "Prompt", "race"), [202, 22]) + lights(1.52)(box(138, 42, 122, "Prompt", "fireworks"), [202, 58]) + lights(1.59)(box(138, 78, 122, "Prompt", "clearclones"), [202, 94])
		);
	}],

	"look-and-feel": ["Look and feel", "Eye", "Themes, sounds, capes, phones and calmer movement.", (art) => {
		const themes = [
			["Graphite", color.Base, Raised, Accent, Text, Line],
			["Paper", "#F6F7F7", "#FFFFFF", "#0C7269", "#1A1F22", "#D0D6D9"],
			["Terminal", "#14100A", "#1E180F", "#FFE2A8", "#FFC45C", "#54421F"],
		];
		const x = [0, [1.2, 84, Glide], [2.9, 168, Glide], [4.8, 0, Glide]];
		return (
			themes
				.map(([name, base, raised, accent, text, line], i) => {
					const left = 20 + i * 84;
					return art.surface(left, 14, 62, 72, { radius: 8, fill: base, line }) + art.box(left + 7, 21, 48, 14, { radius: 4, fill: raised }) + art.box(left + 11, 26.5, 14, 3, { radius: 1.5, fill: accent }) + art.box(left + 28, 26.5, 18, 3, { radius: 1.5, fill: text }) + art.box(left + 7, 42, 48, 9, { radius: 3, fill: mix(base, accent, 0.28) }) + [57, 67, 76].map((y, n) => art.box(left + 11, y, [34, 26, 38][n], 3, { radius: 1.5, fill: mix(base, text, 0.35) })).join("") + sans(art, name, left + 31, 105, { size: 12, at: 0.5, fill: Secondary });
				})
				.join("") + art.move(art.box(15, 9, 72, 82, { radius: 12, stroke: Accent, width: 2.5 }), { x })
		);
	}],

	"discord-alerts": ["Discord alerts", "Chat", "A message in your Discord server when something happens.", (art) => {
		const message = (y, tone, name, from) => art.group(pops(art, art.surface(0, 0, 214, 46, { radius: 8, fill: Raised }) + art.box(0.5, 6, 3.5, 34, { radius: 1.75, fill: tone }) + sans(art, name, 16, 19.5, { weight: 600 }) + words(art, 16, 29, 50, 84), from, [0, 23], Open), { x: 48, y });
		return art.circle(26, 24, 13, { fill: Selected }) + art.icon("Prompt", 26, 24, 14, Accent) + art.move(art.circle(36, 14, 4.5, { fill: Danger }), { around: [36, 14], scale: [0, [1.1, 1, Pop], [8.4, 0, Close]] }) + message(6, Danger, "Ban", 0.8) + message(62, Warning, "Report", 2.2);
	}],

	"anti-cheat": ["Anti-cheat", "Shield", "What it can do for you, and what it can't.", (art) => {
		// Somebody walks, is suddenly elsewhere, and is put back.
		const place = { x: [40, [0.6, 104, 1.1], [1.8, 214, Step], [2.7, 104, Glide], [3.6, 150, 1.2], [7.6, 40, 1]], y: [92, [1.8, 60, Step], [2.7, 92, Glide]] };
		return (
			art.box(14, 92, 242, 2, { radius: 1, fill: Line }) + art.box(186, 60, 56, 6, { radius: 3, fill: Pressed }) +
			`<path d="M104 58Q150 6 208 26" fill="none" stroke="${Pressed}" stroke-width="2" stroke-dasharray="4 5" stroke-linecap="round"/>` +
			art.move(`<path d="M104 58Q150 6 208 26" fill="none" stroke="${Danger}" stroke-width="2.5" stroke-dasharray="4 5" stroke-linecap="round"/>`, { opacity: [0, [1.8, 1, Step], [3.1, 0, 0.5]] }) +
			art.move(figure(art, 0, 0, Grace, { unit: 9.5 }), place) +
			art.move(art.circle(0, 0, 15, { fill: mix(color.Base, Danger, 0.25) }) + art.icon("Shield", 0, 0, 17, Danger), { x: [150], y: [40], scale: [0, [2, 1, Pop], [3.3, 0, Close]] })
		);
	}, 2.4],

	"guarding-your-remotes": ["Guarding your remotes", "Lock", "Check what a client sends before your script believes it.", (art) => {
		const packet = (y, from, good) => {
			const x = good ? [24, [from, 226, 1.1], [from + 1.4, 24, Step]] : [24, [from, 120, 0.55], [from + 0.55, 66, { speed: 9, bounce: 0.2 }], [from + 1.8, 24, Step]];
			const drop = good ? [y] : [y, [from + 0.55, y + 40, { speed: 5, bounce: 0 }], [from + 1.8, y, Step]];
			return art.move(art.box(-9, -6, 18, 12, { radius: 3.5, fill: good ? Accent : Danger }), { x, y: drop, rotate: good ? [0] : [0, [from + 0.55, -140, 0.8], [from + 1.8, 0, Step]], opacity: good ? [0, [from, 1, 0.15], [from + 0.95, 0, 0.15]] : [0, [from, 1, 0.15], [from + 0.85, 0, 0.4]] });
		};
		return (
			[30, 58, 86].map((y) => art.box(22, y - 0.75, 210, 1.5, { fill: Line })).join("") + art.icon("Person", 14, 58, 16) + art.icon("Server", 250, 58, 20, Text) +
			packet(30, 0.7, true) + packet(86, 1.3, true) + packet(58, 1.9, false) + packet(30, 3.2, true) + packet(58, 3.7, true) +
			art.move(art.circle(135, 58, 24, { fill: mix(color.Base, Accent, 0.16) }) + art.circle(135, 58, 24, { stroke: Accent, width: 2 }) + art.icon("Shield", 135, 58, 24, Accent), { around: [135, 58], scale: [1, [2.4, 1.14, Press], [2.52, 1, Pop]] })
		);
	}],

	"scripting-api": ["Scripting API", "Code", "Every function that your own server scripts can call.", (art) => {
		const letters = (parts, x, y, from) => {
			let place = 0;
			return parts.map(([text, tone]) => [...text].map((letter) => {
				const drawn = letter === " " ? "" : art.show(mono(art, letter, x + place * 7.2, y, { fill: tone }), from + place * 0.035, SECONDS - 0.4);
				place++;
				return drawn;
			}).join("")).join("");
		};
		const [plain, name, value] = [Secondary, Accent, color.SyntaxValue];
		return (
			window(art, 4, 6, 262, 104) + [1, 2, 3].map((line) => mono(art, String(line), 20, 34 + (line - 1) * 26, { size: 11, fill: color.Faint, at: 0.5 })).join("") +
			letters([["if ", color.SyntaxSelector], ["Keystone.", plain], ["HasPermission", name], ["(", plain]], 34, 34, 0.7) +
			letters([["player, ", plain], ['"kick"', value], [")", plain], [" then", color.SyntaxSelector]], 48, 60, 1.75) +
			letters([["door", plain], [":", plain], ["Open", name], ["()", plain]], 48, 86, 2.35)
		);
	}],

	"adding-commands": ["Adding commands", "Plus", "A command of your own, with a short script.", (art) => {
		const line = (name, i, width) => mono(art, name, 30, 25.5 + i * 25, { size: 13 }) + words(art, 112, 19 + i * 25, width);
		const make = [0, [1.2, 25, Size], [7.6, 0, Size]];
		return (
			window(art, 10, 4, 250, 108) + line("bring", 0, 92) +
			art.move(art.box(15, 33.5, 240, 25, { radius: 7, fill: Selected }) + line("hello", 1, 70) + art.icon("Plus", 238, 46, 13, Accent), { opacity: [0, [1.35, 1, Fade], [7.4, 0, Close]], x: [-26, [1.35, 0, Open], [8, -26, Step]] }) +
			art.move(line("heal", 1, 112) + art.group(line("kick", 2, 84), { y: 0 }), { y: make })
		);
	}],

	dex: ["Dex", "Search", "See and change everything in the running server.", (art) => {
		const line = (name, icon, x, y, tone = Secondary) => art.icon(icon, x, y, 13, tone) + sans(art, name, x + 13, y + 4.3, { size: 12.5 });
		const [from, until] = [1, 7.4];
		const opens = (y) => art.move(art.icon("ChevronRight", 26, y, 11), { around: [26, y], rotate: [0, [from, 90, Open], [until, 0, Close]] });
		const child = (content, later) => art.move(content, { opacity: [0, [from + later, 1, Fade], [until, 0, Close]], y: [-10, [from + later, 0, Open], [until + 0.4, -10, Step]] });
		return (
			window(art, 10, 4, 250, 108) + opens(21) + line("Workspace", "Server", 44, 21) +
			child(line("Map", "Panel", 64, 44), 0.05) +
			child(art.move(art.box(50, 56, 204, 23, { radius: 6, fill: Selected }), { opacity: [0, [2.1, 1, Fade], [until, 0, Close]] }) + line("Baseplate", "Stop", 64, 67), 0.1) +
			art.move(art.icon("ChevronRight", 26, 44, 11) + line("Players", "People", 44, 44), { y: [0, [from, 46, { speed: 28, bounce: 0.2 }], [until, 0, Size]] })
		);
	}],

	"running-code": ["Running code", "Code", "Try Luau while the game is live, if you allow it.", (art) => {
		const press = 1.3;
		const [run, width] = button(art, "Run", 0, 0, { fill: color.Primary, tone: color.OnPrimary, line: undefined, height: 28 });
		return (
			window(art, 10, 4, 250, 108) + mono(art, "print", 26, 32, { fill: Accent, size: 13 }) + mono(art, "(", 65, 32, { size: 13, fill: Secondary }) + mono(art, "6 * 7", 73, 32, { size: 13, fill: color.SyntaxValue }) + mono(art, ")", 112, 32, { size: 13, fill: Secondary }) +
			art.group(art.move(run, { around: [width / 2, 14], scale: [1, [press, 0.9, Fade], [press + 0.1, 1, Open]] }), { x: 250 - width, y: 13 }) +
			art.box(11, 54, 248, 1, { fill: Line }) + art.icon("ChevronRight", 28, 78, 12, color.Faint) +
			falls(art, mono(art, "42", 42, 82.5, { size: 15, weight: 500 }), press + 0.25, -8) + tick(art, 238, 78, press + 0.35)
		);
	}],

	"how-it-works": ["How it works", "Server", "The server decides everything, and why that matters.", (art) => {
		const wire = (d) => art.path(d, { stroke: Line, width: 2 });
		const dot = (x, y, from, tone = Accent) => art.move(art.circle(0, 0, 5, { fill: tone }), { x: [x[0], [from, x[1], 0.6], [from + 0.8, x[0], Step]], y: [y[0], [from, y[1], 0.6], [from + 0.8, y[0], Step]], opacity: [0, [from, 1, 0.1], [from + 0.55, 0, 0.1]] });
		const screen = (x, y, look) => art.surface(x - 21, y - 15, 42, 30, { radius: 6, fill: Raised }) + avatar(art, x, y, 18, look);
		const pulse = 1.45;
		return (
			wire("M56 58H114") + wire("M156 50L212 24") + wire("M156 66L212 92") + screen(35, 58, Me) + screen(234, 24, Ada) + screen(234, 92, Alan) +
			art.move(art.circle(135, 58, 25, { fill: mix(color.Base, Accent, 0.16) }) + art.circle(135, 58, 25, { stroke: Accent, width: 2 }), { around: [135, 58], scale: [1, [pulse, 1.12, Press], [pulse + 0.14, 1, Open]] }) + art.icon("Server", 135, 58, 22, Text) +
			dot([60, 110], [58, 58], 0.85) + dot([158, 208], [49, 26], 2) + dot([158, 208], [67, 90], 2) +
			art.move(art.circle(154, 38, 9, { fill: Success }) + art.path("M150 38.3l2.7 2.7l5 -5.8", { stroke: color.Base, width: 1.8, cap: "round" }), { around: [154, 38], scale: [0, [pulse + 0.2, 1, Pop], [7, 0, Close]] })
		);
	}],

	"your-responsibilities": ["Your responsibilities", "Info", "It is your game. This is what comes with it.", (art) => {
		const lines = [["Roblox's rules", 0.8], ["Privacy", 1.3], ["Being fair", 1.8]];
		return lines
			.map(([name, from], i) => {
				const y = 6 + i * 36;
				const box = art.surface(26, y + 6.5, 18, 18, { radius: 5, fill: Pressed, line: color.Faint });
				const full = art.move(art.box(26, y + 6.5, 18, 18, { radius: 5, fill: Accent }), { around: [35, y + 15.5], scale: [0, [from, 1, Pop], [SECONDS - 0.4, 0, Close]] });
				return row(art, 14, y, 242, box + full + tick(art, 35, y + 15.2, from + 0.05, color.Base) + sans(art, name, 56, y + 20), { height: 31 });
			})
			.join("");
	}],

	contributing: ["Contributing", "Code", "Get the code, run the tests, and see what you made.", (art) => {
		const commit = (x, y, from, tone = Accent) => art.move(art.circle(x, y, 7, { fill: color.Base }) + art.circle(x, y, 7, { stroke: tone, width: 2.5 }), { around: [x, y], scale: [0, [from, 1, Pop], [SECONDS - 0.4, 0, Close]] });
		const until = SECONDS - 0.5;
		const goes = (d, from, long, tone) => stroke(art, d, [0, [from, 1, long], [until, 0, 0.3]], { tone, width: 2.5 });
		return (
			art.box(16, 81, 238, 2.5, { radius: 1.25, fill: Line }) + goes("M52 82C80 82 72 36 100 36H158C186 36 178 82 206 82", 0.8, 1.7, Accent) +
			[52, 128, 206].map((x, i) => (i === 2 ? "" : art.circle(x, 82, 7, { fill: color.Base }) + art.circle(x, 82, 7, { stroke: Secondary, width: 2.5 }))).join("") +
			commit(106, 36, 1.35) + commit(150, 36, 1.75) + commit(206, 82, 2.45, Success) + pops(art, art.circle(206, 54, 10, { fill: mix(color.Base, Success, 0.3) }) + art.path("M201.5 54.4l3.2 3.2l5.6 -6.6", { stroke: Success, width: 1.9, cap: "round" }), 2.7, [206, 54])
		);
	}],

	credits: ["Credits", "People", "The people and projects that Keystone stands on.", (art) => {
		// Layers that Keystone rests on.
		const wide = (name, y, width, from, last) => art.group(falls(art, art.surface(-width / 2, 0, width, 23, { radius: 6, fill: last ? Selected : Raised, line: last ? Accent : Line }) + sans(art, name, 0, 16, { size: 12.5, at: 0.5, weight: last ? 700 : 500, fill: last ? Text : Secondary }), from, 60, last ? Heavy : Open), { x: 135, y });
		return wide("Dex", 88, 236, 0.4) + wide("Flight", 62, 196, 0.7) + wide("Lumen", 36, 156, 1) + wide("Keystone", 10, 116, 1.5, true);
	}],

	"command-list": ["Command list", "List", "Every command, what it needs, and who may use it.", (art) => {
		const names = ["announce", "ban", "bring", "cape", "clone", "earthquake", "fireworks", "fly", "freeze", "goto", "heal", "kick", "mute", "nuke"];
		const list = names.map((name, i) => mono(art, name, 30, 26 + i * 25, { size: 13 }) + words(art, 128, 19.5 + i * 25, [70, 96, 60, 84, 104][i % 5])).join("");
		const y = [0, [1, -75, Slow], [2.6, -150, Slow], [4.2, -237, Slow], [7.2, 0, Slow]];
		const bar = y.map((step, i) => (i === 0 ? 0 : [step[0], (-step[1] / 237) * 56, Slow]));
		return window(art, 10, 4, 250, 108) + art.clip(art.move(list, { y }), 12, 8, 238, 100) + art.move(art.box(250, 12, 3, 36, { radius: 1.5, fill: color.Faint }), { y: bar });
	}],
};

function header(name, icon, line, scene, still = 4) {
	const art = new Drawing({ width: WIDTH, height: HEIGHT, seconds: SECONDS, still });
	const size = 33;
	const letter = size * 0.6001;
	const start = 87;
	const step = Math.min(0.055, 1.1 / name.length);
	// Typed once: from then on only the caret and the scene move.
	const typed = [...name]
		.map((one, i) => (one === " " ? "" : art.once(art.text(one, { x: start + i * letter, y: 85.5, size, font: "mono", weight: 500 }), { opacity: [0, [0.45 + i * step, 1, Step]] })))
		.join("");
	const blink = art.move(art.box(-1.5, 52, 3, 44, { radius: 1.5, fill: Accent }), { seconds: 1.1, opacity: [1, [0.45, 0.15, 0.2], [0.85, 1, 0.2]] });
	const caret = art.once(blink, { x: [start, ...[...name].map((_, i) => [0.45 + i * step, start + (i + 1) * letter + 1, Step])] });
	// The command bar's own icon is at the front already.
	const sign = icon === "Prompt" ? "" : art.icon(icon, 560, 74, 25, Accent);
	art.add(
		art.clip(
			art.box(0, 0, WIDTH, HEIGHT, { fill: art.gradient([[0, "#1A1E21"], [1, "#13171A"]]) }) +
				art.ellipse(745, 74, 330, 150, { fill: art.glow(Accent, 0.17) }) +
				art.surface(20, 37, 570, 74, { radius: 14, fill: Raised }) +
				art.icon("Prompt", 56, 74, 28, Accent) +
				typed +
				caret +
				art.once(sign, { around: [560, 74], opacity: [0, [0.6, 1, { speed: 12, bounce: 0 }]], scale: [0.6, [0.6, 1, Pop]] }) +
				art.group(scene(art), { x: 608, y: 16 }),
			0, 0, WIDTH, HEIGHT, 14,
		),
		art.surface(0, 0, WIDTH, HEIGHT, { radius: 14, fill: "none" }),
	);
	return art.svg(`${name}. ${line}`);
}

export const headers = Object.fromEntries(Object.entries(PAGES).map(([name, page]) => [`header-${name}`, () => header(...page)]));

/** The icon of a page on a small dark tile, for the list of pages beside the wiki. */
function tile(icon) {
	const art = new Drawing({ width: 22, height: 22, seconds: 1, still: 0 });
	art.add(art.box(0, 0, 22, 22, { radius: 6, fill: Raised }), art.icon(icon, 11, 11, 13, Accent));
	return art.svg("");
}

export const tiles = Object.fromEntries(Object.entries(PAGES).map(([name, [, icon]]) => [`tile-${name}`, () => tile(icon)]));
