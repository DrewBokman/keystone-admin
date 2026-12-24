// Backdrops for judging translucency: a blocky, softly blurred game scene, and flat light and dark ones.

const tree = (x, y, s, hue = 112) =>
	`<g transform="translate(${x} ${y}) scale(${s})"><path d="M-9 0h18v-52h-18z" fill="#7b5a3c"/>` +
	`<path d="M0 0h9v-52h-9z" fill="#5f4530"/><path d="M-38-48h76v-34h-76z" fill="hsl(${hue} 42% 38%)"/>` +
	`<path d="M8-48h30v-34H8z" fill="hsl(${hue} 44% 30%)"/><path d="M-27-82h54v-30h-54z" fill="hsl(${hue} 44% 44%)"/>` +
	`<path d="M8-82h19v-30H8z" fill="hsl(${hue} 44% 35%)"/></g>`;

const tower = (x, y, w, h, light, dark, roof) => {
	let windows = "";
	for (let row = 0; row < Math.floor(h / 42) - 1; row++) {
		for (let column = 0; column < Math.floor((w * 0.62) / 26); column++) {
			const lit = (row * 7 + column * 3 + Math.round(x)) % 4 === 0;
			windows += `<path d="M${x + 12 + column * 26} ${y - h + 24 + row * 42}h14v20h-14z" fill="${lit ? "#ffe7a3" : "#4c6a83"}"/>`;
		}
	}
	const side = x + w * 0.66;
	return (
		`<path d="M${x} ${y}h${w * 0.66}v${-h}h${-w * 0.66}z" fill="${light}"/>` +
		`<path d="M${side} ${y}h${w * 0.34}v${-h}h${-w * 0.34}z" fill="${dark}"/>` +
		`<path d="M${x - 6} ${y - h}h${w + 12}v-14h${-w - 12}z" fill="${roof}"/>${windows}`
	);
};

const character = (x, y, s, shirt, legs) =>
	`<g transform="translate(${x} ${y}) scale(${s})"><ellipse cx="0" cy="2" rx="44" ry="9" fill="#000" opacity=".28"/>` +
	`<path d="M-24 0h22v-52h-22zM2 0h22v-52H2z" fill="${legs}"/><path d="M-24-52h48v-54h-48z" fill="${shirt}"/>` +
	`<path d="M-46-54h20v-52h-20zM26-54h20v-52H26z" fill="#f0c79c"/><rect x="-17" y="-142" width="34" height="34" rx="9" fill="#f0c79c"/>` +
	`<path d="M-20-128v-10q0-10 10-10h20q10 0 10 10v10l-5-5h-30z" fill="#4a3226"/></g>`;

function game(width, height) {
	const studs = Array.from({ length: 26 }, (_, i) => {
		const x = (i - 12.5) * 190;
		return `<path d="M${640 + x * 0.32} 452L${640 + x * 2.6} 760" stroke="#fff" stroke-opacity=".10" stroke-width="2"/>`;
	}).join("");
	const rows = [462, 476, 496, 524, 564, 620, 700]
		.map((y) => `<path d="M-40 ${y}H1320" stroke="#fff" stroke-opacity=".10" stroke-width="2"/>`)
		.join("");
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 1280 720" ` +
		`preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;filter:blur(1.2px);transform:scale(1.01)">` +
		`<defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#4f9fe6"/><stop offset=".6" stop-color="#b9def5"/>` +
		`<stop offset="1" stop-color="#f3efdc"/></linearGradient><radialGradient id="sun"><stop stop-color="#fffbe6"/>` +
		`<stop offset=".18" stop-color="#fff3c4" stop-opacity=".9"/><stop offset="1" stop-color="#fff3c4" stop-opacity="0"/></radialGradient>` +
		`<linearGradient id="grass" x2="0" y2="1"><stop stop-color="#8cc07a"/><stop offset="1" stop-color="#4e8f49"/></linearGradient></defs>` +
		`<rect width="1280" height="460" fill="url(#sky)"/><circle cx="1010" cy="120" r="210" fill="url(#sun)"/>` +
		`<g fill="#fff" opacity=".85"><path d="M120 120h150v26H120zM150 98h82v24h-82zM610 78h130v22H610zM640 60h62v20h-62zM860 190h110v18H860z"/></g>` +
		`<path d="M0 452V372h120v-34h150v22h130v-40h170v52h210v-30h160v-26h190v44h150v92z" fill="#9fc3cf"/>` +
		`<path d="M0 452v-46h200v-20h180v28h260v-22h220v16h420v44z" fill="#7fb08a"/>` +
		`<rect y="450" width="1280" height="270" fill="url(#grass)"/>${rows}${studs}` +
		`<path d="M560 452h160l330 268H230z" fill="#c9b991"/><path d="M560 452h22L330 720H230zM698 452h22l330 268H950z" fill="#b3a27a"/>` +
		tower(60, 478, 150, 250, "#d8694f", "#a94d3a", "#83392b") +
		tower(236, 466, 110, 160, "#e6c35c", "#bd9a3d", "#8f7430") +
		tower(900, 470, 120, 190, "#6f8fd6", "#5069a8", "#3b4f82") +
		tower(1050, 486, 170, 300, "#c9ccd6", "#989dab", "#6d7280") +
		tree(410, 500, 0.9) +
		tree(842, 494, 0.75, 96) +
		tree(30, 590, 1.6) +
		tree(1240, 600, 1.7, 100) +
		`<path d="M770 560h70v-70h-70z" fill="#e24b4b"/><path d="M840 560h26v-70h-26z" fill="#a93434"/>` +
		`<path d="M770 490h70l26-18h-70z" fill="#f47a7a"/>` +
		character(500, 566, 0.62, "#3aa0e8", "#27415e") +
		character(690, 540, 0.5, "#8d5bd6", "#2c2c38") +
		character(640, 668, 1.05, "#31b57b", "#28344a") +
		`</svg>`
	);
}

