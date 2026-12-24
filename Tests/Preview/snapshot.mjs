// Turns snapshot JSON into the node tree the painter walks. The format is described in Tests/Harness/Snapshot.luau.

const MODIFIER = /^UI[A-Z]/;
const TEXT = new Set(["TextLabel", "TextButton", "TextBox"]);
// serde writes an empty Luau table as {}.
const array = (value) => (Array.isArray(value) ? value : []);
const IMAGE = new Set(["ImageLabel", "ImageButton"]);

export class Node {
	constructor(raw, parent) {
		this.raw = raw;
		this.parent = parent;
		this.class = raw.ClassName;
		this.name = raw.Name;
		this.path = parent ? `${parent.path}.${this.name}` : this.name;
		this.isText = TEXT.has(this.class);
		this.isImage = IMAGE.has(this.class);
		const kids = array(raw.Children);
		this.modifierNodes = kids.filter((kid) => MODIFIER.test(kid.ClassName)).map((kid) => new Node(kid, this));
		const uiScale = this.modifier("UIScale")?.get("Scale") ?? 1;
		this.scale = (parent?.scale ?? 1) * uiScale;
		[this.x, this.y] = this.get("AbsolutePosition") ?? [0, 0];
		[this.w, this.h] = this.get("AbsoluteSize") ?? [0, 0];
		this.rotated = Boolean(this.get("Rotation")) || Boolean(parent?.rotated);
		// GuiObjects below a Folder paint as if they were direct children.
		const flatten = (list) =>
			list.flatMap((kid) => {
				if (MODIFIER.test(kid.ClassName)) return [];
				if (kid.ClassName === "Folder" || kid.ClassName === "Configuration") return flatten(array(kid.Children));
				return kid.Properties?.AbsoluteSize ? [new Node(kid, this)] : [];
			});
		this.children = MODIFIER.test(this.class) ? [] : flatten(kids);
	}

	/** Property value, undefined when the snapshot does not carry it. */
	get(name) {
		return this.raw.Properties?.[name];
	}

	modifiers(className) {
		return this.modifierNodes.filter((node) => node.class === className);
	}

	modifier(className) {
		return this.modifierNodes.find((node) => node.class === className);
	}
}

export function load(snapshot) {
	return {
		viewport: snapshot.Viewport,
		roots: array(snapshot.Roots).map((raw) => new Node(raw)),
	};
}
