// The springs of src/Client/Theme/Motion.luau, worked out in advance and written down as CSS keyframes.
//
// A track is what one number does over the length of the picture:
//
//	[0, [0.6, 1, Open], [4.2, 0, Close]]     starts at 0, springs to 1 at 0.6 seconds and back to 0 at 4.2
//	[0, [1, 100, 0.5]]                       a number instead of a preset moves evenly, in that many seconds
//	[0, [1, 1, Step]]                        is there at once

export const Open = { speed: 24, bounce: 0.26 };
export const Close = { speed: 34, bounce: 0 };
export const Pop = { speed: 30, bounce: 0.4 };
export const Heavy = { speed: 17, bounce: 0.3 };
export const Glide = { speed: 32, bounce: 0.14 };
export const Size = { speed: 28, bounce: 0 };
export const Fold = { speed: 28, bounce: 0.2 };
export const Press = { speed: 46, bounce: 0.45 };
export const Fade = { speed: 32, bounce: 0 };
export const Shake = { speed: 46, bounce: 0.76 };
/** Not in Keystone: for scenery, which is heavier than an interface. */
export const Slow = { speed: 8, bounce: 0.12 };
export const Step = "step";

/** Where a spring is after some seconds, as in Motion.luau. Returns the distance to the target and the speed. */
function solve(offset, speed, rate, damping, elapsed) {
	const decay = Math.exp(-damping * rate * elapsed);
	if (damping >= 1) {
		const change = speed + rate * offset;
		return [(offset + change * elapsed) * decay, (speed - rate * change * elapsed) * decay];
	}
	const frequency = rate * Math.sqrt(1 - damping * damping);
	const [sine, cosine] = [Math.sin(frequency * elapsed), Math.cos(frequency * elapsed)];
	const swing = (speed + damping * rate * offset) / frequency;
	const position = (offset * cosine + swing * sine) * decay;
	return [position, (swing * frequency * cosine - offset * frequency * sine) * decay - damping * rate * position];
}

/** Makes a function of time out of a track. It has `stops`, the times at which something begins or ends. */
export function read(track) {
	const [first, ...moves] = track;
	const parts = [];
	const at = (time) => {
		let part = parts[0];
		for (const next of parts) if (next.from <= time) part = next;
		return part ? part.at(time - part.from) : [first, 0];
	};
	const stops = [];
	for (const [from, to, how] of moves) {
		const [value, speed] = at(from);
		if (how === Step) {
			parts.push({ from, at: () => [to, 0] });
			stops.push({ at: from, jump: true });
		} else if (typeof how === "number") {
			parts.push({ from, at: (t) => (t < how ? [value + ((to - value) * t) / how, (to - value) / how] : [to, 0]) });
			stops.push({ at: from }, { at: from + how });
		} else {
			parts.push({
				from,
				at: (t) => {
					const [offset, velocity] = solve(value - to, speed, how.speed, 1 - how.bounce, t);
					return [to + offset, velocity];
				},
			});
			stops.push({ at: from, spring: 9 / (how.speed * (1 - how.bounce)) });
		}
	}
	const value = (time) => (time < (moves[0]?.[0] ?? Infinity) ? first : at(time)[0]);
	return Object.assign(value, { stops });
}

/** Leaves out the points of a curve that a straight line comes close enough to. */
function thin(points, error) {
	if (points.length < 3) return points;
	const [a, b] = [points[0], points[points.length - 1]];
	let [worst, index] = [error, -1];
	for (let i = 1; i < points.length - 1; i++) {
		const [time, value] = points[i];
		const line = a[1] + ((b[1] - a[1]) * (time - a[0])) / (b[0] - a[0]);
		if (Math.abs(value - line) > worst) [worst, index] = [Math.abs(value - line), i];
	}
	if (index < 0) return [a, b];
	return [...thin(points.slice(0, index + 1), error).slice(0, -1), ...thin(points.slice(index), error)];
}

const JUMP = 0.0005;

/** The times at which a curve has to be written down, so that straight lines between them follow it. */
export function times(value, seconds, error) {
	const marks = new Set([0, seconds]);
	const stops = value.stops.map((stop) => stop.at).sort((a, b) => a - b);
	for (const stop of value.stops) {
		if (stop.at >= seconds) continue;
		if (stop.jump) marks.add(Math.max(0, stop.at - JUMP));
		marks.add(stop.at);
		if (!stop.spring) continue;
		// A spring that is sent elsewhere ends there.
		const end = Math.min(stop.at + stop.spring, seconds, stops.find((other) => other > stop.at) ?? Infinity);
		const points = [];
		for (let time = stop.at; time < end; time += 1 / 60) points.push([time, value(time)]);
		points.push([end, value(end - JUMP / 2)]);
		for (const [time] of thin(points, error)) marks.add(time);
	}
	return [...marks];
}
