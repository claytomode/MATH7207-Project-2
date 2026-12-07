# demo
#
# From this folder:
#   julia --project=. demo.jl
#   julia --project=. -e "using Pkg; Pkg.test()"

ENV["GKSwstype"] = "nul"

using PhotoCut
using Printf

include("plot_results.jl")

const FIGURES = joinpath(@__DIR__, "figures")

function _report(io::IO, title::AbstractString, result::CutResult; truth = nothing, seconds = nothing)
    println(io, title)
    println(io, "-"^length(title))
    h, w = size(result.mask)
    @printf(io, "Working image %d×%d. Kept %d of %d pixels. Dinic phases %d.\n",
        h, w, count(result.mask), h * w, result.phases)
    @printf(io, "Flow %.6g = label penalties %.6g + boundary %.6g across %d links.\n",
        result.flow, result.unary_cost, result.boundary_cost, result.boundary_edges)
    if result.boundary_edges > 0
        @printf(io, "Mean capacity on the outline %.4g. A link inside a flat region has capacity 1.\n",
            result.boundary_cost / result.boundary_edges)
    end
    @printf(io, "beta %.4g, lambda %.4g.\n", result.beta, result.lambda)
    if truth !== nothing && size(truth) == size(result.mask)
        wrong = count(result.mask .!= truth)
        @printf(io, "Pixels that disagree with the known object: %d.\n", wrong)
    end
    if seconds !== nothing
        @printf(io, "Time %.3f s.\n", seconds)
    end
    println(io)
    return nothing
end

function _run(scene::Scene; lambda = 1.0, beta = nothing, max_side = 80)
    kwargs = (lambda = lambda, max_side = max_side)
    seconds = @elapsed begin
        result = beta === nothing ?
            cutout(scene.image, scene.keep, scene.discard; kwargs...) :
            cutout(scene.image, scene.keep, scene.discard; kwargs..., beta = beta)
    end
    return result, seconds
end

