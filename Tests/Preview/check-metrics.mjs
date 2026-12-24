#!/usr/bin/env node
// Proves that Layout.measureText and the painted text agree: every run is measured in the browser and compared
// with the width the layout engine gave it.   node Tests/Preview/check-metrics.mjs

import { createRequire } from "node:module";
import { buildPage } from "./render.mjs";

const TEXTS = [
	"The quick brown fox jumps over the lazy dog",
	"0123456789 :kick me \u2014 AVAWATo fi ffl",
	"\u00c0\u00e9\u00ee\u00f5\u00fc \u201cquoted\u201d \u2026 \u2022 \u2192 <tag> & more",
];
// Chromium rounds each glyph advance down to 1/64 px.
const TOLERANCE_PER_GLYPH = 1 / 64;

const nodes = [];
for (const [family, weights] of [
	["BuilderSans", [400, 500, 600, 700, 800]],
	["RobotoMono", [300, 400, 500, 600, 700]],
]) {
	for (const weight of weights) {
		for (const size of [11, 14, 20, 37]) {
			for (const text of TEXTS) {
				nodes.push({
					ClassName: "TextLabel",
					Name: `${family} ${weight} ${size}`,
					Properties: {
						AbsolutePosition: [0, nodes.length * 4],
						AbsoluteSize: [2000, 60],
						Text: text,
						TextSize: size,
						FontFace: { family, weight, style: "Normal" },
						TextXAlignment: "Left",
						BackgroundTransparency: 1,
					},
				});
			}
		}
	}
}
const page = buildPage(
	{ Viewport: [2000, 1200], Roots: [{ ClassName: "ScreenGui", Name: "Check", Properties: {}, Children: nodes }] },
	{ backdrop: "none" },
);

const { chromium } = createRequire(import.meta.url)("playwright");
const browser = await chromium.launch();
const tab = await browser.newPage({ deviceScaleFactor: 2 });
await tab.setContent(page.html);
await tab.evaluate(() => document.fonts.ready);
const measured = await tab.evaluate(() =>
	[...document.querySelectorAll("#ui text:not([text-anchor])")].map((text) => [
		text.textContent,
		text.getComputedTextLength(),
	]),
);
await browser.close();

const expected = page.runs.filter((run) => !run.missing);
if (measured.length !== expected.length) throw new Error(`${measured.length} painted runs, ${expected.length} expected`);
let worst = 0;
let failures = 0;
expected.forEach((run, index) => {
	const error = Math.abs(run.width - measured[index][1]);
	worst = Math.max(worst, error);
	if (error > TOLERANCE_PER_GLYPH * run.text.length) {
		failures++;
		console.error(`${run.css} ${run.weight} ${run.em}px "${run.text}": layout ${run.width}, painted ${measured[index][1]}`);
	}
});
console.log(`${expected.length} runs, largest difference ${worst.toFixed(4)} px, ${failures} failures`);
process.exit(failures ? 1 : 0);
