# Photo cut-out by minimum cut

MATH 7207 mini-project. A Keep seed and a Discard seed on a photo become a minimum cut. Dinic's algorithm computes that cut. The program is Julia, same as the other work in the course, so it runs without a Rust toolchain.

```
julia --project=. demo.jl
julia --project=. -e "using Pkg; Pkg.test()"
julia --project=. web/server.jl
```

The last command serves http://127.0.0.1:8080. Left-drag paints a Keep mark and right-drag paints a Discard mark, one brush. On the page those marks are the seeds. The page calls the same `cutout` function. Painting over a mark replaces it, including when both paints fall in one cell of the smaller grid. A photo is solved with the long side at 120 pixels, and the mask is drawn on the larger preview. Feather blurs that outline for display. The flow is still the hard cut. The sample photos are public domain. An uploaded photo is resized on this computer; nothing leaves it.

`demo.jl` rewrites `figures/` and `figures/results.txt`. Cyan marks are Keep. Magenta marks are Discard. The outline is the kept pixels that touch a discarded neighbor. The cut-out is the kept pixels on a checkerboard.

```julia
using PhotoCut
scene = disk_scene()
result = cutout(scene.image, scene.keep, scene.discard)
result.mask   # kept pixels
result.flow   # cost of the cut, equal to the maximum flow
```

`image` is height × width × 3, with colors in `[0, 1]` or in `0…255`. `keep` and `discard` are lists of `(row, column)`. `lambda` weights the color preference. `beta` prices color jumps; the default estimates it from the picture.

## Why a maximum flow is the cut-out

The cut-out is a partition of the pixels into Keep and Discard. A good partition does three things:

1. It obeys the paint. A pixel you marked Keep stays Keep, and a pixel you marked Discard stays Discard.
2. It prefers to split neighbors whose colors differ, and to leave neighbors whose colors agree on the same side.
3. An unmarked pixel goes to the side its color resembles.

Those three wishes are the capacities of one network. The source stands for Keep. The sink stands for Discard. One node per pixel sits between them.

| Link | Capacity | Cutting it means |
| --- | --- | --- |
| Source → Keep pixel | Larger than the other links at that pixel | Calling a Keep seed Discard. A minimum cut will not pay this. |
| Discard pixel → sink | Same, larger than the other links at that pixel | Calling a Discard seed Keep. Same reason. |
| Pixel ↔ neighbor, both directions | `exp(-β ‖color difference‖²)` | Splitting those two pixels. Similar colors are expensive. A sharp change is cheap, so the outline follows the edge of the object. |
| Source → unmarked pixel | `λ` times the squared RGB distance to the Discard seeds | Labeling that pixel Discard. |
| Unmarked pixel → sink | `λ` times the squared RGB distance to the Keep seeds | Labeling that pixel Keep. |

`β` is `1 / (2σ²)`, with `σ²` the average squared color step between neighbors. Inside a flat region the link capacity is about 1. Across a typical step it is about `exp(-1/2)`. `λ` is the weight of the color preference. The default is 1. Set it to 0 and only the paint and the color edges remain.

A cut is a set of links whose removal puts the source and the sink in different pieces. Its cost is the sum of their capacities. Read the partition off the cut: pixels still attached to the source are the object, and pixels left with the sink are the background. The cost is then exactly the penalty of that partition. Each unmarked pixel pays the penalty of the label it received, and each neighbor pair pays the color price if the partition splits them. The seed links are not in the cut, so the paint contributes nothing.

Every flow from the source to the sink is at most every cut. The flow has to cross the cut, and each link can carry only its capacity. So the maximum flow is at most the minimum cut.

Dinic pushes a feasible flow. When it stops, no residual path from the source to the sink remains. Let S be the nodes still reachable from the source along residual capacity. The sink is not in S. Every link that leaves S is full, otherwise the search would have crossed it. Every link that enters S carries no flow, otherwise its reverse residual link would leave S and the search would have crossed that. The net flow out of S is therefore the capacity of the cut `(S, the rest)`, and the net flow out of S is the value of the flow. A cut whose capacity equals a flow is a minimum cut, and that flow is maximum.

The pixels in S are the mask. The flow value is the cost of the cut-out. The code checks this from the other direction: it adds the label penalties and the neighbor prices on the mask, and it errors if that sum disagrees with the flow.

Each directed link is stored with a reverse link that starts at capacity zero. Pushing `f` along a link subtracts `f` from it and adds `f` to the reverse. That is what lets a later path send the flow back. A neighbor link is undirected, so each direction is entered on its own at the color price, and each of those has a reverse that starts at zero.

The seed capacities are safe for the same residual reason. The capacity `K` on a seed is larger than the sum of the neighbor links at that pixel. A Keep pixel cannot push `K` onward, so the link from the source never fills and the pixel stays reachable. A Discard pixel cannot receive `K` from its neighbors, so its link to the sink never fills. If that pixel were reachable, the sink would be reachable too, and the flow would not be maximum.

## Dinic's algorithm

The photo is shrunk so the long side is at most 80 pixels, and the seeds are read onto that grid. If either side is missing, the run stops with `MissingSeedsError`. If one cell received both paints, it stops with `SeedConflictError`.

Then:

1. Build the level graph. Breadth-first search from the source, using only links that still have residual capacity. Each reached node is labeled with its distance in hops. If the sink has no label, stop.
2. Depth-first search from the source, stepping only to a node whose label is exactly one higher. The walk cannot loop. At the sink, let `f` be the smallest residual capacity on the path. Subtract `f` from each forward link and add `f` to each reverse link.
3. Repeat the search until every such path is blocked. That is one phase. The sink's label rises every phase, so there are at most `n - 1` phases. Then go back to step 1.

