#!/usr/bin/env node
// Draws the animated pictures of the wiki into wiki/images. README.md says how to use and change this.
//
//	node scripts/wiki-art/build.mjs             all of them
//	node scripts/wiki-art/build.mjs hero key-   those whose name begins like this

import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { headers, tiles } from "./headers.mjs";
import { hero } from "./hero.mjs";
import { divider, explorer, keys } from "./small.mjs";

const OUT = join(dirname(fileURLToPath(import.meta.url)), "../../wiki/images");

/** Every picture by its name, as a function that draws it. */
const pictures = { hero, divider, explorer, ...keys, ...headers, ...tiles };

const wanted = process.argv.slice(2);
mkdirSync(OUT, { recursive: true });
for (const [name, draw] of Object.entries(pictures)) {
	if (wanted.length > 0 && !wanted.some((start) => name.startsWith(start))) continue;
	const svg = draw();
	writeFileSync(join(OUT, `${name}.svg`), svg);
	console.log(`${name}.svg  ${(svg.length / 1024).toFixed(1)} KB`);
}
