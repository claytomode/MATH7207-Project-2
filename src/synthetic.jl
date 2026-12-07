"""Small pictures with a known Keep set, for the tests and the demo."""

struct Scene
    name::String
    image::Array{Float64,3}
    truth::BitMatrix
    keep::Vector{Tuple{Int,Int}}
    discard::Vector{Tuple{Int,Int}}
end

const RED = (0.86, 0.15, 0.12)
const GREEN = (0.16, 0.55, 0.22)
const ORANGE = (0.90, 0.42, 0.12)

function _canvas(n::Int, color)
    image = zeros(Float64, n, n, 3)
    for k in 1:3
        image[:, :, k] .= color[k]
    end
    return image
end

function _brush(y::Int, x::Int)
    return Tuple{Int,Int}[(y + dy, x + dx) for dy in -1:1 for dx in -1:1]
end

"Squared distance from the center pixel of an `n` × `n` grid."
function _radius2(n::Int, y::Int, x::Int)
    c = (n + 1) / 2
    return (y - c)^2 + (x - c)^2
end

"""Red disk on a green field. The truth is the disk."""
function disk_scene(; n::Int = 41, radius::Int = 15)
    image = _canvas(n, GREEN)
    truth = falses(n, n)
    limit = Float64(radius^2)
    for y in 1:n, x in 1:n
        if _radius2(n, y, x) <= limit
            image[y, x, :] .= RED
            truth[y, x] = true
        end
    end
    c = (n + 1) ÷ 2
    return Scene("Red disk", image, truth, _brush(c, c), _brush(2, 2))
end

"""Red ring. Discard is painted in the hole and outside the ring."""
function ring_scene(; n::Int = 41, inner::Int = 8, outer::Int = 16, keep_at::Int = 12)
    image = _canvas(n, GREEN)
    truth = falses(n, n)
    for y in 1:n, x in 1:n
        d2 = _radius2(n, y, x)
        if inner^2 <= d2 <= outer^2
            image[y, x, :] .= RED
            truth[y, x] = true
        end
    end
    c = (n + 1) ÷ 2
    discard = vcat(_brush(c, c), _brush(2, 2))
    return Scene("Red ring", image, truth, _brush(c, c + keep_at), discard)
end

"""
Same red disk, with a left-to-right shade so pixels are not identical to the seed.

The truth is still the disk. Label penalties are no longer zero.
"""
function shaded_scene(; n::Int = 41, radius::Int = 15)
    image = zeros(Float64, n, n, 3)
    truth = falses(n, n)
    limit = Float64(radius^2)
    for y in 1:n, x in 1:n
        t = (x - 1) / (n - 1)
        if _radius2(n, y, x) <= limit
            image[y, x, 1] = 0.62 + 0.30 * t
            image[y, x, 2] = 0.12
            image[y, x, 3] = 0.10
            truth[y, x] = true
        else
            image[y, x, 1] = 0.12
            image[y, x, 2] = 0.38 + 0.22 * t
            image[y, x, 3] = 0.16
        end
    end
    c = (n + 1) ÷ 2
    return Scene("Shaded disk", image, truth, _brush(c, c), _brush(2, 2))
end

"""
One flat color. There is no cheap color edge, so the cut hugs the Keep paint.

The truth is the 3×3 Keep seed, not a larger object.
"""
function flat_scene(; n::Int = 41)
    image = _canvas(n, ORANGE)
    c = (n + 1) ÷ 2
    keep = _brush(c, c)
    truth = falses(n, n)
    for (y, x) in keep
        truth[y, x] = true
    end
    discard = Tuple{Int,Int}[]
    for i in 1:n
        push!(discard, (1, i), (n, i))
        if 1 < i < n
            push!(discard, (i, 1), (i, n))
        end
    end
    return Scene("Flat color", image, truth, keep, discard)
end

"""
Left half red, right half green. Used to check shrinking.

`max_side` should be even and smaller than `n` so each side survives.
"""
function half_scene(; n::Int = 16)
    image = _canvas(n, GREEN)
    truth = falses(n, n)
    for y in 1:n, x in 1:(n ÷ 2)
        image[y, x, :] .= RED
        truth[y, x] = true
    end
    return Scene("Half and half", image, truth, _brush(n ÷ 2, n ÷ 4), _brush(n ÷ 2, 3n ÷ 4))
end

"""
A one-pixel red row on green. Shrinking mixes the row into the rows around it.
"""
function line_scene(; n::Int = 40)
    image = _canvas(n, GREEN)
    row = n ÷ 2
    truth = falses(n, n)
    for x in 1:n
        image[row, x, :] .= RED
        truth[row, x] = true
    end
    keep = [(row, x) for x in (row - 2):(row + 2)]
    discard = vcat(_brush(row ÷ 3, row), _brush(n - row ÷ 3, row))
    return Scene("Thin line", image, truth, keep, discard)
end

"""
Disk whose color is only slightly off the background, plus pixel noise.

`gap` is the red-channel step. `noise` is the half-width of the deterministic jitter.
With `lambda = 0` the color model cannot rescue a boundary that noise has buried.
"""
function faint_scene(; n::Int = 41, radius::Int = 15, gap::Float64 = 0.02, noise::Float64 = 0.12)
    image = zeros(Float64, n, n, 3)
    truth = falses(n, n)
    limit = Float64(radius^2)
    base = 0.48
    for y in 1:n, x in 1:n
        jitter = noise * sin(y * 12.9898 + x * 78.233)
        on = _radius2(n, y, x) <= limit
        level = base + (on ? gap : 0.0) + jitter
        image[y, x, 1] = level
        image[y, x, 2] = 0.22 + 0.5 * jitter
        image[y, x, 3] = 0.20 - 0.5 * jitter
        truth[y, x] = on
    end
    c = (n + 1) ÷ 2
    # A long Discard seed. A 3×3 in the corner is cheaper to cut off than the
    # Keep brush, which would hide the failure this scene is meant to show.
    discard = Tuple{Int,Int}[]
    for i in 1:n
        push!(discard, (1, i), (n, i))
        if 1 < i < n
            push!(discard, (i, 1), (i, n))
        end
    end
    return Scene("Faint disk", image, truth, _brush(c, c), discard)
end