The search remembers how far it has already scanned from each node in the current phase. Links before that index are blocked, and blocking a node stays valid for the rest of the phase: pushing flow only opens reverse links, and a reverse link steps down a level.

## A cut computed by hand

`hand_network` is four nodes. `s → a` has capacity 4, `s → b` has 2, `a → t` has 2, `b → t` has 3, and `a → b` has 1.

```
s --4--> a --2--> t
|        |
2        1
v        v
b ------3------> t
```

Phase 1 uses the shortest paths. `s-a-t` sends 2, limited by `a → t`. `s-b-t` sends 2, limited by `s → b`. The flow is 4. `a → b` is not on a shortest path: `a` and `b` are both one hop from `s`.

Phase 2. `s → a` still has 2 left, `a → b` has 1, and `b → t` has 1 left. `s-a-b-t` sends 1. The flow is 5, and no path remains.

`s → a` still has residual capacity, so `a` is reachable. `b` and `t` are not. The source side is `{s, a}`. The links that leave it are `s → b` (2), `a → t` (2), and `a → b` (1). The cut costs 5, the same as the flow. The test checks the flow, the source side, the cut capacity, and the same equality on the network from CLRS (flow 23) and on 30 random networks, where every `s`-`t` cut is enumerated.

On the path `s → a → t` with capacities 5 and 3, the flow is 3. The forward residual of `s → a` is 2 and its reverse holds 3. Sending flow one way frees that much the other way.

## Figures

### Red disk

One Keep brush in the disk, one Discard brush in the corner. The mask matches the disk: 709 pixels, nothing wrong. The flow is 0.000224, all of it boundary, across 124 links. The mean capacity on the outline is `1.8e-6`. The same links inside the disk would cost about 1 each. The outline is cheap because it sits on the color edge, which is why the flow is almost zero. Label penalties are zero because every pixel matches its side's seed color.

![Red disk. The outline follows the color edge.](figures/disk.png)

### Red ring

Keep is on the ring. Discard is in the hole and outside it. The mask is the ring: 604 pixels, nothing wrong. The flow is 0.0375 across 192 links, the inner edge and the outer edge together.

If the hole is not painted, and `β = 10` so the color edge is cheap but not free, the minimum cut fills the hole. Cutting the inner edge as well would cost more, and nothing forces the hole onto the sink. With the hole painted, the mask is the ring. 797 pixels kept versus 604.

![Red ring. Both edges of the ring are in the cut.](figures/ring.png)

![The hole stays until it is painted Discard.](figures/ring_hole.png)

### Shaded disk

Same disk, lighter toward the right, so a pixel is not a copy of the seed. The mask still matches: 709 pixels, nothing wrong. The flow is 18.78. Label penalties are 18.77 of that, and the boundary is 0.00425 across the same 124 links. The outline is still almost free. The cost is the shaded pixels not matching the seed color exactly. A wrong label would pay the distance to the other side instead, and that distance is larger, so the cut keeps the disk.

![Shaded disk. The cost is the label penalties, not the outline.](figures/shaded.png)

### Flat color

The whole picture is one orange. Every neighbor link has capacity 1, and both seed colors are the same orange, so the label penalties are zero. The cheapest cut is the perimeter of the 3×3 Keep brush: 12 links, flow exactly 12. The mask is those 9 pixels. There is no object edge to follow, so the cut hugs the paint.

![Flat color. The cut is the perimeter of the Keep seed.](figures/flat.png)

### Faint disk

A disk of the same shape is buried in noise. The step at its edge is smaller than the jitter, and `λ = 0`, so the color preference cannot rescue it. A link on the disk edge is not cheaper than a link in the noise. The cut is again the 12 links around the Keep brush. The flow is 8.84, mean capacity 0.74 on those links. The hidden disk has 709 pixels. The mask keeps 9.

![Faint disk. The cut keeps the paint and misses the disk.](figures/faint.png)

### Thin line, and shrinking

At full resolution the red row is the mask: 40 pixels, nothing wrong. The flow is about `3e-7`, across 80 links. The two long edges of the row are almost free.

Shrinking the 40×40 photo to 10×10 averages the row with the three green rows in its block. The red-channel gap falls from 0.700 to 0.175, which is a quarter of the original gap. The coarse mask keeps that one muddy row: 10 pixels, each standing for a 4×4 block of the photo. The hair cannot stay one pixel thick. In the figure the coarse grid is drawn at the same size as the original, so the row looks four times thicker.

![The line, before shrinking.](figures/line.png)

![Shrinking mixes the line into the background.](figures/line_shrunk.png)

A 16×16 picture that is red on the left and green on the right, shrunk to 8×8, still cuts on the color edge. The left half is Keep and the right half is Discard.

### No Discard seed

```
MissingSeedsError: need at least one Keep seed and one Discard seed (Keep cells = 9, Discard cells = 0)
```

## Sources

Ford and Fulkerson: the max-flow min-cut theorem.
Dinic (1970): the maximum-flow algorithm.
Boykov and Jolly (2001): the graph that turns a cut-out into a minimum cut. The color penalty here is squared distance to the seed mean, not their histogram.
Cormen, Leiserson, Rivest, and Stein: the 23-flow network used as a check.
