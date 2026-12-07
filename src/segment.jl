"""The cut-out graph: pixels, seeds, and color capacities."""

"""The input did not paint both sides."""
struct MissingSeedsError <: Exception
    keep::Int
    discard::Int
end

function Base.showerror(io::IO, err::MissingSeedsError)
    print(io, "MissingSeedsError: need at least one Keep seed and one Discard seed")
    print(io, " (Keep cells = $(err.keep), Discard cells = $(err.discard))")
end

"""One working-grid pixel was painted both Keep and Discard."""
struct SeedConflictError <: Exception
    y::Int
    x::Int
end

function Base.showerror(io::IO, err::SeedConflictError)
    print(io, "SeedConflictError: pixel ($(err.y), $(err.x)) on the working grid is painted both Keep and Discard")
end

"""
Mask and cost of one cut-out.

`mask` is `true` on kept pixels, at the same resolution as `image` (the photo
after shrinking). `flow` is the maximum flow. It equals `unary_cost +
boundary_cost`, which is the capacity of the minimum cut. `boundary_edges` is
how many neighbor links the outline crosses.
"""
struct CutResult
    image::Array{Float64,3}
    mask::BitMatrix
    keep::Vector{Tuple{Int,Int}}
    discard::Vector{Tuple{Int,Int}}
    flow::Float64
    phases::Int
    unary_cost::Float64
    boundary_cost::Float64
    boundary_edges::Int
    beta::Float64
    lambda::Float64
end

function Base.show(io::IO, result::CutResult)
    h, w = size(result.mask)
    kept = count(result.mask)
    print(io, "CutResult($(h)×$(w), kept $kept, flow $(result.flow), phases $(result.phases))")
end

function _as_rgb01(image::AbstractArray{<:Real,3})
    size(image, 3) == 3 || error("image must have three color channels, got $(size(image, 3))")
    size(image, 1) >= 1 && size(image, 2) >= 1 || error("image is empty")
    out = Array{Float64,3}(undef, size(image, 1), size(image, 2), 3)
    for i in eachindex(image)
        x = Float64(image[i])
        isfinite(x) || error("image has a non-finite color")
        out[i] = x
    end
    if maximum(out) > 1.5
        out ./= 255
    end
    return out
end

function _points(points)
    out = Tuple{Int,Int}[]
    for p in points
        length(p) == 2 || error("a seed point must be (row, column)")
        push!(out, (Int(p[1]), Int(p[2])))
    end
    return out
end

function _check_bounds(points, h, w, name)
    for (y, x) in points
        (1 <= y <= h && 1 <= x <= w) ||
            error("$name seed ($y, $x) is outside the $(h)×$(w) image")
    end
    return nothing
end

"""Longest side at most `max_side`. The returned size is the working grid."""
function _working_size(h::Int, w::Int, max_side::Int)
    max_side >= 1 || error("max_side must be at least 1")
    long = max(h, w)
    long <= max_side && return h, w
    scale = max_side / long
    return max(1, round(Int, h * scale)), max(1, round(Int, w * scale))
end

"""Average the photo down to `nh` × `nw`. Each output cell is one block of input pixels."""
function _shrink(image::Array{Float64,3}, nh::Int, nw::Int)
    h, w, _ = size(image)
    if nh == h && nw == w
        return image
    end
    out = zeros(Float64, nh, nw, 3)
    for y in 1:nh
        y0 = floor(Int, (y - 1) * h / nh) + 1
        y1 = max(y0, min(h, floor(Int, y * h / nh)))
        for x in 1:nw
            x0 = floor(Int, (x - 1) * w / nw) + 1
            x1 = max(x0, min(w, floor(Int, x * w / nw)))
            n = (y1 - y0 + 1) * (x1 - x0 + 1)
            for yy in y0:y1, xx in x0:x1
                out[y, x, 1] += image[yy, xx, 1]
                out[y, x, 2] += image[yy, xx, 2]
                out[y, x, 3] += image[yy, xx, 3]
            end
            out[y, x, 1] /= n
            out[y, x, 2] /= n
            out[y, x, 3] /= n
        end
    end
    return out
end

"""Which working-grid cell contains the original pixel `(y, x)`."""
function _map_pixel(y::Int, x::Int, h::Int, w::Int, nh::Int, nw::Int)
    yy = clamp(floor(Int, (y - 1) * nh / h) + 1, 1, nh)
    xx = clamp(floor(Int, (x - 1) * nw / w) + 1, 1, nw)
    return yy, xx
end

function _map_seeds(points, h, w, nh, nw)
    cells = Set{Tuple{Int,Int}}()
    for (y, x) in points
        push!(cells, _map_pixel(y, x, h, w, nh, nw))
    end
    return sort!(collect(cells))
end

