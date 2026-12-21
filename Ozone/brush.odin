package ozone

// The seam brush: the artist paints on the model.
//   Edges - click one seam edge, Alt-click a connected loop;
//   Keep  - paint an area where no seam may go (its edges cost 1000x);
//   Erase - clear both under the brush.
// The marks (Seam_Marks) are fixed input to OzoneUV's own cutting (cut.odin).

import "core:container/priority_queue"
import "core:math"
import "core:math/linalg"
import "nailu:spatial"
import "nailu:model"

Brush_Mode :: enum i32 { Off, Cut, Keep, Erase }
BRUSH_NAMES := []string{"Off", "Edges", "Keep", "Erase"}

Brush :: struct {
	mode:        Brush_Mode,
	radius:      f32, // area brushes: fraction of the model size
	ready:       bool,
	topo:        Corner_Topo,
	inner:       []bool,
	bvh:         spatial.Bvh,
	// Vertex adjacency (CSR): neighbour and the corner of the shared edge.
	ptr:         []i32,
	nbr:         []i32,
	corner:      []i32,
	stroking:    bool,
	last_vertex: i32,
	undo:        [dynamic]Seam_Marks,
}

brush_destroy :: proc(b: ^Brush) {
	if b.ready {
		corner_topo_destroy(&b.topo)
		spatial.bvh_destroy(&b.bvh)
		delete(b.inner)
		delete(b.ptr); delete(b.nbr); delete(b.corner)
	}
	for &u in b.undo do seam_marks_destroy(&u)
	delete(b.undo)
	mode, radius := b.mode, b.radius
	b^ = {}
	b.mode, b.radius = mode, radius
}

// Builds what picking and paths need (once per mesh, on first use).
brush_prepare :: proc(b: ^Brush, m: Mesh) {
	if b.ready do return
	b.inner = model.polygon_inner_edges(m)
	b.topo = corner_topo_build(m)
	b.bvh = spatial.bvh_build(m.mesh)
	nv := len(m.positions)
	nc := len(m.indices)
	deg := make([]i32, nv + 1)
	defer delete(deg)
	for c in 0 ..< nc {
		o := b.topo.opp[c]
		if o >= 0 && int(o) < c do continue // each edge once
		deg[m.indices[c] + 1] += 1
		deg[m.indices[c - c % 3 + (c + 1) % 3] + 1] += 1
	}
	for i in 0 ..< nv do deg[i + 1] += deg[i]
	b.ptr = make([]i32, nv + 1)
	copy(b.ptr, deg)
	b.nbr = make([]i32, deg[nv])
	b.corner = make([]i32, deg[nv])
	fill := make([]i32, nv)
	defer delete(fill)
	copy(fill, deg[:nv])
	for c in 0 ..< nc {
		o := b.topo.opp[c]
		if o >= 0 && int(o) < c do continue
		a, z := m.indices[c], m.indices[c - c % 3 + (c + 1) % 3]
		b.nbr[fill[a]], b.corner[fill[a]] = i32(z), i32(c)
		fill[a] += 1
		b.nbr[fill[z]], b.corner[fill[z]] = i32(a), i32(c)
		fill[z] += 1
	}
	b.ready = true
}

// The model point under a ray (model space): triangle, point, nearest vertex.
brush_pick :: proc(b: ^Brush, m: Mesh, origin, dir: [3]f32) -> (face: int, point: [3]f32, vertex: i32, ok: bool) {
	t, f, hit := spatial.raycast(&b.bvh, origin, dir)
	if !hit do return
	point = origin + dir * t
	best := max(f32)
	for k in 0 ..< 3 {
		v := m.indices[3 * f + k]
		if d := linalg.length(m.positions[v] - point); d < best { best, vertex = d, i32(v) }
	}
	return f, point, vertex, true
}

// Cheapest edge path between two vertices (A*: edge length x (0.05 + seam
// cost), straight-line distance as the estimate). Returns the edges' corners.
brush_path :: proc(b: ^Brush, m: Mesh, from, to: i32) -> []i32 {
	if from == to do return nil
	Item :: struct { f: f64, v: i32 }
	pq: priority_queue.Priority_Queue(Item)
	priority_queue.init(&pq, proc(x, y: Item) -> bool { return x.f < y.f }, priority_queue.default_swap_proc(Item), allocator = context.temp_allocator)
	dist := make(map[i32]f64, 256, context.temp_allocator)
	via := make(map[i32]i32, 256, context.temp_allocator) // vertex -> index into nbr of the edge used
	goal := m.positions[to]
	h :: proc(m: Mesh, v: i32, goal: [3]f32) -> f64 { return 0.05 * f64(linalg.length(m.positions[v] - goal)) }
	dist[from] = 0
	priority_queue.push(&pq, Item{h(m, from, goal), from})
	for steps := 0; priority_queue.len(pq) > 0 && steps < 200_000; steps += 1 {
		it := priority_queue.pop(&pq)
		d := dist[it.v]
		if it.v == to do break
		if it.f > d + h(m, it.v, goal) + 1e-12 do continue
		for q in b.ptr[it.v] ..< b.ptr[it.v + 1] {
			u := b.nbr[q]
			c := b.corner[q]
			nd := d + f64(b.topo.length[c]) * (0.05 + f64(b.topo.cost[c]))
			if old, seen := dist[u]; seen && old <= nd do continue
			dist[u] = nd
			via[u] = q
			priority_queue.push(&pq, Item{nd + h(m, u, goal), u})
		}
	}
	if !(to in via) do return nil
	path := make([dynamic]i32, context.temp_allocator)
	v := to
	for v != from {
		q := via[v]
		append(&path, b.corner[q])
		// Step back to the other end of that edge.
		c := int(b.corner[q])
		a, z := i32(m.indices[c]), i32(m.indices[c - c % 3 + (c + 1) % 3])
		v = a == v ? z : a
		if len(path) > 100_000 do break
	}
	return path[:]
}