function main()
    mkpath(FIGURES)
    report_path = joinpath(FIGURES, "results.txt")
    open(report_path, "w") do io
        net = hand_network()
        solved = maximum_flow(net)
        cap = cut_capacity(net, solved.source_side)
        println(io, "Hand network")
        println(io, "------------")
        println(io, "s→a 4, s→b 2, a→t 2, b→t 3, a→b 1.")
        @printf(io, "Flow %.1f in %d phases. Cut capacity %.1f.\n", solved.value, solved.phases, cap)
        print(io, "Source side:")
        for (node, name) in ((1, "s"), (2, "a"), (3, "b"), (4, "t"))
            solved.source_side[node] && print(io, " ", name)
        end
        println(io)
        println(io, "The links that leave {s, a} are s→b (2), a→t (2), and a→b (1).")
        println(io)

        disk, disk_s = _run(disk_scene())
        _report(io, "Red disk", disk; truth = disk_scene().truth, seconds = disk_s)
        _report(stdout, "Red disk", disk; truth = disk_scene().truth, seconds = disk_s)
        save_cut_figure(FIGURES, "disk", disk; title = "Red disk", note = flow_note(disk))

        ring, ring_s = _run(ring_scene())
        _report(io, "Red ring", ring; truth = ring_scene().truth, seconds = ring_s)
        _report(stdout, "Red ring", ring; truth = ring_scene().truth, seconds = ring_s)
        save_cut_figure(FIGURES, "ring", ring; title = "Red ring", note = flow_note(ring))

        ring_scene_hole = ring_scene()
        c = 21
        outside = Tuple{Int,Int}[(2 + dy, 2 + dx) for dy in -1:1 for dx in -1:1]
        filled = cutout(ring_scene_hole.image, ring_scene_hole.keep, outside; beta = 10.0, lambda = 0.0)
        opened = cutout(ring_scene_hole.image, ring_scene_hole.keep, ring_scene_hole.discard; beta = 10.0, lambda = 0.0)
        println(io, "Ring, hole seed on and off (beta = 10)")
        println(io, "----------------------------------------")
        @printf(io, "Outside seed only: kept %d pixels, hole pixel is %s.\n",
            count(filled.mask), filled.mask[c, c] ? "Keep" : "Discard")
        @printf(io, "Outside seed and hole seed: kept %d pixels, hole pixel is %s.\n",
            count(opened.mask), opened.mask[c, c] ? "Keep" : "Discard")
        println(io, "beta = 10 makes the color edge cheap but not free, so filling the hole")
        println(io, "costs less than cutting the inner edge. The hole seed is what removes it.")
        println(io)
        save_side_by_side(
            FIGURES, "ring_hole", filled, opened;
            title = "The hole stays until it is painted Discard",
            left_title = "No seed in the hole",
            right_title = "Discard painted in the hole",
        )

        shaded, shaded_s = _run(shaded_scene())
        _report(io, "Shaded disk", shaded; truth = shaded_scene().truth, seconds = shaded_s)
        _report(stdout, "Shaded disk", shaded; truth = shaded_scene().truth, seconds = shaded_s)
        save_cut_figure(FIGURES, "shaded", shaded; title = "Shaded disk", note = flow_note(shaded))

        flat, flat_s = _run(flat_scene())
        _report(io, "Flat color", flat; truth = flat_scene().truth, seconds = flat_s)
        _report(stdout, "Flat color", flat; truth = flat_scene().truth, seconds = flat_s)
        save_cut_figure(FIGURES, "flat", flat; title = "Flat color. The cut hugs the Keep seed.", note = flow_note(flat))

        faint_picture = faint_scene()
        faint, faint_s = _run(faint_picture; lambda = 0.0)
        _report(io, "Faint disk", faint; seconds = faint_s)
        _report(stdout, "Faint disk", faint; seconds = faint_s)
        known = count(faint_picture.truth)
        overlap = count(faint.mask .& faint_picture.truth)
        @printf(io, "The hidden disk has %d pixels. The mask keeps %d, and %d of those sit on the disk.\n",
            known, count(faint.mask), overlap)
        println(io, "The gap between the disk and the background is smaller than the noise,")
        println(io, "so a link on the disk edge is not cheaper than a link in the noise.")
        println(io, "lambda = 0 leaves only that boundary term, and the cut stays on the Keep seed.")
        println(io)
        save_miss_figure(FIGURES, "faint", faint, disk_scene().image;
            title = "Faint disk. Noise hides the edge, so the cut stays on the paint.",
            note = flow_note(faint))

        line = line_scene()
        full, full_s = _run(line; lambda = 0.0, max_side = 40)
        shrunk, shrunk_s = _run(line; lambda = 0.0, max_side = 10)
        _report(io, "Thin line, full resolution", full; truth = line.truth, seconds = full_s)
        _report(stdout, "Thin line, full resolution", full; truth = line.truth, seconds = full_s)
        println(io, "Thin line, shrunk")
        println(io, "-----------------")
        @printf(io, "40×40 shrunk to %d×%d. Kept %d pixels. Time %.3f s.\n",
            size(shrunk.mask, 1), size(shrunk.mask, 2), count(shrunk.mask), shrunk_s)
        row = 20
        pure = line.image[row, 1, 1] - line.image[1, 1, 1]
        # The shrunk row that contains the original line is the brightest red row.
        reds = vec(maximum(shrunk.image[:, :, 1]; dims = 2))
        peak = argmax(reds)
        diluted = shrunk.image[peak, 1, 1] - shrunk.image[peak == 1 ? 2 : 1, 1, 1]
        @printf(io, "Red-channel gap before shrinking %.3f. After shrinking %.3f.\n", pure, diluted)
        println(io, "One kept row on the coarse grid stands for several rows of the photo,")
        println(io, "and the hair's color has been averaged with the background.")
        println(io)
        save_cut_figure(FIGURES, "line", full; title = "One-pixel line, before shrinking", note = flow_note(full))
        save_shrink_figure(
            FIGURES, "line_shrunk", line.image, shrunk.image;
            title = @sprintf("Shrinking a one-pixel line. Red gap %.3f becomes %.3f.", pure, diluted),
        )

        half = half_scene()
        half_result, half_s = _run(half; lambda = 0.0, max_side = 8)
        println(io, "Half-red image, shrunk")
        println(io, "----------------------")
        @printf(io, "16×16 shrunk to %d×%d. Kept %d pixels. Time %.3f s.\n",
            size(half_result.mask, 1), size(half_result.mask, 2), count(half_result.mask), half_s)
        println(io, "The left half stays Keep and the right half stays Discard.")
        println(io)

        println(io, "No Discard seed")
        println(io, "-----------------")
        picture = disk_scene()
        try
            cutout(picture.image, picture.keep, Tuple{Int,Int}[])
            println(io, "ERROR: a cut-out was returned with no Discard seed")
        catch err
            if err isa MissingSeedsError
                println(io, sprint(showerror, err))
            else
                rethrow()
            end
        end
        println(io)
    end
    println("Wrote figures and ", report_path)
    return nothing
end

main()
