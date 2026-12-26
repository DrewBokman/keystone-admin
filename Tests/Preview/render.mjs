#!/usr/bin/env node
// Paints a UI snapshot (Tests/Harness/Snapshot.luau) to PNG. See README.md for usage and approximations.
//
// The GUI becomes one SVG: absolute rectangles come from the layout engine, text lines from textlayout.luau, so
// nothing here measures or wraps. The browser only rasterises.

import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { createRequire } from "node:module";
import { basename, dirname, extname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { backdropHtml, keyboardSvg, topbarSvg } from "./backdrop.mjs";
import { load } from "./snapshot.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const TOPBAR = 58;

const escapeXml = (text) =>
	String(text).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const n = (value) => (Math.round(value * 1000) / 1000).toString();
const clamp = (value, low, high) => Math.min(Math.max(value, low), high);
const css = ([r, g, b]) => `rgb(${[r, g, b].map((c) => Math.round(clamp(c, 0, 1) * 255)).join(",")})`;
const multiply = (a, b) => [a[0] * b[0], a[1] * b[1], a[2] * b[2]];
const udim = (value, size, scale) => value.s * size + value.o * scale;

/** "rgb(1,2,3)" and "#abc" / "#aabbcc" as written in rich text attributes. */
function parseColor(text) {
	const rgb = /^\s*rgb\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)\s*$/i.exec(text ?? "");
	if (rgb) return rgb.slice(1).map((c) => Number(c) / 255);
	const hex = /^\s*#([0-9a-f]{6}|[0-9a-f]{3})\s*$/i.exec(text ?? "");
	if (!hex) return undefined;
	const digits = hex[1].length === 3 ? [...hex[1]].map((c) => c + c).join("") : hex[1];
	return [0, 2, 4].map((i) => parseInt(digits.slice(i, i + 2), 16) / 255);
}

/** Radius in GUI pixels for each UIBlur.Strength. Judged by eye from Roblox's announcement. */
const STRENGTHS = { Light: 8, Medium: 16, Heavy: 28 };

class Painter {
	constructor(options) {
		this.defs = [];
		this.blurs = [];
		this.ids = 0;
		this.warnings = new Map();
		this.options = options;
	}

	warn(message) {
		this.warnings.set(message, (this.warnings.get(message) ?? 0) + 1);
	}

	def(prefix, build) {
		const id = `${prefix}${++this.ids}`;
		this.defs.push(build(id));
		return id;
	}

	// Shapes ------------------------------------------------------------------------------------------------

	/** Corner radii [tl, tr, br, bl] of a node in pixels. Scale is relative to the shorter edge. */
	radii(node) {
		const corner = node.modifier("UICorner");
		if (!corner) return undefined;
		const short = Math.min(node.w, node.h);
		const all = corner.get("CornerRadius");
		return ["TopLeftRadius", "TopRightRadius", "BottomRightRadius", "BottomLeftRadius"].map((name) => {
			// The four corner properties shadow CornerRadius once they were set individually.
			const own = corner.get(name);
			const value = own && !(own.s === 0 && own.o === 8 && all) ? own : (all ?? own ?? { s: 0, o: 8 });
			return clamp(udim(value, short, node.scale), 0, short / 2);
		});
	}

	/** Rounded rectangle grown by `grow` on every side; `round` gives square corners a radius when growing. */
	shape(rect, radii, grow = 0, round = false) {
		const x = rect.x - grow;
		const y = rect.y - grow;
		const w = Math.max(rect.w + grow * 2, 0);
		const h = Math.max(rect.h + grow * 2, 0);
		const limit = Math.min(w, h) / 2;
		const [a, b, c, d] = (radii ?? [0, 0, 0, 0]).map((r) =>
			clamp(r > 0 || round ? r + grow : 0, 0, limit),
		);
		if (a + b + c + d === 0) return `M${n(x)} ${n(y)}h${n(w)}v${n(h)}h${n(-w)}z`;
		const arc = (r, dx, dy) => (r ? `a${n(r)} ${n(r)} 0 0 1 ${n(dx)} ${n(dy)}` : "");
		return (
			`M${n(x + a)} ${n(y)}h${n(w - a - b)}${arc(b, b, b)}v${n(h - b - c)}${arc(c, -c, c)}` +
			`h${n(-(w - c - d))}${arc(d, -d, -d)}v${n(-(h - d - a))}${arc(a, a, -a)}z`
		);
	}

	/** Backgrounds land on whole pixels, as Roblox draws them. Rotated ones keep their exact position. */
	snapped(node) {
		if (node.rotated) return { x: node.x, y: node.y, w: node.w, h: node.h };
		const x = Math.round(node.x);
		const y = Math.round(node.y);
		return { x, y, w: Math.round(node.x + node.w) - x, h: Math.round(node.y + node.h) - y };
	}

