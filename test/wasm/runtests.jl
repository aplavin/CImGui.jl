# The WasmPages extension: CImGui apps compiled to WebAssembly (`julia --project=test/wasm test/wasm/runtests.jl`). Builds
# with Emscripten_jll (a checkout next to CImGui's: `[sources]`); the browser test needs Chromium (env CHROME, else
# `chromium` on PATH).
using Test
import CImGui, ImPlot, JSON, NodeJS_24_jll, PNGFiles, WasmPages
using ColorTypes: red, green, blue
using WasmCodegen: Entry
using WasmPages: WasmModule, Part

const EXT = Base.get_extension(CImGui, :CImGuiWasmPagesExt)
include("TestApp.jl")
using .TestApp: App

# apps whose page cannot be made: `init` not inferred to a concrete type, no `init`
struct Unstable end
CImGui.init(::Type{Unstable}) = rand(Bool) ? 1 : 1.0
struct NoInit end

@testset "extension" begin
    @test EXT isa Module
    part = CImGui.web_part(App)
    @test [e.name for e in part.entries] == ["cimgui_init", "cimgui_frame"]
    @test only(part.c_libraries).jll === CImGui.lib.CImGuiPack_jll
    @test basename(only(part.js).file) == "cimgui.mjs"
    @test EXT.page(App).state isa Base.RefValue{TestApp.State}
    @test EXT.page(App).clear_color == (0, 0, 0, 1)
    @test EXT.page(App).state === EXT.page(App).state
    @test WasmPages.recipe_source(CImGui.lib.CImGuiPack_jll) ==
          (; commit = "a276422917d8b6eb5f6619d0738848d6846413e1", path = "C/CImGuiPack")
    @test_throws ArgumentError CImGui.web_part(Unstable)
    @test_throws ArgumentError CImGui.web_part(NoInit)
end

const PREFIX = WasmPages.c_library_prefix(EXT.cimguipack())
include("layout.jl")
include("symbols.jl")

@testset "app in Chromium" begin
    out = mktempdir()
    exports = Part(entries = [Entry(TestApp.test_clicks, ()), Entry(TestApp.test_text, (Int32,)),
                              Entry(TestApp.test_scroll, ()), Entry(TestApp.test_point, (Int32, Int32)),
                              Entry(TestApp.test_plot, (Int32,)), Entry(TestApp.test_display, (Int32,))])
    WasmPages.build(out, WasmModule("main", CImGui.web_part(App; clear_color = (0.2, 0.3, 0.4, 1)), exports);
                    title = "CImGui test")
    @test sort(readdir(out)) == ["cimgui.mjs", "index.html", "julia.mjs", "main.c.mjs", "main.c.wasm", "main.json",
                                 "main.wasm", "wasm_pages.mjs"]

    screenshot = joinpath(mktempdir(), "page.png")
    (; value, logs) = JSON.parse(read(`$(NodeJS_24_jll.node()) $(joinpath(@__DIR__, "scenario.mjs"))
                                       $(WasmPages.BROWSER_HARNESS) $out $screenshot`, String))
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