// Marks (or clears) an edge as a painted seam, on both of its half-edges.
brush_set_cut :: proc(b: ^Brush, marks: ^Seam_Marks, c: i32, on: bool) {
	marks.cut[c] = on
	if o := b.topo.opp[c]; o >= 0 do marks.cut[o] = on
}

// Faces within `radius` of `point`, grown from `face` across edges.
brush_area :: proc(b: ^Brush, m: Mesh, face: int, point: [3]f32, radius: f32) -> []i32 {
	out := make([dynamic]i32, context.temp_allocator)
	seen := make(map[i32]bool, 64, context.temp_allocator)
	append(&out, i32(face))
	seen[i32(face)] = true
	for h := 0; h < len(out); h += 1 {
		f := int(out[h])
		for k in 0 ..< 3 {
			o := b.topo.opp[3 * f + k]
			if o < 0 do continue
			g := i32(int(o) / 3)
			if g in seen do continue
			seen[g] = true
			cg := (m.positions[m.indices[3 * int(g)]] + m.positions[m.indices[3 * int(g) + 1]] + m.positions[m.indices[3 * int(g) + 2]]) / 3
			if linalg.length(cg - point) <= radius do append(&out, g)
		}
	}
	return out[:]
}

// Applies Keep (keep = true) or Erase to an area.
brush_paint_area :: proc(b: ^Brush, marks: ^Seam_Marks, faces: []i32, keep: bool) {
	for f in faces {
		marks.keep[f] = keep
		// Kept or erased areas carry no painted seams.
		for k in 0 ..< 3 do if marks.cut[3 * int(f) + k] do brush_set_cut(b, marks, 3 * f + i32(k), false)
	}
}

brush_push_undo :: proc(b: ^Brush, marks: Seam_Marks) {
	append(&b.undo, seam_marks_clone(marks))
	if len(b.undo) > 40 {
		seam_marks_destroy(&b.undo[0])
		ordered_remove(&b.undo, 0)
	}
}

brush_undo :: proc(b: ^Brush, marks: ^Seam_Marks) -> bool {
	if len(b.undo) == 0 do return false
	prev := pop(&b.undo)
	version := marks.version
	seam_marks_destroy(marks)
	marks^ = prev
	marks.version = version + 1
	return true
}

// Model-space ray through a point of the 3D view (inverse of the view set
// up in draw_view_3d and display_pos).
view_ray :: proc(app: ^App, area: [4]f32, mouse: [2]f32) -> (origin, dir: [3]f32) {
	eye := eye_position(app)
	fwd := linalg.normalize(app.target - eye)
	right := linalg.normalize(linalg.cross(fwd, [3]f32{0, 1, 0}))
	up := linalg.cross(right, fwd)
	th := math.tan(math.to_radians(f32(40)) / 2)
	x := (mouse.x - area[0]) / area[2] * 2 - 1
	y := 1 - (mouse.y - area[1]) / area[3] * 2
	d := linalg.normalize(fwd + right * (x * th * area[2] / area[3]) + up * (y * th))
	// Display space -> model space.
	undo_dir :: proc(app: ^App, v: [3]f32) -> [3]f32 { return app.params.up == .Z ? [3]f32{v.x, -v.z, v.y} : v }
	return app.center + undo_dir(app, eye) * app.radius, undo_dir(app, d)
}