	/** SVG paint attribute for a colour, optionally modulated by a UIGradient spanning `rect`. */
	paint(attribute, color, gradient, rect) {
		if (!gradient || gradient.get("Enabled") === false) return `${attribute}="${css(color)}"`;
		const colors = gradient.get("Color") ?? [
			{ t: 0, v: [1, 1, 1] },
			{ t: 1, v: [1, 1, 1] },
		];
		const alphas = gradient.get("Transparency") ?? [
			{ t: 0, v: 0 },
			{ t: 1, v: 0 },
		];
		const sample = (points, time, mix) => {
			let index = points.findIndex((point) => point.t >= time);
			if (index <= 0) return mix(points[index < 0 ? points.length - 1 : 0], points[0], index < 0 ? 0 : 1);
			const [a, b] = [points[index - 1], points[index]];
			return mix(a, b, b.t === a.t ? 1 : (time - a.t) / (b.t - a.t));
		};
		const times = [...new Set([...colors, ...alphas].map((point) => point.t))].sort((a, b) => a - b);
		const stops = times
			.map((time) => {
				const c = sample(colors, time, (a, b, f) => a.v.map((v, i) => v + (b.v[i] - v) * f));
				const t = sample(alphas, time, (a, b, f) => a.v + (b.v - a.v) * f);
				return `<stop offset="${n(time)}" stop-color="${css(multiply(color, c))}" stop-opacity="${n(1 - t)}"/>`;
			})
			.join("");

		const offset = gradient.get("Offset") ?? [0, 0];
		const angle = gradient.get("Rotation") ?? 0;
		const scale = gradient.get("Scale") ?? 1;
		const cx = rect.x + rect.w / 2 + offset[0] * rect.w;
		const cy = rect.y + rect.h / 2 + offset[1] * rect.h;
		const spread = { Repeat: "repeat", Mirror: "reflect" }[gradient.get("TileMode")] ?? "pad";
		const common = `gradientUnits="userSpaceOnUse" spreadMethod="${spread}"`;
		const type = gradient.get("Type") ?? "Linear";
		const id = this.def("g", (id) => {
			if (type === "Radial" || type === "Elliptical") {
				const rx = (type === "Radial" ? (rect.w + rect.h) / 4 : rect.w / 2) * scale;
				const ry = (type === "Radial" ? (rect.w + rect.h) / 4 : rect.h / 2) * scale;
				const turn = type === "Radial" ? 0 : angle;
				return (
					`<radialGradient id="${id}" ${common} cx="0" cy="0" r="1" gradientTransform="translate(${n(cx)} ${n(cy)}) ` +
					`rotate(${n(turn)}) scale(${n(rx)} ${n(ry)})">${stops}</radialGradient>`
				);
			}
			if (type === "Conical") this.warn("Conical UIGradient is painted as a linear one");
			const radians = (angle * Math.PI) / 180;
			const [dx, dy] = [Math.cos(radians), Math.sin(radians)];
			const half = ((Math.abs(rect.w * dx) + Math.abs(rect.h * dy)) / 2) * scale;
			return (
				`<linearGradient id="${id}" ${common} x1="${n(cx - dx * half)}" y1="${n(cy - dy * half)}" ` +
				`x2="${n(cx + dx * half)}" y2="${n(cy + dy * half)}">${stops}</linearGradient>`
			);
		});
		return `${attribute}="url(#${id})"`;
	}

	blur(radius, rect) {
		if (radius <= 0) return "";
		const pad = radius * 2 + 2;
		const id = this.def(
			"f",
			(id) =>
				`<filter id="${id}" filterUnits="userSpaceOnUse" color-interpolation-filters="sRGB" x="${n(rect.x - pad)}" ` +
				`y="${n(rect.y - pad)}" width="${n(rect.w + pad * 2)}" height="${n(rect.h + pad * 2)}">` +
				`<feGaussianBlur stdDeviation="${n(radius / 2)}"/></filter>`,
		);
		return ` filter="url(#${id})"`;
	}

	clip(path) {
		return this.def("c", (id) => `<clipPath id="${id}"><path d="${path}"/></clipPath>`);
	}

	// Decorations -------------------------------------------------------------------------------------------

	shadows(node, inset) {
		const list = node
			.modifiers("UIShadow")
			.filter((s) => s.get("Enabled") !== false && (s.get("Inset") === true && s.get("Mode") !== "Text") === inset)
			.sort((a, b) => (a.get("ZIndex") ?? 0) - (b.get("ZIndex") ?? 0));
		const rect = this.snapped(node);
		const radii = this.radii(node);
		const short = Math.min(node.w, node.h);
		return list
			.map((shadow) => {
				const opacity = 1 - (shadow.get("Transparency") ?? 0);
				if (opacity <= 0) return "";
				const blur = Math.max(udim(shadow.get("BlurRadius") ?? { s: 0, o: 0 }, short, node.scale), 0);
				const offset = shadow.get("Offset") ?? { x: { s: 0, o: 0 }, y: { s: 0, o: 0 } };
				const spread = shadow.get("Spread") ?? { x: { s: 0, o: 0 }, y: { s: 0, o: 0 } };
				const dx = udim(offset.x, node.w, node.scale);
				const dy = udim(offset.y, node.h, node.scale);
				const gradient = shadow.modifier("UIGradient");
				const color = shadow.get("Color") ?? [0, 0, 0];
				const moved = { x: rect.x + dx, y: rect.y + dy, w: rect.w, h: rect.h };
				if (shadow.get("Mode") === "Text") {
					const fill = this.paint("fill", color, gradient, moved);
					return (
						`<g opacity="${n(opacity)}"${this.blur(blur, moved)}>` +
						`<g transform="translate(${n(dx)} ${n(dy)})">${this.glyphs(node, { override: fill })}</g></g>`
					);
				}
				const sx = udim(spread.x, node.w, node.scale) * (inset ? -1 : 1);
				const sy = udim(spread.y, node.h, node.scale) * (inset ? -1 : 1);
				const grown = {
					x: moved.x - sx,
					y: moved.y - sy,
					w: Math.max(moved.w + sx * 2, 0),
					h: Math.max(moved.h + sy * 2, 0),
				};
				const grownRadii = radii?.map((r) => (r > 0 ? Math.max(r + Math.min(sx, sy), 0) : 0));
				const fill = this.paint("fill", color, gradient, grown);
				const shape = this.shape(grown, grownRadii);
				if (inset) {
					const outer = this.shape(rect, undefined, blur * 3 + Math.abs(dx) + Math.abs(dy) + 100);
					return (
						`<g clip-path="url(#${this.clip(this.shape(rect, radii))})"><path d="${outer}${shape}" fill-rule="evenodd" ` +
						`${fill} opacity="${n(opacity)}"${this.blur(blur, rect)}/></g>`
					);
				}
				let mask = "";
				if (shadow.get("ShowBehindParent") === false) {
					const id = this.def("m", (id) => {
						const reach = `x="-10000" y="-10000" width="30000" height="30000"`;
						return (
							`<mask id="${id}" maskUnits="userSpaceOnUse" ${reach}><rect ${reach} fill="#fff"/>` +
							`<path d="${this.shape(rect, radii)}" fill="#000"/></mask>`
						);
					});
					mask = ` mask="url(#${id})"`;
				}
				return `<g${mask}><path d="${shape}" ${fill} opacity="${n(opacity)}"${this.blur(blur, grown)}/></g>`;
			})
			.join("");
	}