function _ordered_point(p)
    n = length(p)
    n == 2 || n == 3 || error("a seed point must be (row, column) or (row, column, order)")
    y = Int(p[1])
    x = Int(p[2])
    order = n == 3 ? Int(p[3]) : 0
    return y, x, order
end

"""
Keep the later seed when Keep and Discard land on one working-grid cell.

Each point is `(row, column)` or `(row, column, order)`. A larger order was
painted later and replaces the other label in that cell. If no point carries
an order, both lists are returned unchanged, and `cutout` still raises
`SeedConflictError` for an unordered overlap.
"""
function _prefer_later(keep, discard, h::Int, w::Int, max_side::Int)
    ordered = false
    for points in (keep, discard)
        for p in points
            if length(p) >= 3 && Int(p[3]) > 0
                ordered = true
            end
        end
    end
    ordered || return _points(keep), _points(discard)
    nh, nw = _working_size(h, w, max_side)
    chosen = Dict{Tuple{Int,Int}, NTuple{4,Int}}()
    for (points, label) in ((keep, 1), (discard, 2))
        for p in points
            y, x, order = _ordered_point(p)
            cell = _map_pixel(y, x, h, w, nh, nw)
            prev = get(chosen, cell, nothing)
            if prev === nothing || order > prev[2]
                chosen[cell] = (label, order, y, x)
            end
        end
    end
    keep_out = Tuple{Int,Int}[]
    discard_out = Tuple{Int,Int}[]
    for (label, _, y, x) in values(chosen)
        if label == 1
            push!(keep_out, (y, x))
        else
            push!(discard_out, (y, x))
        end
    end
    return keep_out, discard_out
end

function _color_distance2(a, b)
    d1 = a[1] - b[1]
    d2 = a[2] - b[2]
    d3 = a[3] - b[3]
    return d1 * d1 + d2 * d2 + d3 * d3
end

function _mean_color(image, cells)
    y0, x0 = first(cells)
    same = true
    for (y, x) in cells
        for k in 1:3
            if image[y, x, k] != image[y0, x0, k]
                same = false
            end
        end
    end
    # Identical seed pixels use that color. Averaging them is not exact in floating point.
    if same
        return [image[y0, x0, 1], image[y0, x0, 2], image[y0, x0, 3]]
    end
    μ = zeros(3)
    for (y, x) in cells
        μ[1] += image[y, x, 1]
        μ[2] += image[y, x, 2]
        μ[3] += image[y, x, 3]
    end
    μ ./= length(cells)
    return μ
end

"""
`1 / (2 σ²)`, where `σ²` is the mean squared color difference between neighbors.

Flat regions then have link weight near 1, and a typical color jump has weight
`exp(-1/2)`. A constant photo has no jump, and every link weight is 1.
"""
function _estimate_beta(image::Array{Float64,3})
    h, w, _ = size(image)
    acc = 0.0
    count = 0
    for y in 1:h
        for x in 1:w
            if x < w
                acc += _color_distance2(@view(image[y, x, :]), @view(image[y, x + 1, :]))
                count += 1
            end
            if y < h
                acc += _color_distance2(@view(image[y, x, :]), @view(image[y + 1, x, :]))
                count += 1
            end
        end
    end
    σ2 = acc / max(count, 1)
    return σ2 < 1e-12 ? 0.0 : 1 / (2σ2)
end

"""Cost of separating two neighboring pixels. Similar colors cost more."""
function _boundary_weight(c1, c2, beta::Float64)
    return exp(-beta * _color_distance2(c1, c2))
end

function _pixel_index(y::Int, x::Int, w::Int)
    return (y - 1) * w + x
end

"""
Build the cut-out network.

Neighbor links are undirected: both directions get the color weight, and each
direction's reverse residual link starts at zero. Keep cells are tied to the
source and Discard cells to the sink by a capacity larger than the neighbor
links at any one pixel. An unmarked cell gets a source link equal to the
penalty of calling it Discard, and a sink link equal to the penalty of calling
it Keep. The penalty is squared RGB distance to that seed's mean color.
"""
function _build_network(image, keep, discard, beta, lambda)
    h, w, _ = size(image)
    n = h * w
    source = n + 1
    sink = n + 2
    net = FlowNetwork(n + 2, source, sink)
    incident = zeros(n)
    for y in 1:h
        for x in 1:w
            p = _pixel_index(y, x, w)
            if x < w
                wt = _boundary_weight(@view(image[y, x, :]), @view(image[y, x + 1, :]), beta)
                q = p + 1
                add_arc!(net, p, q, wt)
                add_arc!(net, q, p, wt)
                incident[p] += wt
                incident[q] += wt
            end
            if y < h
                wt = _boundary_weight(@view(image[y, x, :]), @view(image[y + 1, x, :]), beta)
                q = _pixel_index(y + 1, x, w)
                add_arc!(net, p, q, wt)
                add_arc!(net, q, p, wt)
                incident[p] += wt
                incident[q] += wt
            end
        end
    end
    # Larger than every neighbor link at a pixel, so a seed is never worth cutting.
    K = 1.0 + maximum(incident)
    keep_set = Set(keep)
    discard_set = Set(discard)
    μ_keep = _mean_color(image, keep)
    μ_discard = _mean_color(image, discard)
    for y in 1:h
        for x in 1:w
            p = _pixel_index(y, x, w)
            if (y, x) in keep_set
                add_arc!(net, source, p, K)
            elseif (y, x) in discard_set
                add_arc!(net, p, sink, K)
            else
                color = @view image[y, x, :]
                add_arc!(net, source, p, lambda * _color_distance2(color, μ_discard))
                add_arc!(net, p, sink, lambda * _color_distance2(color, μ_keep))
            end
        end
    end
    return net, μ_keep, μ_discard