export function backdropHtml(name, width, height) {
	const fill = (background) => `<div style="position:absolute;inset:0;background:${background}"></div>`;
	if (name === "none") return "";
	if (name === "light") return fill("#e9ebef");
	if (name === "dark") return fill("#101216");
	if (name === "game") return game(width, height);
	throw new Error(`Unknown backdrop ${name}: use game, light, dark or none`);
}

/** The Roblox menu and chat buttons that live in the topbar inset. */
export const topbarSvg = (width) =>
	`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="58"><g fill="#121215" fill-opacity=".72">` +
	`<circle cx="38" cy="33" r="22"/><rect x="66" y="11" width="88" height="44" rx="22"/></g>` +
	`<path d="M31 24l17 4.500-4.500 17-17-4.500zM35.700 31.300l-1.200 4.600 4.600 1.200 1.200-4.600z" fill="#fff" fill-rule="evenodd"/>` +
	`<path d="M79 26h18v12h-9l-5 4v-4h-4z" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"/>` +
	`<g fill="#fff"><circle cx="126" cy="33" r="2"/><circle cx="133" cy="33" r="2"/><circle cx="140" cy="33" r="2"/></g></svg>`;

const KEY_ROWS = ["qwertyuiop", "asdfghjkl", "zxcvbnm"];

/** A stand-in for the on-screen keyboard of a phone or tablet, to judge what it covers. Real ones differ in height. */
export function keyboardSvg(width, height) {
	const gap = 6;
	const pitch = (height - gap) / (KEY_ROWS.length + 1);
	const side = (width - gap) / 10;
	const key = (x, y, w, label, fill = "#6b6e75") =>
		`<rect x="${x}" y="${y}" width="${w - gap}" height="${pitch - gap}" rx="6" fill="${fill}"/>` +
		`<text x="${x + (w - gap) / 2}" y="${y + (pitch - gap) / 2 + 6}" text-anchor="middle">${label}</text>`;
	const letters = KEY_ROWS.map((row, index) => {
		const left = (width + gap - row.length * side) / 2;
		return [...row].map((letter, column) => key(left + column * side, gap + index * pitch, side, letter)).join("");
	});
	const bottom = gap + KEY_ROWS.length * pitch;
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" fill="#fff" ` +
		`style="position:absolute;left:0;bottom:0;font:18px 'KS BuilderSans'"><rect width="${width}" height="${height}" fill="#2b2d31"/>` +
		`${letters.join("")}${key(gap, bottom, side * 2, "123", "#46494f")}${key(gap + side * 2, bottom, side * 5, "space")}` +
		`${key(gap + side * 7, bottom, width - gap - side * 7, "return", "#46494f")}</svg>`
	);
}