	strokes(node, onText) {
		return node
			.modifiers("UIStroke")
			.filter((s) => s.get("Enabled") !== false)
			.filter((s) => (node.isText && s.get("ApplyStrokeMode") !== "Border") === onText)
			.sort((a, b) => (a.get("ZIndex") ?? 1) - (b.get("ZIndex") ?? 1));
	}

	strokeWidth(node, stroke, relativeTo) {
		const thickness = stroke.get("Thickness") ?? 1;
		return stroke.get("StrokeSizingMode") === "ScaledSize" ? thickness * relativeTo : thickness * node.scale;
	}

	borderStrokes(node) {
		const rect = this.snapped(node);
		const short = Math.min(node.w, node.h);
		return this.strokes(node, false)
			.map((stroke) => {
				const width = this.strokeWidth(node, stroke, short);
				const opacity = 1 - (stroke.get("Transparency") ?? 0);
				if (width <= 0 || opacity <= 0) return "";
				const position = stroke.get("BorderStrokePosition") ?? "Outer";
				const offset = udim(stroke.get("BorderOffset") ?? { s: 0, o: 0 }, short, node.scale);
				const grow = { Outer: width / 2, Center: 0, Inner: -width / 2 }[position] + offset;
				const join = (stroke.get("LineJoinMode") ?? "Round").toLowerCase();
				const outer = { x: rect.x - grow, y: rect.y - grow, w: rect.w + grow * 2, h: rect.h + grow * 2 };
				const paint = this.paint("stroke", stroke.get("Color") ?? [0, 0, 0], stroke.modifier("UIGradient"), outer);
				const path = this.shape(rect, this.radii(node), grow, join === "round" && grow > 0);
				return (
					`<path d="${path}" fill="none" ${paint} stroke-width="${n(width)}" stroke-linejoin="${join}" ` +
					`stroke-opacity="${n(opacity)}"/>`
				);
			})
			.join("");
	}

	// Content -----------------------------------------------------------------------------------------------

	/** Text of a node. `override` replaces every fill (text shadows), `stroke` draws only that UIStroke. */
	glyphs(node, { override, stroke } = {}) {
		const layout = node.textLayout;
		if (!layout) return "";
		const { area, scale } = node;
		const placeholder = node.showsPlaceholder;
		const base = placeholder
			? (node.get("PlaceholderColor3") ?? [0.7, 0.7, 0.7])
			: (node.get("TextColor3") ?? [0, 0, 0]);
		const gradient = node.modifier("UIGradient");
		const alpha = 1 - (node.get("TextTransparency") ?? 0);
		const total = layout.lines.reduce((sum, line) => sum + line.height, 0) * scale;
		const vertical = { Top: 0, Center: 0.5, Bottom: 1 }[node.get("TextYAlignment") ?? "Center"];
		const horizontal = { Left: 0, Center: 0.5, Right: 1 }[node.get("TextXAlignment") ?? "Center"];
		const top = Math.round(area.y + (area.h - total) * vertical);
		const scrolled = this.caretScroll(node, horizontal);
		let marks = "";
		let glyphs = "";
		for (const line of layout.lines) {
			const left = Math.round((area.x + scrolled + (area.w - line.width * scale) * horizontal) * 2) / 2;
			const lineTop = top + line.y * scale;
			const baseline = lineTop + line.baseline * scale;
			for (const run of line.runs) {
				const style = run.style;
				const x = left + run.x * scale;
				const width = run.width * scale;
				const em = run.em * scale;
				if (style.mark && !override && !stroke) {
					const markColor = parseColor(style.mark.color) ?? [1, 1, 0];
					marks +=
						`<rect x="${n(x)}" y="${n(lineTop)}" width="${n(width)}" height="${n(line.height * scale)}" ` +
						`fill="${css(markColor)}" fill-opacity="${n(1 - Number(style.mark.transparency ?? 0))}"/>`;
				}
				const own = parseColor(style.color);
				if (style.color && !own) this.warn(`Rich text colour not understood: ${style.color}`);
				const runAlpha = (style.transparency === undefined ? 1 : 1 - style.transparency) * alpha;
				let paint = override ?? this.paint("fill", own ?? base, gradient, node);
				let opacity = override ? 1 : runAlpha;
				if (stroke) {
					opacity = 1 - (stroke.get("Transparency") ?? 0);
					const strokeWidth = this.strokeWidth(node, stroke, em) * 2;
					const join = (stroke.get("LineJoinMode") ?? "Round").toLowerCase();
					paint =
						`fill="none" stroke-width="${n(strokeWidth)}" stroke-linejoin="${join}" ` +
						this.paint("stroke", stroke.get("Color") ?? [0, 0, 0], stroke.modifier("UIGradient"), node);
				}
				if (opacity <= 0) continue;
				const attributes = [
					`y="${n(baseline)}"`,
					`font-family="${run.missing ? `'Noto Color Emoji','OpenSymbol',sans-serif` : `'${run.css}'`}"`,
					`font-size="${n(em)}"`,
					`font-weight="${run.weight}"`,
					run.italic ? `font-style="italic"` : "",
					`opacity="${n(opacity)}"`,
				].join(" ");
				const decoration = [style.underline && "underline", style.strike && "line-through"].filter(Boolean).join(" ");
				const lines = decoration ? ` text-decoration="${decoration}"` : "";
				const anchor = run.missing ? `x="${n(x + width / 2)}" text-anchor="middle"` : `x="${n(x)}"`;
				const text = escapeXml(run.text);
				if (style.stroke && !override && !stroke) {
					const wide = Number(style.stroke.thickness ?? style.stroke.th ?? 1) * scale * 2;
					const tone = parseColor(style.stroke.color) ?? [0, 0, 0];
					const fade = 1 - Number(style.stroke.transparency ?? style.stroke.tr ?? 0);
					glyphs +=
						`<text ${anchor} ${attributes} fill="none" stroke="${css(tone)}" stroke-width="${n(wide)}" ` +
						`stroke-opacity="${n(fade)}" stroke-linejoin="${escapeXml(style.stroke.joins ?? "round")}">${text}</text>`;
				}
				glyphs += `<text ${anchor} ${attributes}${lines} ${paint}>${text}</text>`;
			}
		}
		// Roblox draws no caret for invisible text.
		if (layout.caret && !override && !stroke && Number(node.get("TextTransparency") ?? 0) < 1) {
			const line = layout.lines[layout.caret.line - 1] ?? { y: 0, height: layout.size, width: 0 };
			const left = area.x + scrolled + (area.w - line.width * scale) * horizontal;
			glyphs +=
				`<rect x="${n(left + layout.caret.x * scale)}" y="${n(top + line.y * scale)}" width="1" ` +
				`height="${n(line.height * scale)}" fill="${css(node.get("TextColor3") ?? [0, 0, 0])}"/>`;
		}
		return marks + glyphs;
	}

