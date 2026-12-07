"""
Photo cut-out by minimum cut (MATH 7207).

A cut-out is a partition of the pixels into Keep and Discard. The partition
should obey the paint, prefer a boundary where the color changes, and give an
unmarked pixel to the side its color resembles. Those three wishes are the
capacities of one `s`-`t` network. A minimum cut in that network is the
cut-out.

The source means Keep and the sink means Discard.

- A Keep pixel is tied to the source, and a Discard pixel to the sink, by a
  capacity larger than the other links at that pixel. Cutting a seed costs
  more than cutting every neighbor link around the pixel, so a minimum cut
  never does it.
- Neighbors are joined in both directions. The capacity is
  `exp(-β ||color difference||²)`. Similar colors are expensive to cut. A
  sharp change is cheap, so the outline follows the edge of the object.
- An unmarked pixel has a link from the source equal to the penalty of
  labeling it Discard, and a link to the sink equal to the penalty of
  labeling it Keep. The penalty is squared RGB distance to that side's mean
  seed color. Exactly one of the two links is cut, and the cut pays the
  penalty of the label it chose.

The capacity of this cut is the energy of the partition. Every `s`-`t` flow
is at most every `s`-`t` cut, because the flow has to cross the cut and each
link can carry only its capacity. So the maximum flow is at most the minimum
cut. Dinic's algorithm pushes a feasible flow. When it stops, the residual
network has no source-to-sink path. The nodes still reachable from the source
form a cut whose forward links are full and whose incoming links carry no
flow, so the cut's capacity equals the flow. A cut that meets a flow is a
minimum cut, and that flow is maximum. The reachable pixels are the mask.
The flow value is the cost of the cut-out.

Each directed link is stored with a reverse link that starts at capacity
zero. Sending flow one way frees that much capacity the other way. A neighbor
link is undirected, so each direction is its own link at the color price,
and each of those has a reverse that starts at zero.
"""
module PhotoCut

include("flow.jl")
include("segment.jl")
include("synthetic.jl")

export Arc, FlowNetwork, FlowResult
export add_arc!, maximum_flow, cut_capacity, hand_network
export CutResult, MissingSeedsError, SeedConflictError, cutout
export Scene
export disk_scene, ring_scene, shaded_scene, flat_scene, half_scene, line_scene, faint_scene

end
