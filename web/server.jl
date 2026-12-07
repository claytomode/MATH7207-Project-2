# Local demo.
#
# From the project folder:
#   julia --project=. web/server.jl
#
# Then open http://127.0.0.1:8080
# Left-drag is a Keep mark, right-drag is a Discard mark. Those marks are the seeds.
# The page posts them to cutout.
# Sample photos live in web/public/photos and are public domain.

using Base64
using HTTP
using JSON
using PhotoCut

const HOST = "127.0.0.1"
const PORT = 8080
const PUBLIC = joinpath(@__DIR__, "public")
const MAX_PIXELS = 400 * 400
# A photo preview is tens of thousands of nodes, and a real picture needs many
# Dinic phases. Solve that case on a shorter side. The page draws the mask
# back on the larger preview. Shapes are already small and stay as sent.
const SOLVE_SIDE = 120

function json_response(obj; status::Int = 200)
    return HTTP.Response(
        status,
        ["Content-Type" => "application/json; charset=utf-8"],
        JSON.json(obj),
    )
end

function pack_rgb(image::Array{Float64,3})
    h, w, _ = size(image)
    bytes = Vector{UInt8}(undef, h * w * 3)
    i = 1
    for y in 1:h, x in 1:w
        bytes[i] = round(UInt8, clamp(image[y, x, 1], 0, 1) * 255)
        bytes[i + 1] = round(UInt8, clamp(image[y, x, 2], 0, 1) * 255)
        bytes[i + 2] = round(UInt8, clamp(image[y, x, 3], 0, 1) * 255)
        i += 3
    end
    return base64encode(bytes)
end

function scene_record(scene::Scene; lambda::Float64)
    h, w, _ = size(scene.image)
    return Dict(
        "name" => scene.name,
        "width" => w,
        "height" => h,
        "rgb" => pack_rgb(scene.image),
        "keep" => [[y, x] for (y, x) in scene.keep],
        "discard" => [[y, x] for (y, x) in scene.discard],
        "lambda" => lambda,
    )
end

function demo_scene(name::AbstractString)
    n = 180
    if name == "disk"
        return scene_record(disk_scene(; n = n, radius = 62); lambda = 1.0)
    elseif name == "ring"
        return scene_record(ring_scene(; n = n, inner = 26, outer = 62, keep_at = 44); lambda = 1.0)
    elseif name == "shaded"
        return scene_record(shaded_scene(; n = n, radius = 62); lambda = 1.0)
    elseif name == "flat"
        return scene_record(flat_scene(; n = n); lambda = 1.0)
    elseif name == "faint"
        return scene_record(faint_scene(; n = n, radius = 62); lambda = 0.0)
    else
        return nothing
    end
end

function points_of(list)
    out = Tuple{Int,Int,Int}[]
    for p in list
        n = length(p)
        n == 2 || n == 3 || error("a seed point must be [row, column]")
        order = n == 3 ? Int(p[3]) : 0
        push!(out, (Int(p[1]), Int(p[2]), order))
    end
    return out
end

function image_of(width::Int, height::Int, encoded::AbstractString)
    width >= 1 && height >= 1 || error("the picture is empty")
    width * height <= MAX_PIXELS || error("the picture is larger than $(MAX_PIXELS) pixels")
    raw = base64decode(encoded)
    length(raw) == width * height * 3 ||
        error("expected $(width * height * 3) color bytes, got $(length(raw))")
    image = Array{Float64,3}(undef, height, width, 3)
    i = 1
    for y in 1:height, x in 1:width
        image[y, x, 1] = raw[i] / 255
        image[y, x, 2] = raw[i + 1] / 255
        image[y, x, 3] = raw[i + 2] / 255
        i += 3
    end
    return image
end

function cut_payload(body::AbstractString)
    data = JSON.parse(body)
    width = Int(data["width"])
    height = Int(data["height"])
    image = image_of(width, height, data["rgb"])
    lambda = Float64(get(data, "lambda", 1.0))
    long = max(width, height)
    side = long > 200 ? SOLVE_SIDE : long
    keep, discard = PhotoCut._prefer_later(
        points_of(data["keep"]),
        points_of(data["discard"]),
        height,
        width,
        side,
    )
    result = cutout(image, keep, discard; max_side = side, lambda = lambda)
    nh, nw = size(result.mask)
    mask = Vector{UInt8}(undef, nh * nw)
    i = 1
    for y in 1:nh, x in 1:nw
        mask[i] = result.mask[y, x] ? 0x01 : 0x00
        i += 1
    end
    return Dict(
        "width" => nw,
        "height" => nh,
        "rgb" => pack_rgb(result.image),
        "mask" => base64encode(mask),
        "flow" => result.flow,
        "phases" => result.phases,
        "unary" => result.unary_cost,
        "boundary" => result.boundary_cost,
        "edges" => result.boundary_edges,
        "kept" => count(result.mask),
        "lambda" => result.lambda,
    )
end

function serve_index(req)
    path = joinpath(PUBLIC, "index.html")
    isfile(path) || return HTTP.Response(404, "missing index.html")
    return HTTP.Response(
        200,
        ["Content-Type" => "text/html; charset=utf-8", "Cache-Control" => "no-store"],
        read(path),
    )
end

function serve_photo(req)
    name = HTTP.getparams(req)["name"]
    occursin(r"^[A-Za-z0-9._-]+$", name) || return HTTP.Response(400, "bad name")
    path = joinpath(PUBLIC, "photos", name)
    isfile(path) || return HTTP.Response(404, "missing photo")
    ext = lowercase(splitext(path)[2])
    mime = ext == ".png" ? "image/png" : ext == ".webp" ? "image/webp" : "image/jpeg"
    return HTTP.Response(200, ["Content-Type" => mime], read(path))
end

function serve_scene(req)
    name = HTTP.getparams(req)["name"]
    record = demo_scene(name)
    record === nothing && return json_response(Dict("error" => "unknown scene"); status = 404)
    return json_response(record)
end

function serve_cut(req)
    try
        return json_response(cut_payload(String(req.body)))
    catch err
        user_error = err isa MissingSeedsError || err isa SeedConflictError || err isa ErrorException
        return json_response(
            Dict("error" => sprint(showerror, err));
            status = user_error ? 400 : 500,
        )
    end
end

function main()
    router = HTTP.Router()
    HTTP.register!(router, "GET", "/", serve_index)
    HTTP.register!(router, "GET", "/photos/{name}", serve_photo)
    HTTP.register!(router, "GET", "/api/scene/{name}", serve_scene)
    HTTP.register!(router, "POST", "/api/cut", serve_cut)
    println("Preparing the solver…")
    sample = disk_scene()
    cutout(sample.image, sample.keep, sample.discard)
    println("Photo cut-out  http://$(HOST):$(PORT)")
    HTTP.serve(router, HOST, PORT)
    return nothing
end

main()