	/** How far a focused, clipping, single-line TextBox moves its text to keep the caret in view. */
	caretScroll(node, horizontal) {
		const { area, scale, textLayout: layout } = node;
		if (!layout.caret || !node.get("ClipsDescendants") || node.get("TextWrapped")) return 0;
		const width = (layout.lines[layout.caret.line - 1]?.width ?? 0) * scale;
		const caret = (area.w - width) * horizontal + layout.caret.x * scale;
		return clamp(caret, 0, Math.max(area.w - 1, 0)) - caret;
	}

	text(node) {
		if (!node.textLayout) return "";
		let out = "";
		const legacy = 1 - (node.get("TextStrokeTransparency") ?? 1);
		if (legacy > 0) {
			const color = css(node.get("TextStrokeColor3") ?? [0, 0, 0]);
			const paint = `fill="${color}" stroke="${color}" stroke-width="${n(2 * node.scale)}" stroke-linejoin="round"`;
			out += `<g opacity="${n(legacy)}">${this.glyphs(node, { override: paint })}</g>`;
		}
		for (const stroke of this.strokes(node, true)) out += this.glyphs(node, { stroke });
		return out + this.glyphs(node);
	}

	image(node) {
		const source = node.get("Image");
		if (!source) return "";
		const opacity = 1 - (node.get("ImageTransparency") ?? 0);
		if (opacity <= 0) return "";
		const rect = this.snapped(node);
		const { x, y, w, h } = rect;
		if (w <= 0 || h <= 0) return "";
		const radii = this.radii(node);
		const clip = radii ? ` clip-path="url(#${this.clip(this.shape(rect, radii))})"` : "";
		const tint = node.get("ImageColor3") ?? [1, 1, 1];
		const gradient = node.modifier("UIGradient");
		const wrap = (body) => {
			let mask = "";
			if (gradient) {
				const id = this.def("m", (id) => {
					const fill = this.paint("fill", [1, 1, 1], gradient, rect);
					return `<mask id="${id}" mask-type="alpha"><path d="${this.shape(rect)}" ${fill}/></mask>`;
				});
				mask = ` mask="url(#${id})"`;
			}
			return `<g opacity="${n(opacity)}"${mask}><g${clip}>${body}</g></g>`;
		};

		const thumb = /rbxthumb:|headshot|avatar|thumbnails\.roblox|rbxcdn/i.test(source);
		if (thumb) return wrap(avatar(source, rect));

		const file = this.asset(source);
		if (file) {
			const uri = `data:${file.mime};base64,${readFileSync(file.path).toString("base64")}`;
			const tone =
				tint.every((c) => c >= 0.999) ? "" : ` filter="url(#${this.def("t", (id) => tintFilter(id, tint))})"`;
			const fit = { Fit: "xMidYMid meet", Crop: "xMidYMid slice" }[node.get("ScaleType")] ?? "none";
			const size = node.get("ImageRectSize");
			if (size && size[0] > 0 && size[1] > 0) {
				const offset = node.get("ImageRectOffset") ?? [0, 0];
				const { width, height } = imageSize(file.path);
				return wrap(
					`<svg x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(h)}" preserveAspectRatio="${fit}" ` +
						`viewBox="${offset[0]} ${offset[1]} ${size[0]} ${size[1]}"><image href="${uri}" width="${width}" ` +
						`height="${height}"${tone}/></svg>`,
				);
			}
			return wrap(
				`<image href="${uri}" x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(h)}" ` +
					`preserveAspectRatio="${fit}"${tone}/>`,
			);
		}

		this.warn(`Image without a local file: ${source}`);
		const label = source.replace(/^.*?(\w+)$/, "$1");
		const caption =
			w >= 40 && h >= 14
				? `<text x="${n(x + w / 2)}" y="${n(y + h / 2 + 3)}" text-anchor="middle" font-family="'KS RobotoMono'" ` +
					`font-size="${n(Math.min(9, (w - 4) / label.length / 0.6))}" fill="#fff">${escapeXml(label)}</text>`
				: "";
		return wrap(
			`<rect x="${n(x + 0.5)}" y="${n(y + 0.5)}" width="${n(Math.max(w - 1, 0))}" height="${n(Math.max(h - 1, 0))}" ` +
				`fill="#ff00c8" fill-opacity=".35" stroke="#ff00c8" stroke-dasharray="3 2"/>` +
				`<path d="M${n(x)} ${n(y)}l${n(w)} ${n(h)}M${n(x + w)} ${n(y)}l${n(-w)} ${n(h)}" stroke="#ff00c8" ` +
				`stroke-opacity=".7"/>${caption}`,
		);
	}

	/** Local stand-in for an asset: assets/<digits or file name>.(png|jpg|svg|webp). */
	asset(source) {
		const key = basename(source.replace(/^.*(?:id=|:\/\/)/, "")).replace(/\.\w+$/, "");
		for (const directory of this.options.assets) {
			for (const [extension, mime] of Object.entries(MIME)) {
				const path = join(directory, key + extension);
				if (existsSync(path)) return { path, mime };
			}
		}
		return undefined;
	}

