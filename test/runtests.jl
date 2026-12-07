using Test
using PhotoCut
using Random

function _forward(net, u, v)
    for arc in net.adj[u]
        if arc.to == v && arc.original > 0
            return arc
        end
    end
    error("no forward arc $u → $v")
end

"Cheapest s-t cut by trying every subset of the nodes that are neither s nor t."
function _min_cut_value(caps::Dict{Tuple{Int,Int},Float64}, n, s, t)
    mids = [i for i in 1:n if i != s && i != t]
    best = Inf
    for mask in 0:(2^length(mids) - 1)
        side = falses(n)
        side[s] = true
        for k in eachindex(mids)
            if (mask >> (k - 1)) & 1 == 1
                side[mids[k]] = true
            end
        end
        cost = 0.0
        for ((u, v), c) in caps
            if side[u] && !side[v]
                cost += c
            end
        end
        best = min(best, cost)
    end
    return best
end

function _seeds_sit_on_truth(scene)
    for (y, x) in scene.keep
        scene.truth[y, x] || return false
    end
    for (y, x) in scene.discard
        scene.truth[y, x] && return false
    end
    return true
end

@testset "hand network" begin
    net = hand_network()
    result = maximum_flow(net)
    # s→a 4, s→b 2, a→t 2, b→t 3, a→b 1.
    # Phase 1: s-a-t sends 2, s-b-t sends 2. Phase 2: s-a-b-t sends 1.
    @test result.value == 5
    @test result.phases == 2
    @test result.source_side == [true, true, false, false]
    @test cut_capacity(net, result.source_side) == 5
    @test result.source_side[net.source]
    @test !result.source_side[net.sink]
end

@testset "reverse residual" begin
    # s → a → t. Capacities 5 and 3. The flow is 3.
    # Sending it frees 3 on each reverse link.
    net = FlowNetwork(3, 1, 3)
    add_arc!(net, 1, 2, 5.0)
    add_arc!(net, 2, 3, 3.0)
    result = maximum_flow(net)
    @test result.value == 3
    sa = _forward(net, 1, 2)
    at = _forward(net, 2, 3)
    @test sa.cap == 2
    @test net.adj[2][sa.rev].cap == 3
    @test at.cap == 0
    @test net.adj[3][at.rev].cap == 3
    @test cut_capacity(net, result.source_side) == 3
end

@testset "CLRS network" begin
    # CLRS, the running example in the max-flow chapter. Published value 23.
    # s=1, v1=2, v2=3, v3=4, v4=5, t=6.
    edges = (
        (1, 2, 16.0),
        (1, 3, 13.0),
        (2, 4, 12.0),
        (2, 3, 10.0),
        (3, 2, 4.0),
        (3, 5, 14.0),
        (4, 3, 9.0),
        (4, 6, 20.0),
        (5, 4, 7.0),
        (5, 6, 4.0),
    )
    net = FlowNetwork(6, 1, 6)
    caps = Dict{Tuple{Int,Int},Float64}()
    for (u, v, c) in edges
        add_arc!(net, u, v, c)
        caps[(u, v)] = c
    end
    result = maximum_flow(net)
    @test result.value == 23
    @test _min_cut_value(caps, 6, 1, 6) == 23
    @test cut_capacity(net, result.source_side) ≈ result.value atol = 1e-8
end

@testset "random networks against every cut" begin
    Random.seed!(7207)
    for _ in 1:30
        n = 5
        s, t = 1, 2
        net = FlowNetwork(n, s, t)
        caps = Dict{Tuple{Int,Int},Float64}()
        for u in 1:n, v in 1:n
            u == v && continue
            rand() < 0.45 || continue
            c = Float64(rand(1:6))
            add_arc!(net, u, v, c)
            caps[(u, v)] = c
        end
        result = maximum_flow(net)
        best = _min_cut_value(caps, n, s, t)
        @test result.value ≈ best atol = 1e-8
        @test cut_capacity(net, result.source_side) ≈ result.value atol = 1e-8
        @test result.source_side[s]
        @test !result.source_side[t]
    end
end