end

"""Label penalties plus the neighbor links the mask actually cuts."""
function _energy(image, mask, keep, discard, μ_keep, μ_discard, beta, lambda)
    keep_set = Set(keep)
    discard_set = Set(discard)
    unary = 0.0
    h, w = size(mask)
    for y in 1:h
        for x in 1:w
            ((y, x) in keep_set || (y, x) in discard_set) && continue
            penalty_keep = _color_distance2(@view(image[y, x, :]), μ_keep)
            penalty_discard = _color_distance2(@view(image[y, x, :]), μ_discard)
            unary += lambda * (mask[y, x] ? penalty_keep : penalty_discard)
        end
    end
    boundary = 0.0
    edges = 0
    for y in 1:h
        for x in 1:w
            if x < w && mask[y, x] != mask[y, x + 1]
                boundary += _boundary_weight(@view(image[y, x, :]), @view(image[y, x + 1, :]), beta)
                edges += 1
            end
            if y < h && mask[y, x] != mask[y + 1, x]
                boundary += _boundary_weight(@view(image[y, x, :]), @view(image[y + 1, x, :]), beta)
                edges += 1
            end
        end
    end
    return unary, boundary, edges
end

"""
Cut an object out of `image`.

`image` is height × width × 3, RGB in `[0, 1]` or in `0…255`. `keep` and
`discard` are lists of `(row, column)` on that image. The long side is shrunk
to `max_side` before the graph is built. `lambda` weights the soft color
preference against the neighbor links. `beta` prices color jumps; the default
estimates it from the working image.

Throws `MissingSeedsError` if either side has no painted cell on the working
grid, and `SeedConflictError` if one cell is painted both ways.
"""
function cutout(
    image::AbstractArray{<:Real,3},
    keep,
    discard;
    max_side::Int = 80,
    lambda::Real = 1.0,
    beta::Union{Nothing,Real} = nothing,
)
    lambda >= 0 || error("lambda must be non-negative")
    photo = _as_rgb01(image)
    h, w, _ = size(photo)
    keep0 = _points(keep)
    discard0 = _points(discard)
    _check_bounds(keep0, h, w, "Keep")
    _check_bounds(discard0, h, w, "Discard")
    nh, nw = _working_size(h, w, max_side)
    small = _shrink(photo, nh, nw)
    keep_cells = _map_seeds(keep0, h, w, nh, nw)
    discard_cells = _map_seeds(discard0, h, w, nh, nw)
    if isempty(keep_cells) || isempty(discard_cells)
        throw(MissingSeedsError(length(keep_cells), length(discard_cells)))
    end
    for cell in keep_cells
        if cell in discard_cells
            throw(SeedConflictError(cell[1], cell[2]))
        end
    end
    β = beta === nothing ? _estimate_beta(small) : Float64(beta)
    β >= 0 || error("beta must be non-negative")
    λ = Float64(lambda)
    net, μ_keep, μ_discard = _build_network(small, keep_cells, discard_cells, β, λ)
    solved = maximum_flow(net)
    mask = falses(nh, nw)
    for y in 1:nh
        for x in 1:nw
            mask[y, x] = solved.source_side[_pixel_index(y, x, nw)]
        end
    end
    for (y, x) in keep_cells
        mask[y, x] || error("Keep seed ($y, $x) is not on the source side of the minimum cut")
    end
    for (y, x) in discard_cells
        mask[y, x] && error("Discard seed ($y, $x) is on the source side of the minimum cut")
    end
    unary, boundary, edges = _energy(small, mask, keep_cells, discard_cells, μ_keep, μ_discard, β, λ)
    gap = abs(solved.value - unary - boundary)
    if gap > 1e-4 * max(1.0, abs(solved.value)) && gap > 1e-5
        error("max flow $(solved.value) disagrees with the cut-out cost $(unary + boundary)")
    end
    return CutResult(
        small,
        mask,
        keep_cells,
        discard_cells,
        solved.value,
        solved.phases,
        unary,
        boundary,
        edges,
        β,
        λ,
    )
end