// Pick the closest real edge on the hit polygon, including edges belonging
// to sibling triangles. Internal triangulation diagonals are never selectable.
edge_pick :: proc(b: ^Brush, m: Mesh, face: int, point: [3]f32) -> i32 {
	lo, hi := face, face+1
	if len(m.face_poly) == triangle_count(m) {
		for lo > 0 && m.face_poly[lo-1] == m.face_poly[face] do lo -= 1
		for hi < len(m.face_poly) && m.face_poly[hi] == m.face_poly[face] do hi += 1
	}
	best, edge := max(f32), i32(-1)
	for c in 3*lo ..< 3*hi {
		if b.inner != nil && b.inner[c] do continue
		a := m.positions[m.indices[c]]
		d := m.positions[m.indices[c-c%3+(c+1)%3]] - a
		if linalg.dot(d,d) <= 0 do continue
		delta := point - a - d * clamp(linalg.dot(point-a,d)/linalg.dot(d,d), 0, 1)
		if dist := linalg.dot(delta,delta); dist < best {
			best, edge = dist, i32(c)
		}
	}
	if edge >= 0 do if o := b.topo.opp[edge]; o >= 0 do edge = min(edge,o)
	return edge
}

// At a regular quad vertex, the opposite edge shares neither incident
// polygon with the incoming edge. A border follows the border. On triangle
// meshes only follow a unique straight continuation, stopping at forks.
edge_next :: proc(b: ^Brush, m: Mesh, edge, prev, v: i32) -> (corner, vertex: i32) {
	border := b.topo.opp[edge] < 0
	polys := len(m.face_poly) == triangle_count(m)
	incoming := m.positions[v] - m.positions[prev]
	best, second: f32 = -1, -1
	degree, candidates := 0, 0
	corner = -1
	for j in b.ptr[v] ..< b.ptr[v+1] {
		c, w := b.corner[j], b.nbr[j]
		if b.inner != nil && b.inner[c] do continue
		degree += 1
		if w == prev || (b.topo.opp[c] < 0) != border do continue
		if polys && !border {
			a, z := m.face_poly[edge/3], m.face_poly[b.topo.opp[edge]/3]
			x, y := m.face_poly[c/3], m.face_poly[b.topo.opp[c]/3]
			if a == x || a == y || z == x || z == y do continue
		}
		candidates += 1
		out := m.positions[w] - m.positions[v]
		dot := linalg.dot(incoming,out) / max(1e-30, linalg.length(incoming)*linalg.length(out))
		if dot > best { second, best, corner, vertex = best, dot, c, w }
		else do second = max(second, dot)
	}
	if border {
		if candidates != 1 do return -1, -1
	} else if polys {
		if degree != 4 || candidates != 1 do return -1, -1
	} else if best < 0.707 || best-second < 0.05 do return -1, -1
	return
}

edge_selection :: proc(b: ^Brush, m: Mesh, seed: i32, loop: bool) -> []i32 {
	if seed < 0 do return nil
	edges := make([dynamic]i32, context.temp_allocator)
	append(&edges, seed)
	if !loop do return edges[:]
	a, z := i32(m.indices[seed]), i32(m.indices[seed-seed%3+(seed+1)%3])
	seen := make(map[i32]bool, context.temp_allocator)
	seen[seed] = true
	for side in 0 ..< 2 {
		prev, v := side == 0 ? a : z, side == 0 ? z : a
		c := seed
		for {
			next, w := edge_next(b, m, c, prev, v)
			if next < 0 || seen[next] do break
			seen[next] = true
			append(&edges, next)
			c, prev, v = next, v, w
		}
	}
	return edges[:]
}

edge_selection_selftest :: proc(check: proc(failures: ^int, ok: bool, what: string, args: ..any), failures: ^int) {
	m := make_test_cube(2)
	defer mesh_destroy(&m)
	for i in 0 ..< triangle_count(m) do append(&m.face_poly, i32(i/2))
	b: Brush
	brush_prepare(&b, m)
	defer brush_destroy(&b)
	// Pick through the other triangle of a quad. Its diagonal is closer
	// to the face centre but is not an edge of the source polygon.
	seed := edge_pick(&b, m, 0, {1, 0, -0.5})
	check(failures, seed >= 0 && !b.inner[seed] && len(edge_selection(&b, m, seed, false)) == 1, "click selects one polygon edge")
	loop := edge_selection(&b, m, seed, true)
	check(failures, len(loop) == 8, "Alt-click follows closed quad loop (%d edges)", len(loop))
	marks := Seam_Marks{cut = make([]bool, len(m.indices))}
	defer seam_marks_destroy(&marks)
	brush_push_undo(&b, marks)
	brush_set_cut(&b, &marks, seed, true)
	check(failures, edge_toggle(&b, &marks, loop), "Alt-click a marked edge completes the loop")
	n := 0
	for on in marks.cut do if on do n += 1
	check(failures, n == 16 && brush_undo(&b, &marks) && !marks.cut[seed], "loop marks both sides and undoes in one step")
}

// A partly marked loop is completed even if the clicked edge was marked.
edge_toggle :: proc(b: ^Brush, marks: ^Seam_Marks, edges: []i32) -> bool {
	on := false
	for c in edges do if !marks.cut[c] { on = true; break }
	for c in edges do brush_set_cut(b, marks, c, on)
	return on
}