@testset "red disk" begin
    scene = disk_scene()
    @test _seeds_sit_on_truth(scene)
    for lambda in (0.0, 1.0)
        result = cutout(scene.image, scene.keep, scene.discard; lambda = lambda)
        @test result.mask == scene.truth
        @test result.unary_cost + result.boundary_cost ≈ result.flow atol = 1e-5
    end
    scaled = cutout(scene.image .* 255, scene.keep, scene.discard)
    @test scaled.mask == scene.truth
end

"The outside brush used by the ring, without the paint in the hole."
_brush_outside_only() = Tuple{Int,Int}[(2 + dy, 2 + dx) for dy in -1:1 for dx in -1:1]

@testset "ring and the hole seed" begin
    scene = ring_scene()
    @test _seeds_sit_on_truth(scene)
    painted = cutout(scene.image, scene.keep, scene.discard; beta = 10.0, lambda = 0.0)
    @test painted.mask == scene.truth
    # Without the hole seed the inner edge is extra cost, so the hole stays Keep.
    c = 21
    filled = cutout(scene.image, scene.keep, _brush_outside_only(); beta = 10.0, lambda = 0.0)
    @test filled.mask[c, c]
    @test filled.mask[c, c + 12]
    @test !filled.mask[2, 2]
    @test count(filled.mask) > count(scene.truth)
end

@testset "shaded disk" begin
    scene = shaded_scene()
    @test _seeds_sit_on_truth(scene)
    result = cutout(scene.image, scene.keep, scene.discard)
    @test result.mask == scene.truth
    @test result.unary_cost > 1
    @test result.boundary_cost < 0.05 * result.boundary_edges
end

@testset "flat color hugs the paint" begin
    scene = flat_scene()
    result = cutout(scene.image, scene.keep, scene.discard)
    @test result.mask == scene.truth
    @test result.flow == 12
    @test result.boundary_edges == 12
    @test result.unary_cost == 0
end

@testset "thin line" begin
    scene = line_scene()
    @test _seeds_sit_on_truth(scene)
    result = cutout(scene.image, scene.keep, scene.discard; lambda = 0.0, max_side = 40)
    @test result.mask == scene.truth
end

@testset "shrink a half-red image" begin
    scene = half_scene()
    @test _seeds_sit_on_truth(scene)
    result = cutout(scene.image, scene.keep, scene.discard; max_side = 8, lambda = 0.0)
    h, w = size(result.mask)
    @test (h, w) == (8, 8)
    @test all(result.mask[:, 1:4])
    @test !any(result.mask[:, 5:8])
    @test all(result.mask[y, x] for (y, x) in result.keep)
    @test all(!result.mask[y, x] for (y, x) in result.discard)
end

@testset "missing seeds and bad paint" begin
    scene = disk_scene()
    @test_throws MissingSeedsError cutout(scene.image, Tuple{Int,Int}[], scene.discard)
    @test_throws MissingSeedsError cutout(scene.image, scene.keep, Tuple{Int,Int}[])
    @test_throws ErrorException cutout(scene.image, [(0, 1)], scene.discard)
    @test_throws ErrorException cutout(scene.image, scene.keep, [(1, 50)])
    image = zeros(8, 8, 3)
    @test_throws SeedConflictError cutout(image, [(1, 1)], [(2, 2)]; max_side = 2)
    kept, dropped = PhotoCut._prefer_later([(1, 1, 2)], [(2, 2, 1)], 8, 8, 2)
    @test kept == [(1, 1)]
    @test isempty(dropped)
    kept, dropped = PhotoCut._prefer_later([(1, 1, 1)], [(2, 2, 2)], 8, 8, 2)
    @test isempty(kept)
    @test dropped == [(2, 2)]
    kept, dropped = PhotoCut._prefer_later([(1, 1, 1)], [(8, 8, 2)], 8, 8, 8)
    @test kept == [(1, 1)]
    @test dropped == [(8, 8)]
end

@testset "faint disk does not recover the object" begin
    scene = faint_scene()
    result = cutout(scene.image, scene.keep, scene.discard; lambda = 0.0)
    @test all(result.mask[y, x] for (y, x) in result.keep)
    @test all(!result.mask[y, x] for (y, x) in result.discard)
    # The outline of the paint is cheaper than the buried disk edge.
    @test count(result.mask) == length(scene.keep)
    @test count(scene.truth) > 10 * count(result.mask)
end
