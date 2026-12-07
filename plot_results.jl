# Figures for the demo. Seeds, the outline, and the cut-out.

using Plots
using Colors
using Printf

const KEEP_COLOR = (0.05, 0.90, 0.95)
const DISCARD_COLOR = (0.95, 0.15, 0.80)
const OUTLINE_COLOR = (1.0, 0.92, 0.10)

function save_cut_figure(directory, filename, result::CutResult; title::AbstractString, note::AbstractString = "")
    mkpath(directory)
    seeds = _stamp(_stamp(copy(result.image), result.keep, KEEP_COLOR), result.discard, DISCARD_COLOR)
    outline = _outline(result.image, result.mask)
    cut = _composite(result.image, result.mask)
    caption = isempty(note) ? title : title * "\n" * note
    fig = plot(
        _panel(seeds, "Seeds"),
        _panel(outline, "Outline"),
        _panel(cut, "Cut-out"),
        layout = (1, 3),
        size = (1080, 420),
        plot_title = caption,
        plot_titlefontsize = 11,
        plot_titlevspan = 0.14,
    )
    path = joinpath(directory, filename * ".png")
    savefig(fig, path)
    return path
end

function save_miss_figure(directory, filename, result::CutResult, truth_image; title::AbstractString, note::AbstractString = "")
    mkpath(directory)
    seeds = _stamp(_stamp(copy(result.image), result.keep, KEEP_COLOR), result.discard, DISCARD_COLOR)
    caption = isempty(note) ? title : title * "\n" * note
    fig = plot(
        _panel(seeds, "Seeds"),
        _panel(truth_image, "Hidden disk"),
        _panel(_composite(result.image, result.mask), "Cut-out"),
        layout = (1, 3),
        size = (1080, 420),
        plot_title = caption,
        plot_titlefontsize = 11,
        plot_titlevspan = 0.14,
    )
    path = joinpath(directory, filename * ".png")
    savefig(fig, path)
    return path
end

function save_side_by_side(directory, filename, left::CutResult, right::CutResult; title::AbstractString, left_title::AbstractString, right_title::AbstractString)
    mkpath(directory)
    fig = plot(
        _panel(_composite(left.image, left.mask), left_title),
        _panel(_composite(right.image, right.mask), right_title),
        layout = (1, 2),
        size = (760, 420),
        plot_title = title,
        plot_titlefontsize = 11,
        plot_titlevspan = 0.12,
    )
    path = joinpath(directory, filename * ".png")
    savefig(fig, path)
    return path
end

function save_shrink_figure(directory, filename, before, after; title::AbstractString)
    mkpath(directory)
    fig = plot(
        _panel(before, "Before shrinking"),
        _panel(after, "After shrinking"),
        layout = (1, 2),
        size = (760, 420),
        plot_title = title,
        plot_titlefontsize = 11,
        plot_titlevspan = 0.12,
    )
    path = joinpath(directory, filename * ".png")
    savefig(fig, path)
    return path
end

function _panel(image, title)
    h, w, _ = size(image)
    colors = Matrix{RGB{Float64}}(undef, h, w)
    for y in 1:h, x in 1:w
        colors[y, x] = RGB(
            clamp(image[y, x, 1], 0, 1),
            clamp(image[y, x, 2], 0, 1),
            clamp(image[y, x, 3], 0, 1),
        )
    end
    return plot(
        colors;
        yflip = true,
        aspect_ratio = :equal,
        legend = false,
        axis = false,
        ticks = false,
        framestyle = :box,
        title = title,
        titlefontsize = 11,
    )
end

function _stamp(image, points, color)
    out = image
    h, w, _ = size(out)
    for (y, x) in points
        for dy in -1:1, dx in -1:1
            yy = y + dy
            xx = x + dx
            if 1 <= yy <= h && 1 <= xx <= w
                out[yy, xx, 1] = color[1]
                out[yy, xx, 2] = color[2]
                out[yy, xx, 3] = color[3]
            end
        end
    end
    return out
end

function _outline(image, mask)
    out = copy(image)
    h, w = size(mask)
    for y in 1:h, x in 1:w
        mask[y, x] || continue
        edge = false
        for (dy, dx) in ((-1, 0), (1, 0), (0, -1), (0, 1))
            yy = y + dy
            xx = x + dx
            if yy < 1 || yy > h || xx < 1 || xx > w || !mask[yy, xx]
                edge = true
                break
            end
        end
        if edge
            out[y, x, 1] = OUTLINE_COLOR[1]
            out[y, x, 2] = OUTLINE_COLOR[2]
            out[y, x, 3] = OUTLINE_COLOR[3]
        end
    end
    return out
end

function _composite(image, mask)
    h, w, _ = size(image)
    out = zeros(Float64, h, w, 3)
    for y in 1:h, x in 1:w
        if mask[y, x]
            out[y, x, 1] = image[y, x, 1]
            out[y, x, 2] = image[y, x, 2]
            out[y, x, 3] = image[y, x, 3]
        else
            v = iseven(fld(y - 1, 4) + fld(x - 1, 4)) ? 0.93 : 0.58
            out[y, x, 1] = v
            out[y, x, 2] = v
            out[y, x, 3] = v
        end
    end
    return out
end

function flow_note(result::CutResult)
    return @sprintf(
        "flow %.4g = labels %.4g + boundary %.4g (%d links)",
        result.flow,
        result.unary_cost,
        result.boundary_cost,
        result.boundary_edges,
    )
end
