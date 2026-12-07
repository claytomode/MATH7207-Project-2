"""Dinic's maximum flow, and the source side of the minimum cut."""

const RESIDUAL_EPS = 1e-9

"""One directed residual link. `original` is the capacity before any flow."""
mutable struct Arc
    to::Int
    rev::Int
    cap::Float64
    original::Float64
end

"""
A flow network on nodes `1:n`.

`adj[u]` lists the residual links out of `u`. Each call to `add_arc!` stores
the forward link and a reverse link whose capacity starts at zero.
"""
struct FlowNetwork
    n::Int
    source::Int
    sink::Int
    adj::Vector{Vector{Arc}}
    function FlowNetwork(n::Int, source::Int, sink::Int)
        n >= 2 || error("a flow network needs at least a source and a sink")
        (1 <= source <= n && 1 <= sink <= n && source != sink) ||
            error("source and sink must be distinct nodes in 1:$n")
        return new(n, source, sink, [Arc[] for _ in 1:n])
    end
end

"""
Add a directed link `u → v` of capacity `cap`.

The reverse link `v → u` is created with capacity zero. Pushing flow on one
adds the same amount to the other.
"""
function add_arc!(net::FlowNetwork, u::Int, v::Int, cap::Real)
    (1 <= u <= net.n && 1 <= v <= net.n) || error("arc ($u, $v) is outside the network")
    u != v || error("arc ($u, $v) is a self-loop")
    cap >= 0 || error("capacity must be non-negative")
    c = Float64(cap)
    push!(net.adj[u], Arc(v, length(net.adj[v]) + 1, c, c))
    push!(net.adj[v], Arc(u, length(net.adj[u]), 0.0, 0.0))
    return nothing
end

struct FlowResult
    value::Float64
    phases::Int
    source_side::BitVector
end

function Base.show(io::IO, result::FlowResult)
    n = count(result.source_side)
    print(io, "FlowResult(value = $(result.value), phases = $(result.phases), source side = $n nodes)")
end

"""
Label each node by its hop distance from the source.

Only links with residual capacity are used. Returns true when the sink
receives a label. The labels are the level graph: a later search may step
from `u` to `v` only when `level[v] == level[u] + 1`.
"""
function _level_graph!(net::FlowNetwork, level::Vector{Int})
    fill!(level, -1)
    level[net.source] = 0
    queue = Int[net.source]
    head = 1
    while head <= length(queue)
        u = queue[head]
        head += 1
        for arc in net.adj[u]
            v = arc.to
            if arc.cap > RESIDUAL_EPS && level[v] < 0
                level[v] = level[u] + 1
                push!(queue, v)
            end
        end
    end
    return level[net.sink] >= 0
end

"""
Walk one source-to-sink path in the level graph and push flow along it.

The walk only steps to a node one level higher, so it cannot loop. `next_arc`
remembers how far the walk has already scanned from each node in this phase.
Links before that index are already blocked, and a blocked node stays blocked:
pushing flow only opens reverse links, and a reverse link steps down a level,
so it is not a legal step in this level graph.
"""
function _augment!(net::FlowNetwork, level::Vector{Int}, next_arc::Vector{Int})
    path = Int[net.source]
    used = Int[]
    while !isempty(path)
        u = path[end]
        if u == net.sink
            f = Inf
            for k in eachindex(used)
                f = min(f, net.adj[path[k]][used[k]].cap)
            end
            for k in eachindex(used)
                arc = net.adj[path[k]][used[k]]
                arc.cap = max(arc.cap - f, 0.0)
                net.adj[arc.to][arc.rev].cap += f
            end
            return f
        end
        found = false
        adj = net.adj[u]
        while next_arc[u] <= length(adj)
            i = next_arc[u]
            arc = adj[i]
            if arc.cap > RESIDUAL_EPS && level[arc.to] == level[u] + 1
                push!(path, arc.to)
                push!(used, i)
                found = true
                break
            end
            next_arc[u] += 1
        end
        if !found
            pop!(path)
            isempty(path) && return 0.0
            pop!(used)
            next_arc[path[end]] += 1
        end
    end
    return 0.0
end

"""
Maximum flow from the source to the sink, and one minimum cut.

Each phase builds a level graph and then sends flow along every source-to-sink
path in it. The sink's level rises every phase, so there are at most `n - 1`
phases. When a phase cannot reach the sink, the flow is maximum. The nodes
labeled by that last search are the source side of a minimum cut: no residual
link leaves the set, so its capacity equals the flow.
"""
function maximum_flow(net::FlowNetwork)
    level = fill(-1, net.n)
    total = 0.0
    phases = 0
    arc_count = sum(length(arcs) for arcs in net.adj; init = 0)
    while _level_graph!(net, level)
        phases += 1
        phases < net.n || error("Dinic did not stop after $(net.n - 1) phases")
        next_arc = ones(Int, net.n)
        augments = 0
        while true
            pushed = _augment!(net, level, next_arc)
            pushed > RESIDUAL_EPS || break
            total += pushed
            augments += 1
            augments <= arc_count + 1 || error("the blocking flow did not finish")
        end
    end
    return FlowResult(total, phases, level .>= 0)
end

"""
Capacity of the cut `(side, the rest)`.

This sums original capacities of links that leave `side`. Reverse links have
original capacity zero, so they are not counted. When `side` is the source
side returned by `maximum_flow`, this equals the flow value.
"""
function cut_capacity(net::FlowNetwork, side::AbstractVector{Bool})
    length(side) == net.n || error("the cut side has length $(length(side)), the network has $(net.n) nodes")
    total = 0.0
    for u in 1:net.n
        side[u] || continue
        for arc in net.adj[u]
            if arc.original > 0 && !side[arc.to]
                total += arc.original
            end
        end
    end
    return total
end

"""
Worked network used in the README and the tests.

Nodes are `s = 1`, `a = 2`, `b = 3`, `t = 4`.

```
        4         2
   s ------> a ------> t
   |         |         ^
 2 |       1 |         | 3
   v         v         |
   b <-------          |
   |___________________|
```

The maximum flow is 5. Phase 1 sends 2 on `s-a-t` and 2 on `s-b-t`.
Phase 2 sends 1 on `s-a-b-t`. The source side is `{s, a}`. The links that
leave it are `s→b` (2), `a→t` (2), and `a→b` (1).
"""
function hand_network()
    net = FlowNetwork(4, 1, 4)
    add_arc!(net, 1, 2, 4.0)
    add_arc!(net, 1, 3, 2.0)
    add_arc!(net, 2, 4, 2.0)
    add_arc!(net, 3, 4, 3.0)
    add_arc!(net, 2, 3, 1.0)
    return net
end
