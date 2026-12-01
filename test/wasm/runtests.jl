# The WasmPages extension: CImGui apps compiled to WebAssembly (`julia --project=test/wasm test/wasm/runtests.jl`). Builds
# with Emscripten_jll (a checkout next to CImGui's: `[sources]`); the browser tests need Chromium (env CHROME, else
# `chromium` on PATH).
using Test
import CImGui, Isolates, ImPlot, JSON, NodeJS_24_jll, PNGFiles, WasmPages
using ColorTypes: red, green, blue
import WasmCodegen
using WasmCodegen: Entry
using WasmPages: WasmModule, Part

const EXT = Base.get_extension(CImGui, :CImGuiWasmPagesExt)
include("TestApp.jl")
include("CounterApp.jl")
using .TestApp: App

"Run the browser scenario `script` (in this directory) on the page built in `root`: its JSON."
scenario(script, root, args...) =
    JSON.parse(read(`$(NodeJS_24_jll.node()) $(joinpath(@__DIR__, script)) $(WasmPages.BROWSER_HARNESS) $root $args`, String))

struct ParametricApp{P, Q} end

@testset "extension" begin
    @test EXT isa Module
    part = CImGui.web_part(App; exports = TestApp.EXPORTS)
    @test [e.name for e in part.entries] == ["cimgui_main", "test_clicks", "test_text", "test_scroll", "test_point", "test_plot"]
    @test only(part.c_libraries).source.jll === CImGui.lib.CImGuiPack_jll
    @test basename(only(part.js).file) == "cimgui.mjs"
    @test only(part.js).suspending
    @test WasmPages.recipe_source(CImGui.lib.CImGuiPack_jll) ==
          (; commit = "a276422917d8b6eb5f6619d0738848d6846413e1", path = "C/CImGuiPack")
    # the app type is concrete (a type of parameters given all of them)
    @test_throws "the app type must be a concrete type" CImGui.web_part(ParametricApp)
    @test_throws "the app type must be a concrete type" CImGui.web_part(ParametricApp{1})
    @test only(CImGui.web_part(ParametricApp{1, 2}).entries).argtypes == (Type{ParametricApp{1, 2}}, Val{(0f0, 0f0, 0f0, 1f0)})
    # an export is a function without captured values
    let n = 1
        @test_throws ArgumentError CImGui.web_part(App; exports = [(s -> s.clicks + n) => ()])
    end
end

const PREFIX = WasmPages.c_library_prefix(EXT.cimguipack())
include("layout.jl")
include("symbols.jl")

@testset "app in Chromium" begin
    out = mktempdir()
    WasmPages.build(out, WasmModule("main", CImGui.web_part(App; clear_color = (0.2, 0.3, 0.4, 1), exports = TestApp.EXPORTS),
                                     Part(entries = [Entry(TestApp.test_display, (Int32,))]));
                    title = "CImGui test")
    @test sort(readdir(out)) == [".wasm-pages-build", "cimgui.mjs", "index.html", "julia.mjs", "main.c.mjs", "main.c.wasm",
                                 "main.json", "main.wasm", "wasm_pages.mjs", "wasm_pages_worker.mjs"]
    @test JSON.parse(read(joinpath(out, "main.json"), String))["jspi"] === true

    screenshot = joinpath(mktempdir(), "page.png")
    (; value, logs) = scenario("scenario.mjs", out, screenshot)
    @test value.ready === true
    @test value.error === nothing
    @test value.frames[2] >= value.frames[1] + 10
    @test value.display == [1000, 700]
    @test value.clicks == 3
    @test value.text == "abc12"
    # a notch scrolls by 5 lines of the 13-pixel font
    @test value.scroll == [0, 65]
    @test value.resized == [800, 600]
    @test isempty(filter(l -> startswith(l, "[error]") || startswith(l, "[exception]"), logs))

    # the plot's line (magenta) inside its frame only, and the clear colour outside the windows
    img = PNGFiles.load(screenshot)
    @test size(img) == (700, 1000)
    x0, y0, x1, y1 = round.(Int, value.plot)
    magenta = map(p -> (red(p), green(p), blue(p)) == (1, 0, 1), img)
    @test count(magenta[y0+1:y1, x0+1:x1]) > 100
    @test count(magenta) == count(magenta[y0+1:y1, x0+1:x1])
    background = img[650, 900]
    @test all(isapprox.(float.((red(background), green(background), blue(background))), (0.2, 0.3, 0.4); atol = 1 / 255))
end

# an app that ends after 5 frames
module StoppingApp
import CImGui as ig
struct App end
mutable struct Frames
    n::Int32
end
ig.init(::Type{App}) = (ig.CreateContext(); ig.GetIO().IniFilename = C_NULL; Frames(0))
ig.ui!(::Type{App}, f::Frames) = (f.n += 1) == 5 ? :imgui_exit_loop : nothing
frames(f::Frames) = f.n
end

# an app whose state is not inferred concretely
module UnionStateApp
import CImGui as ig
struct App end
ig.init(::Type{App}) = (ig.CreateContext(); rand(Bool) ? Int32(1) : 1.0)
ig.ui!(::Type{App}, _) = nothing
value(x) = Float64(x)
end

@testset "app whose ui! ends its loop, in Chromium" begin
    out = mktempdir()
    # (function names kept: wasm-opt -g)
    WasmPages.build(out, WasmModule("main", CImGui.web_part(StoppingApp.App; exports = [StoppingApp.frames => ()]),
                                    Part(config = (; optimize = `-O3 -g`)));
                    title = "Stopping")
    # each frame a function of its own, which the loop calls
    text = read(`$(WasmCodegen.Binaryen_jll.wasmdis()) $(joinpath(out, "main.wasm"))`, String)
    @test occursin(r"\(func \$frame_\d+ ", text)
    @test occursin(r"\(call \$frame_\d+\n", text)
    (; value, logs) = scenario("check.mjs", out, """await new Promise((r) => { const f = () => wasmPages.error ? r(0) :
        setTimeout(f, 20); f(); }), { error: wasmPages.error, frames: await wasmPages.modules.main.exports.frames() }""")
    # its state after the loop ended
    @test value == Dict("error" => "The app stopped: its loop ended", "frames" => 5)
    @test isempty(filter(l -> startswith(l, "[exception]"), logs))
end

@testset "exports of an app whose state is not inferred concretely: an error building the page" begin
    @test_throws "is inferred as Union{Float64, Int32}, not a concrete type" WasmPages.build(
        mktempdir(), WasmModule("main", CImGui.web_part(UnionStateApp.App; exports = [UnionStateApp.value => ()])); title = "x")
end

@testset "app connected to an Isolates service, in Chromium" begin
    out = mktempdir()
    WasmPages.build(out, WasmModule("main", CImGui.web_part(CounterApp.App; exports = CounterApp.EXPORTS),
                                     Isolates.web_page_part()),
                    Isolates.web_worker(CounterApp.COUNTER); title = "Counter")
    (; value, logs) = scenario("counter.mjs", out)
    @test (value.ready, value.error) == (true, nothing)
    # 100 × 2 from frames, then 3 clicks × 1
    @test value.reached == [true, true]
    @test (value.total, value.clicks) == (203, 3)
    @test isempty(filter(l -> startswith(l, "[error]") || startswith(l, "[exception]"), logs))
end
