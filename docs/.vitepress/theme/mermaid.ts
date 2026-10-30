// Copyright (c) 2025-2026 linhisreal (ThisisLinh)
// Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

import type { Mermaid, MermaidConfig } from "mermaid"

const NODE_PADDING = 12
const NODE_SPACING = 32
const RANK_SPACING = 36

const CONFIG: MermaidConfig = {
	startOnLoad: false,
	layout: "elk",
	fontFamily: "Geist, ui-sans-serif, system-ui, sans-serif",
	flowchart: { curve: "rounded", padding: NODE_PADDING, nodeSpacing: NODE_SPACING, rankSpacing: RANK_SPACING },
	sequence: { mirrorActors: false },
}

// largest bend radius, in px; a bend takes at most half of each run, so a short jog becomes one S
const EDGE_BEND_RADIUS = 40
const HALF = 0.5

type Point = { x: number; y: number }

let loading: Promise<Mermaid> | undefined

const ROUNDING = 100

// Mermaid only wraps a label measured at exactly the wrap width, `bbox.width === width`; at 90% page
// zoom a 120px label measures `120.0000153`, so it never wraps and spills out of its box
// https://github.com/mermaid-js/mermaid/blob/mermaid%4012.4.1/packages/mermaid/src/rendering-util/createText.ts#L74
function roundLabelSizes() {
	const measure = Element.prototype.getBoundingClientRect
	const round = (size: number) => Math.round(size * ROUNDING) / ROUNDING
	Element.prototype.getBoundingClientRect = function (this: Element) {
		const rect = measure.call(this)
		// a label's div sits right inside its foreignObject; leave every other element alone
		if (this.parentElement?.localName !== "foreignObject") return rect
		return new DOMRect(rect.x, rect.y, round(rect.width), round(rect.height))
	}
}

async function setUpMermaid(): Promise<Mermaid> {
	roundLabelSizes()
	// boxes are sized from measured text, so Geist must be there first or labels overflow;
	// `document.fonts.ready` doesn't wait for a font no element has asked for yet, `load()` does
	const [{ default: mermaid }, { default: elk }] = await Promise.all([
		import("mermaid"),
		import("@mermaid-js/layout-elk"),
		document.fonts.load("1em Geist"),
	])
	mermaid.registerLayoutLoaders(elk)
	mermaid.initialize(CONFIG)
	return mermaid
}

function toward(from: Point, to: Point, distance: number): Point {
	const length = Math.hypot(to.x - from.x, to.y - from.y)
	return { x: from.x + ((to.x - from.x) / length) * distance, y: from.y + ((to.y - from.y) / length) * distance }
}

function bendPath(points: Point[]): string {
	const [first, last] = [points[0], points[points.length - 1]]
	const runs = points.slice(1).map((to, i) => [points[i], to])
	const bends = runs.slice(1).map(([bend, after], i) => {
		const [before] = runs[i]
		const runBefore = Math.hypot(bend.x - before.x, bend.y - before.y)
		// the first run has no bend before it, so it can be used whole; ELK often leaves it ~12px
		const shareBefore = i === 0 ? runBefore : runBefore * HALF
		const radius = Math.min(EDGE_BEND_RADIUS, shareBefore, Math.hypot(after.x - bend.x, after.y - bend.y) * HALF)
		const start = toward(bend, before, radius)
		const end = toward(bend, after, radius)
		return `L${start.x},${start.y}Q${bend.x},${bend.y} ${end.x},${end.y}`
	})
	return `M${first.x},${first.y}${bends.join("")}L${last.x},${last.y}`
}

// the numbers in an SVG path, in order: `"M66,57L66,93.5"` gives `66 57 66 93.5`; the letters never match
// https://regex101.com/?regex=-%3F%5Cd%2B(%3F%3A%5C.%5Cd%2B)%3F&flags=g&testString=M66%2C57L66%2C93.5
const PATH_NUMBER = /-?\d+(?:\.\d+)?/g

function smoothEdge(edge: SVGPathElement) {
	const route: Point[] = JSON.parse(atob(edge.dataset.points!))
	// Mermaid pulls the drawn ends back to make room for arrowheads, so keep its ends
	const drawn = edge.getAttribute("d")!.match(PATH_NUMBER)!.map(Number)
	const [endY, endX] = [...drawn].reverse()
	route[0] = { x: drawn[0], y: drawn[1] }
	route[route.length - 1] = { x: endX, y: endY }
	// a repeated point would make a zero-length run and `NaN` in `toward()`
	const points = route.filter((point, i) => i === 0 || point.x !== route[i - 1].x || point.y !== route[i - 1].y)
	edge.setAttribute("d", bendPath(points))
}

function smoothEdges(svg: string): string {
	// ELK only routes at right angles and Mermaid rounds them by a fixed 5px, which looks stiff;
	// each edge keeps its route as base64 JSON in `data-points`
	const template = document.createElement("template")
	template.innerHTML = svg
	template.content.querySelectorAll<SVGPathElement>("path[data-points]").forEach(smoothEdge)
	return template.innerHTML
}

/** `id` must be unique on the page */
export async function renderDiagram(id: string, code: string): Promise<string> {
	loading ??= setUpMermaid()
	const mermaid = await loading
	const { svg } = await mermaid.render(id, code)
	return smoothEdges(svg)
}
