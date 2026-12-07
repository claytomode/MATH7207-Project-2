# Photo cut-out by minimum cut

MATH 7207 mini-project. You paint a few strokes on a photo — "keep this" and "throw this away" — and the program cuts the object out. Under the hood, the cut-out is a minimum cut in a network, found with Dinic's max-flow algorithm. Everything is written in Julia.

## Try it

```
julia --project=. web/server.jl                     # brush page at http://127.0.0.1:8080
julia --project=. demo.jl                           # regenerate figures/
julia --project=. -e "using Pkg; Pkg.test()"        # run the tests
```

On the brush page, left-drag marks Keep and right-drag marks Discard. Pick a sample photo (all public domain) or upload your own — it's processed locally and never leaves your computer.

From code:

```julia
using PhotoCut
scene = disk_scene()
result = cutout(scene.image, scene.keep, scene.discard)
result.mask   # which pixels were kept
result.flow   # cost of the cut (= the max flow)
```

## How it works

Every pixel becomes a node. Add a source (Keep) and a sink (Discard), then connect things up:

- **Painted pixels** get a huge-capacity link to their side, so the cut never overrules your paint.
- **Neighboring pixels** are linked with capacity `exp(-β · color difference²)`. Similar colors are expensive to separate; a sharp color change is cheap. That's what makes the outline snap to edges.
- **Unpainted pixels** get links to both sides, weighted by how much their color resembles each set of seeds (scaled by `λ`).

Cutting the network in two *is* choosing a cut-out, and the cut's cost is exactly how "bad" that cut-out is. The max-flow min-cut theorem says the cheapest cut has the same value as the maximum flow — so we run Dinic's algorithm, and the pixels still reachable from the source at the end are the mask. As a sanity check, the code recomputes the cut cost directly from the mask and errors if it doesn't match the flow.

A tiny example (`hand_network` in the code):

```
        4         2
   s ------> a ------> t
   |         |         ^
 2 |       1 |         | 3
   v         v         |
   b <-------          |
   |___________________|
```

Dinic sends 2 along s-a-t and 2 along s-b-t, then 1 more along s-a-b-t. That's a max flow of 5. At the end only `a` is still reachable from `s`, so the cut is `{s, a}` versus `{b, t}`. The edges crossing it are 2 + 2 + 1 = 5, the same as the flow.

Photos are shrunk before solving (long side 80 px by default, 120 px on the brush page) to keep the graph small.

## What the examples show

| Example | What happens |
| --- | --- |
| [Red disk](figures/disk.png) | Perfect mask. The flow is nearly 0 because the outline sits right on the color edge. |
| [Red ring](figures/ring.png) | Perfect, once the hole is painted Discard. [Unpainted, the hole gets filled in](figures/ring_hole.png) — cutting the inner edge costs more than keeping it. |
| [Shaded disk](figures/shaded.png) | Still perfect. Almost all the cost now comes from pixels not matching the seed color exactly, not from the outline. |
| [Flat color](figures/flat.png) | No edge to follow, so the cut just hugs the Keep brush stroke. |
| [Faint disk](figures/faint.png) | The disk's edge is weaker than the noise, so the cut misses it and keeps only the paint. A real limitation. |
| [Thin line](figures/line.png) | Works at full size, but [shrinking blurs the line into the background](figures/line_shrunk.png). Fine detail like hair doesn't survive downsizing. |

Forgetting to paint one side gives a clear `MissingSeedsError`.

The tests check Dinic on a small hand-worked network, the textbook CLRS example (flow 23), and 30 random networks where every possible cut is checked by brute force.

## Sources

- Ford & Fulkerson — the max-flow min-cut theorem
- Dinic (1970) — the max-flow algorithm
- Boykov & Jolly (2001) — turning a cut-out into a minimum cut (I use distance to the seed's average color instead of their histograms)
- Cormen, Leiserson, Rivest & Stein — the test network