	scrollBars(node) {
		const thickness = (node.get("ScrollBarThickness") ?? 12) * node.scale;
		const opacity = 1 - (node.get("ScrollBarImageTransparency") ?? 0);
		const canvas = node.get("AbsoluteCanvasSize");
		const window = node.get("AbsoluteWindowSize");
		if (thickness <= 0 || opacity <= 0 || !canvas || !window || node.get("ScrollingEnabled") === false) return "";
		const direction = node.get("ScrollingDirection") ?? "XY";
		const position = node.get("CanvasPosition") ?? [0, 0];
		const fill = css(node.get("ScrollBarImageColor3") ?? [0, 0, 0]);
		// The default end pieces are round; the middle image used for the ends as well makes a square bar.
		const round = /scroll-middle/.test(node.get("TopImage") ?? "") ? 0 : thickness / 2;
		const bar = (x, y, w, h) =>
			`<rect x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(h)}" rx="${n(round)}" fill="${fill}" ` +
			`fill-opacity="${n(opacity)}"/>`;
		const thumb = (axis) => {
			const length = Math.max((window[axis] / canvas[axis]) * window[axis], thickness * 2);
			const range = canvas[axis] - window[axis];
			return [(clamp(position[axis], 0, range) / range) * (window[axis] - length), length];
		};
		let out = "";
		if (direction !== "X" && canvas[1] > window[1] + 0.5) {
			const [at, length] = thumb(1);
			const left = node.get("VerticalScrollBarPosition") === "Left";
			out += bar(left ? node.x : node.x + node.w - thickness, node.y + at, thickness, length);
		}
		if (direction !== "Y" && canvas[0] > window[0] + 0.5) {
			const [at, length] = thumb(0);
			out += bar(node.x + at, node.y + node.h - thickness, length, thickness);
		}
		return out;
	}

	// Tree --------------------------------------------------------------------------------------------------

	/** Everything a GuiObject draws itself, split into what lies behind and in front of negative-ZIndex children. */
	own(node) {
		const rect = this.snapped(node);
		const radii = this.radii(node);
		const opacity = 1 - (node.get("BackgroundTransparency") ?? 0);
		let body = "";
		if (opacity > 0 && rect.w > 0 && rect.h > 0) {
			const border = radii ? 0 : (node.get("BorderSizePixel") ?? 0) * node.scale;
			if (border > 0) {
				const grow = { Outline: border, Middle: border / 2, Inset: 0 }[node.get("BorderMode") ?? "Outline"];
				const outline = this.shape(rect, undefined, grow) + this.shape(rect, undefined, grow - border);
				body +=
					`<path d="${outline}" fill-rule="evenodd" fill="${css(node.get("BorderColor3") ?? [0, 0, 0])}" ` +
					`fill-opacity="${n(opacity)}"/>`;
			}
			const fill = this.paint("fill", node.get("BackgroundColor3") ?? [1, 1, 1], node.modifier("UIGradient"), node);
			body += `<path d="${this.shape(rect, radii)}" ${fill} opacity="${n(opacity)}"/>`;
		}
		body += this.shadows(node, true);
		if (node.isImage) body += this.image(node);
		return { behind: this.shadows(node, false), body, text: node.isText ? this.text(node) : "" };
	}

	clipsChildren(node) {
		if (node.class === "CanvasGroup" || node.class === "ScrollingFrame") return true;
		if (!node.get("ClipsDescendants")) return false;
		if (node.rotated) {
			this.warn(`ClipsDescendants has no effect on rotated ${node.name}`);
			return false;
		}
		return true;
	}

	/** Paint order of siblings: ZIndex, then tree order. */
	static ordered(children) {
		return children
			.filter((child) => child.get("Visible") !== false)
			.map((child, index) => [child.get("ZIndex") ?? 1, index, child])
			.sort((a, b) => a[0] - b[0] || a[1] - b[1])
			.map((entry) => entry[2]);
	}

	/**
	 * What a UIBlur does to everything painted before it. SVG can't filter its backdrop, so this leaves a marker, where
	 * stackLayers() cuts the drawing in two and puts an HTML element between the halves.
	 */
	backdropBlur(node) {
		const blur = node.modifier("UIBlur");
		if (!blur || blur.get("Enabled") === false) return "";
		for (let parent = node.parent; parent; parent = parent.parent) {
			if (parent.class === "CanvasGroup") {
				this.warn(`UIBlur has no effect inside a CanvasGroup: ${node.path}`);
				return "";
			}
		}
		const group = node.class === "CanvasGroup" ? 1 - (node.get("GroupTransparency") ?? 0) : 1;
		const opacity = (1 - (blur.get("Transparency") ?? 0)) * group;
		const rect = this.snapped(node);
		if (opacity <= 0 || rect.w <= 0 || rect.h <= 0) return "";
		const shape = this.shape({ ...rect, y: rect.y + TOPBAR }, this.radii(node));
		const radius = (STRENGTHS[blur.get("Strength")] ?? STRENGTHS.Medium) / 2;
		const layer = (style) =>
			`<div style="position:absolute;inset:0;clip-path:path('${shape}');opacity:${n(opacity)};${style}"></div>`;
		const tint = blur.get("Color") ?? [1, 1, 1];
		this.blurs.push(
			layer(`backdrop-filter:blur(${n(radius)}px)`) +
				(tint.every((c) => c > 0.999) ? "" : layer(`background:${css(tint)};mix-blend-mode:multiply`)),
		);
		return `<!--blur${this.blurs.length - 1}-->`;
	}

	/** Turns the drawing into SVGs on top of each other with the blurs between them. */
	stackLayers(body, open) {
		const groups = [];
		return `${open}<defs>${this.defs.join("")}</defs>${body.replace(
			/<!--blur(\d+)-->|<(?:g|svg)\b[^>]*>|<\/(?:g|svg)>/g,
			(tag, blur) => {
				if (blur === undefined) {
					if (tag.startsWith("</")) groups.pop();
					else if (!tag.endsWith("/>")) groups.push(tag);
					return tag;
				}
				const close = groups.map((group) => `</${group.slice(1).match(/^\w+/)[0]}>`).reverse();
				return `${close.join("")}</svg>${this.blurs[Number(blur)]}${open}${groups.join("")}`;
			},
		)}</svg>`;
	}

