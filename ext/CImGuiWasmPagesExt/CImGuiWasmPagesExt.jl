# CImGui apps in the browser: the loop of `CImGui.init`/`CImGui.ui!` on a WebGL2 canvas, compiled to WebAssembly by
# WasmPages, suspended until each animation frame (JavaScript Promise Integration). No C of our own: GLFW and GL are
# Emscripten's JavaScript functions, ImGui the C module's, and the page's own facts and frames JavaScript functions of
# `cimgui.mjs`, all called by `ccall`.
module CImGuiWasmPagesExt

import CImGui
import CImGui.lib as lib
import CImGuiPack_jll
using WasmPages: Part, CLibrary, JLLRecipe, JSPart
using WasmPages.WasmCodegen: Entry

"The `ccall` library of the functions the C module does not define: Emscripten's GLFW and GL, and `cimgui.mjs`'s."
const WEB_C = "cimgui_web_c"

"""
CImGuiPack built for wasm64 from CImGuiPack_jll's Yggdrasil recipe, patched (`CImGuiPack.patch`). Made when called,
with the JLL's library identity as the JLL set it when loading (the `ccall`s to the C module are matched against it).
"""
cimguipack() = CLibrary(source = JLLRecipe(CImGuiPack_jll, joinpath(@__DIR__, "CImGuiPack.patch")),
                        archives = ["lib/libcimgui.a"],
                        ldflags = ["-sUSE_GLFW=3", "-sUSE_FREETYPE=1", "-sMIN_WEBGL_VERSION=2", "-sMAX_WEBGL_VERSION=2"],
                        libraries = [lib.libcimgui, WEB_C])

const DRIVER = JSPart(file = joinpath(@__DIR__, "cimgui.mjs"), suspending = true,
                      c_functions = ["cimgui_container_width", "cimgui_container_height", "cimgui_is_apple",
                                     "cimgui_wait_frame"])

function CImGui.web_part(::Type{A}; clear_color::NTuple{4, Real} = (0, 0, 0, 1), exports = Pair[]) where {A}
    Part(entries = [Entry(cimgui_main, (Type{A}, Val{map(Float32, clear_color)}); name = "cimgui_main");
                    [state_entry(A, f, argtypes) for (f, argtypes) in exports]],
         c_libraries = [cimguipack()], js = [DRIVER],
         html_head = "<style>#stage{position:fixed;inset:0}#canvas{display:block;outline:none}</style>",
         html_body = """<div id="stage"><canvas id="canvas" tabindex="0"></canvas></div>""")
end

function state_entry(::Type{A}, f, argtypes::Tuple) where {A}
    Base.issingletontype(typeof(f)) ||
        throw(ArgumentError("web_part: an export is a function without captured values, not $f"))
    Entry(with_state, (Type{A}, typeof(f), argtypes...); name = string(nameof(f)))
end

"The state of the page's app, from its `init` (one app per page: its module has one entry point `cimgui_main`)."
const STATE = Ref{Any}()

"""
The state of the page's app `A`, read as the type of `init(A)` as the module infers it: inference folds `return_type`
to that type, in the program's world, so the read is typed statically.
"""
app_state(::Type{A}) where {A} = STATE[]::Core.Compiler.return_type(CImGui.init, Tuple{Type{A}})

"An entry point of `web_part`'s `exports`: `f(state, args...)`."
with_state(::Type{A}, f::F, args...) where {A, F} = f(app_state(A), args...)

"`cimgui_main(A)` (entry point): the GLFW window, `init(A)`, the backends, then the loop of frames; never returns."
function cimgui_main(::Type{A}, ::Val{clear_color}) where {A, clear_color}
    ccall((:glfwInit, WEB_C), Cint, ()) == 1 || error("glfwInit failed")
    for (hint, value) in ((0x00022001, 0x00030002),   # GLFW_CLIENT_API: GLFW_OPENGL_ES_API
                          (0x00022002, 3),            # GLFW_CONTEXT_VERSION_MAJOR
                          (0x00022003, 0),            # GLFW_CONTEXT_VERSION_MINOR
                          (0x0002200C, 1))            # GLFW_SCALE_TO_MONITOR
        ccall((:glfwWindowHint, WEB_C), Cvoid, (Cint, Cint), hint, value)
    end
    size = container_size()
    window = ccall((:glfwCreateWindow, WEB_C), Ptr{lib.GLFWwindow}, (Cint, Cint, Cstring, Ptr{Cvoid}, Ptr{Cvoid}),
                   size[1], size[2], "", C_NULL, C_NULL)
    window == C_NULL && error("glfwCreateWindow failed")
    ccall((:glfwMakeContextCurrent, WEB_C), Cvoid, (Ptr{lib.GLFWwindow},), window)
    state = CImGui.init(A)
    STATE[] = state
    lib.ImGui_ImplGlfw_InitForOpenGL(window, true) || error("ImGui_ImplGlfw_InitForOpenGL failed")
    # Emscripten only, so not in the bindings: ImGui's own wheel events of the canvas (Emscripten's GLFW's are
    # inaccurate). ImGui keeps the selector: a literal, which stays in the module's image.
    ccall((:ImGui_ImplGlfw_InstallEmscriptenCallbacks, lib.libcimgui), Cvoid, (Ptr{lib.GLFWwindow}, Cstring), window, "#canvas")
    # ImGui detects Apple platforms only with the contrib GLFW port: Cmd for Ctrl there
    CImGui.GetIO().ConfigMacOSXBehaviors = ccall((:cimgui_is_apple, WEB_C), Cint, ()) != 0
    lib.ImGui_ImplOpenGL3_Init("#version 300 es") || error("ImGui_ImplOpenGL3_Init failed")
    # no save and restore of GL state around ImGui's drawing (WebGL's state queries wait for the GPU): the frame sets
    # what the drawing relies on. Added by CImGuiPack.patch, so not in the bindings.
    ccall((:ImGui_ImplOpenGL3_SetRestoreState, lib.libcimgui), Cvoid, (Bool,), false)
    while true
        ccall((:cimgui_wait_frame, WEB_C), Cvoid, ())   # suspends until the next animation frame
        ccall((:glfwPollEvents, WEB_C), Cvoid, ())
        # the window follows the canvas' container
        new_size = container_size()
        if new_size != size
            ccall((:glfwSetWindowSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Cint, Cint), window, new_size[1], new_size[2])
            size = new_size
        end
        CImGui.render_frame(() -> CImGui.ui!(A, state), () -> clear_framebuffer(window, clear_color))
    end
end

container_size() = (ccall((:cimgui_container_width, WEB_C), Cint, ()), ccall((:cimgui_container_height, WEB_C), Cint, ()))

function clear_framebuffer(window::Ptr{lib.GLFWwindow}, (r, g, b, a)::NTuple{4, Float32})
    w, h = Ref{Cint}(0), Ref{Cint}(0)
    ccall((:glfwGetFramebufferSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Ref{Cint}, Ref{Cint}), window, w, h)
    ccall((:glDisable, WEB_C), Cvoid, (Cuint,), 0x0C11)   # GL_SCISSOR_TEST
    ccall((:glViewport, WEB_C), Cvoid, (Cint, Cint, Cint, Cint), 0, 0, w[], h[])
    ccall((:glClearColor, WEB_C), Cvoid, (Cfloat, Cfloat, Cfloat, Cfloat), r, g, b, a)
    ccall((:glClear, WEB_C), Cvoid, (Cuint,), 0x00004000)   # GL_COLOR_BUFFER_BIT
end

end
