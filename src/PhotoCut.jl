"""
Photo cut-out by minimum cut (MATH 7207).

Dinic's algorithm on a flow network. The cut-out is built on top of this solver.
"""
module PhotoCut

include("flow.jl")

export Arc, FlowNetwork, FlowResult
export add_arc!, maximum_flow, cut_capacity, hand_network

end