	node(node) {
		if (node.scale === 0) return "";
		const { behind, body, text } = this.own(node);
		const children = Painter.ordered(node.children);
		const back = children.filter((child) => (child.get("ZIndex") ?? 1) < 0);
		const front = children.filter((child) => (child.get("ZIndex") ?? 1) >= 0);
		let content = text + front.map((child) => this.node(child)).join("");
		if (content && this.clipsChildren(node)) {
			// Only a CanvasGroup clips to its rounded corners.
			const path = this.shape(this.snapped(node), node.class === "CanvasGroup" ? this.radii(node) : undefined);
			content = `<g clip-path="url(#${this.clip(path)})">${content}</g>`;
		}
		if (node.class === "ScrollingFrame") content += this.scrollBars(node);
		const out =
			behind +
			back.map((child) => this.node(child)).join("") +
			this.backdropBlur(node) +
			body +
			this.borderStrokes(node) +
			content;
		return this.wrap(node, out);
	}

	/** Rotation about the centre and CanvasGroup compositing. */
	wrap(node, content) {
		const attributes = [];
		// Not Rotation: what a layout places doesn't turn.
		const rotation = (node.get("AbsoluteRotation") ?? 0) - (node.parent?.get?.("AbsoluteRotation") ?? 0);
		if (rotation) {
			attributes.push(`transform="rotate(${n(rotation)} ${n(node.x + node.w / 2)} ${n(node.y + node.h / 2)})"`);
		}
		if (node.class === "CanvasGroup") {
			attributes.push(`opacity="${n(1 - (node.get("GroupTransparency") ?? 0))}"`);
			const tint = node.get("GroupColor3") ?? [1, 1, 1];
			if (tint.some((c) => c < 0.999)) {
				attributes.push(`filter="url(#${this.def("t", (id) => tintFilter(id, tint))})"`);
			}
		}
		return attributes.length ? `<g ${attributes.join(" ")}>${content}</g>` : content;
	}

	/** ZIndexBehavior.Global: every object of the ScreenGui in one ZIndex-sorted list, each with its own clips. */
	global(root) {
		const list = [];
		const visit = (node, ancestors) => {
			if (node.get("Visible") === false || node.scale === 0) return;
			list.push([node.get("ZIndex") ?? 1, list.length, node, ancestors]);
			for (const child of node.children) visit(child, [...ancestors, node]);
		};
		for (const child of root.children) visit(child, []);
		list.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
		return list
			.map(([, , node, ancestors]) => {
				const { behind, body, text } = this.own(node);
				let out = behind + this.backdropBlur(node) + body + this.borderStrokes(node) + text;
				if (node.class === "ScrollingFrame") out += this.scrollBars(node);
				out = this.wrap(node, out);
				for (const ancestor of ancestors.toReversed()) {
					if (out && this.clipsChildren(ancestor)) {
						out = `<g clip-path="url(#${this.clip(this.shape(this.snapped(ancestor)))})">${out}</g>`;
					}
					out = this.wrap(ancestor, out);
				}
				return out;
			})
			.join("");
	}
}

const MIME = {
	".png": "image/png",
	".jpg": "image/jpeg",
	".webp": "image/webp",
	".svg": "image/svg+xml",
};

const tintFilter = (id, [r, g, b]) =>
	`<filter id="${id}" color-interpolation-filters="sRGB"><feColorMatrix type="matrix" ` +
	`values="${n(r)} 0 0 0 0 0 ${n(g)} 0 0 0 0 0 ${n(b)} 0 0 0 0 0 1 0"/></filter>`;

function imageSize(path) {
	const bytes = readFileSync(path);
	if (bytes.readUInt32BE(0) !== 0x89504e47) throw new Error(`${path}: sprite sheets must be PNG`);
	return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

/** Neutral stand-in for a headshot: a blocky head and shoulders on transparent ground, toned by the user id. */
function avatar(source, { x, y, w, h }) {
	const id = Number(/id=(\d+)/i.exec(source)?.[1] ?? 1);
	const hue = (id * 137) % 360;
	const skin = ["#e9c39b", "#c99566", "#f2d7b6", "#8d5f3f", "#dcdcdc"][id % 5];
	const size = Math.min(w, h);
	return (
		`<svg x="${n(x + (w - size) / 2)}" y="${n(y + (h - size) / 2)}" width="${n(size)}" height="${n(size)}" viewBox="0 0 100 100">` +
		`<path d="M14 100V88q0-14 14-14h44q14 0 14 14v12z" fill="hsl(${hue} 45% 48%)"/>` +
		`<rect x="42" y="66" width="16" height="12" fill="${skin}" style="filter:brightness(.85)"/>` +
		`<rect x="28" y="22" width="44" height="48" rx="13" fill="${skin}"/>` +
		`<path d="M25 40V30q0-16 16-16h18q16 0 16 16v10l-6-9H31z" fill="hsl(${(hue + 190) % 360} 25% 26%)"/>` +
		`<circle cx="41" cy="46" r="3" fill="#222"/><circle cx="59" cy="46" r="3" fill="#222"/>` +
		`<path d="M41 56q9 7 18 0" stroke="#222" stroke-width="2.6" fill="none" stroke-linecap="round"/></svg>`
	);
}

// Text ----------------------------------------------------------------------------------------------------------

/** Runs every visible text object through the Luau text engine and stores the result on its node. */
function layoutText(roots, painter) {
	const nodes = [];
	const visit = (node) => {
		if (node.get("Visible") === false || node.get("Enabled") === false) return;
		if (node.isText) {
			const spec = textSpec(node);
			if (spec) nodes.push([node, spec]);
		}
		node.children.forEach(visit);
	};
	roots.forEach(visit);
	if (nodes.length === 0) return;
	const result = spawnSync("lune", ["run", join(HERE, "textlayout.luau")], {
		input: JSON.stringify(nodes.map((entry) => entry[1])),
		encoding: "utf8",
		maxBuffer: 1 << 28,
	});
	if (result.status !== 0) throw new Error(`textlayout.luau failed: ${result.error ?? result.stderr}`);
	JSON.parse(result.stdout).forEach((layout, index) => {
		const node = nodes[index][0];
		// Lune writes an empty table as an object, which is what a line without glyphs has.
		for (const line of Object.values(layout.lines)) if (!Array.isArray(line.runs)) line.runs = [];
		node.textLayout = layout;
		if (layout.substituted) painter.warn(`No metrics for font ${layout.substituted}, painted with a substitute`);
		const scrolls = node.class === "TextBox" && node.get("ClipsDescendants");
		if (!layout.fits && !scrolls && !node.showsPlaceholder && (node.get("TextTruncate") ?? "None") === "None") {
			painter.warn(`Text does not fit in ${node.path}`);
		}
	});
}

function textSpec(node) {
	const text = node.get("Text") ?? "";
	const cursor = node.class === "TextBox" ? (node.get("CursorPosition") ?? -1) : -1;
	const focused = cursor >= 1;
	node.showsPlaceholder = node.class === "TextBox" && text === "";
	const shown = node.showsPlaceholder ? (node.get("PlaceholderText") ?? "") : text;
	const padding = node.modifier("UIPadding");
	const side = (name, size) => (padding ? udim(padding.get(name) ?? { s: 0, o: 0 }, size, node.scale) : 0);
	const left = side("PaddingLeft", node.w);
	const top = side("PaddingTop", node.h);
	node.area = {
		x: node.x + left,
		y: node.y + top,
		w: Math.max(node.w - left - side("PaddingRight", node.w), 0),
		h: Math.max(node.h - top - side("PaddingBottom", node.h), 0),
	};
	if (shown === "" && !focused) return undefined;
	const font = node.get("FontFace") ?? { family: "BuilderSans", weight: 400, style: "Normal" };
	const limits = node.modifier("UITextSizeConstraint");
	const graphemes = node.get("MaxVisibleGraphemes") ?? -1;
	const width = node.area.w / node.scale;
	return {
		text: shown,
		family: font.family,
		weight: font.weight,
		style: font.style,
		size: clamp(node.get("TextSize") ?? 14, 1, 100),
		richText: !node.showsPlaceholder && node.get("RichText") === true,
		lineHeight: clamp(node.get("LineHeight") ?? 1, 1, 3),
		wrapWidth: node.get("TextWrapped") ? width : undefined,
		boxWidth: width,
		boxHeight: node.area.h / node.scale,
		truncate: node.get("TextTruncate") ?? "None",
		scaled: node.get("TextScaled") === true,
		minSize: limits?.get("MinTextSize"),
		maxSize: limits?.get("MaxTextSize"),
		maxGraphemes: graphemes >= 0 ? graphemes : undefined,
		caret: focused ? (node.showsPlaceholder ? 1 : cursor) : undefined,
	};
}

// Page ----------------------------------------------------------------------------------------------------------

const fontFace = (family, file, style, range) =>
	`@font-face{font-family:'${family}';font-style:${style};font-weight:${range};src:url(data:font/ttf;base64,` +
	`${readFileSync(join(HERE, "fonts", file)).toString("base64")})}`;

const fontCss = () =>
	fontFace("KS BuilderSans", "Figtree-Variable.ttf", "normal", "300 900") +
	fontFace("KS RobotoMono", "RobotoMono-Variable.ttf", "normal", "100 700") +
	fontFace("KS RobotoMono", "RobotoMono-Italic-Variable.ttf", "italic", "100 700");

/** Builds the page for a snapshot object. Returns { html, svg, width, height, runs, warnings, find }. */
export function buildPage(snapshot, options = {}) {
	const painter = new Painter({ assets: [join(HERE, "assets"), ...(options.assets ?? [])] });
	const { viewport, roots } = load(snapshot);
	layoutText(roots, painter);
	const [width, height] = viewport;
	const body = roots
		.filter((root) => root.get("Enabled") !== false)
		.map((root, index) => [root.get("DisplayOrder") ?? 0, index, root])
		.sort((a, b) => a[0] - b[0] || a[1] - b[1])
		.map(([, , root]) =>
			root.get("ZIndexBehavior") === "Global"
				? painter.global(root)
				: Painter.ordered(root.children)
						.map((child) => painter.node(child))
						.join(""),
		)
		.join("");
	const backdrop = options.backdrop ?? "game";
	const sceneBlur = snapshot.SceneBlur ?? 0;
	const open = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 ${-TOPBAR} ${width} ${height}">`;
	const svg = painter.stackLayers(body, open);
	const topbar = (options.topbar ?? backdrop === "game") ? topbarSvg(width) : "";
	const keyboard = snapshot.Keyboard > 0 ? keyboardSvg(width, snapshot.Keyboard) : "";
	const html =
		`<!doctype html><meta charset="utf-8"><style>${fontCss()}` +
		`*{margin:0}html,body{width:${width}px;height:${height}px;overflow:hidden;background:transparent}` +
		`#ui,#top{position:absolute;inset:0}#ui>svg{position:absolute;inset:0}svg{display:block}` +
		`text{white-space:pre;font-kerning:none;font-variant-ligatures:none;text-rendering:geometricPrecision}` +
		`</style><div style="${sceneBlur > 0 ? `filter:blur(${n(sceneBlur / 3)}px)` : ""}">` +
		`${backdropHtml(backdrop, width, height)}</div><div id="ui">${svg}</div><div id="top">${topbar}${keyboard}</div>`;
	const find = (name) => {
		const search = (node) => (node.name === name ? node : node.children.map(search).find(Boolean));
		return roots.map(search).find(Boolean);
	};
	const runs = [];
	const collect = (node) => {
		for (const line of node.textLayout?.lines ?? []) runs.push(...line.runs);
		node.children.forEach(collect);
	};
	roots.forEach(collect);
	return { html, svg, width, height, runs, warnings: painter.warnings, find };
}

/** Pixel rectangle for --crop: "x,y,w,h" in screen pixels or the name of an instance (with a margin). */
function cropRect(crop, page) {
	if (!crop) return undefined;
	const numbers = crop.split(",").map(Number);
	if (numbers.length === 4 && numbers.every(Number.isFinite)) {
		return { x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3] };
	}
	const node = page.find(crop);
	if (!node) throw new Error(`--crop: no instance named ${crop}`);
	const margin = 24;
	const x = clamp(node.x - margin, 0, page.width - 1);
	const y = clamp(node.y + TOPBAR - margin, 0, page.height - 1);
	return {
		x,
		y,
		width: clamp(node.w + margin * 2, 1, page.width - x),
		height: clamp(node.h + margin * 2, 1, page.height - y),
	};
}

/** Puts a page into a browser tab and waits for its fonts. */
async function show(tab, page) {
	await tab.setContent(page.html);
	await tab.evaluate(() =>
		Promise.all([
			...[400, 700].flatMap((w) => [
				document.fonts.load(`${w} 16px 'KS BuilderSans'`),
				document.fonts.load(`${w} 16px 'KS RobotoMono'`),
			]),
			document.fonts.load("italic 400 16px 'KS RobotoMono'"),
		]).then(() => document.fonts.ready),
	);
}

/** Paints the snapshots of an animation next to each other, each with its time. All are cropped like the last one. */
async function film(browser, job) {
	const pages = job.frames.map((frame) => buildPage(frame.snapshot, job));
	const last = pages[pages.length - 1];
	const clip = cropRect(job.crop, last) ?? { x: 0, y: 0, width: last.width, height: last.height };
	const tab = await browser.newPage({ viewport: { width: last.width, height: last.height }, deviceScaleFactor: 1 });
	const cells = [];
	for (const [index, page] of pages.entries()) {
		await show(tab, page);
		const image = (await tab.screenshot({ clip })).toString("base64");
		cells.push(
			`<figure><img src="data:image/png;base64,${image}"><figcaption>${job.frames[index].label}</figcaption></figure>`,
		);
	}
	const width = Math.min(clip.width, 640);
	const columns = job.columns ?? Math.max(1, Math.min(pages.length, Math.round(1900 / width)));
	await tab.setContent(
		`<style>body{margin:0;background:#101214}main{display:inline-grid;grid-template-columns:repeat(${columns},auto);` +
			`gap:6px;padding:6px}figure{margin:0;font:11px sans-serif;color:#9aa}img{display:block;width:${width}px}</style><main>${cells.join("")}</main>`,
	);
	mkdirSync(dirname(resolve(job.output)), { recursive: true });
	await (await tab.$("main")).screenshot({ path: job.output });
	await tab.close();
	job.warnings = last.warnings;
}

/** Renders jobs [{ snapshot, output, ...options }] with one browser. */
export async function render(jobs) {
	const { chromium } = createRequire(import.meta.url)("playwright");
	const browser = await chromium.launch();
	try {
		for (const job of jobs) {
			if (job.frames) {
				await film(browser, job);
				continue;
			}
			const page = buildPage(job.snapshot, job);
			const tab = await browser.newPage({
				viewport: { width: page.width, height: page.height },
				deviceScaleFactor: job.scale ?? 2,
			});
			await show(tab, page);
			mkdirSync(dirname(resolve(job.output)), { recursive: true });
			await tab.screenshot({ path: job.output, clip: cropRect(job.crop, page), omitBackground: true });
			await tab.close();
			if (job.svg) writeFileSync(job.svg, page.svg);
			job.warnings = page.warnings;
		}
	} finally {
		await browser.close();
	}
	return jobs;
}

const USAGE = `usage: node render.mjs <snapshot.json>... [options]
       node render.mjs --jobs <jobs.json>
  --jobs <path>      a list of { file, output, backdrop?, crop?, scale?, topbar?, svg? }, as capture.luau writes it,
                     or of { frames = [{ file, label }], output, crop?, columns? } for an animation on one sheet
  --out <path>       output PNG, or a directory for several snapshots (default: next to each snapshot)
  --backdrop <name>  game (default), light, dark, none, or all for one PNG per backdrop
  --scale <n>        device scale factor (default 2)
  --crop <what>      "x,y,w,h" in screen pixels, or an instance name
  --assets <dir>     extra directory with <asset id>.png files
  --no-topbar        leave out the Roblox topbar buttons drawn on the game backdrop
  --svg              also write the GUI as SVG`;

async function main(argv) {
	const files = [];
	const options = { assets: [] };
	let out;
	let backdrop = "game";
	let jobs;
	for (let index = 0; index < argv.length; index++) {
		const argument = argv[index];
		const next = () => argv[++index] ?? fail(`${argument} needs a value`);
		if (argument === "--out") out = next();
		else if (argument === "--jobs") jobs = JSON.parse(readFileSync(next(), "utf8"));
		else if (argument === "--backdrop") backdrop = next();
		else if (argument === "--scale") options.scale = Number(next());
		else if (argument === "--crop") options.crop = next();
		else if (argument === "--assets") options.assets.push(resolve(next()));
		else if (argument === "--no-topbar") options.topbar = false;
		else if (argument === "--svg") options.svg = true;
		else if (argument.startsWith("--")) fail(`unknown option ${argument}`);
		else files.push(argument);
	}
	if (jobs) {
		return report(
			jobs.map((job) => ({
				...options,
				...job,
				svg: (job.svg ?? options.svg) && job.output.replace(/\.png$/, ".svg"),
				...(job.frames
					? { frames: job.frames.map((frame) => ({ ...frame, snapshot: JSON.parse(readFileSync(frame.file, "utf8")) })) }
					: { snapshot: JSON.parse(readFileSync(job.file, "utf8")) }),
			})),
		);
	}
	if (files.length === 0) fail("no snapshot given");
	const backdrops = backdrop === "all" ? ["game", "light", "dark"] : [backdrop];
	jobs = files.flatMap((file) =>
		backdrops.map((name) => {
			const suffix = backdrops.length > 1 ? `-${name}` : "";
			const single = out && extname(out) === ".png" && files.length === 1;
			const output = single
				? out.replace(/\.png$/, `${suffix}.png`)
				: join(out ?? dirname(file), basename(file, extname(file)) + suffix + ".png");
			return {
				...options,
				backdrop: name,
				output,
				svg: options.svg && output.replace(/\.png$/, ".svg"),
				snapshot: JSON.parse(readFileSync(file, "utf8")),
			};
		}),
	);
	await report(jobs);
}

/** Renders the jobs, printing each path and any warning that has not been printed before. */
async function report(jobs) {
	const reported = new Set();
	for (const job of await render(jobs)) {
		console.log(job.output);
		for (const [message, count] of job.warnings) {
			if (!reported.has(message)) console.warn(`  warning: ${message}${count > 1 ? ` (${count}x)` : ""}`);
			reported.add(message);
		}
	}
}

function fail(message) {
	console.error(`${message}\n${USAGE}`);
	process.exit(2);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) await main(process.argv.slice(2));
