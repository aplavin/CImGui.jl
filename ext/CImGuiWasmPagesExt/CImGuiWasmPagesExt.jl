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

"The id of the page's canvas, of the app's GLFW window, and its selector."
const CANVAS_ID = "canvas"
const CANVAS = "#" * CANVAS_ID

const GLFW_CLIENT_API = 0x00022001
const GLFW_OPENGL_ES_API = 0x00030002
const GLFW_CONTEXT_VERSION_MAJOR = 0x00022002
const GLFW_CONTEXT_VERSION_MINOR = 0x00022003
const GLFW_SCALE_TO_MONITOR = 0x0002200C
const GL_SCISSOR_TEST = 0x0C11
const GL_COLOR_BUFFER_BIT = 0x00004000

"""
CImGuiPack built for wasm64 from CImGuiPack_jll's Yggdrasil recipe, patched (`CImGuiPack.patch`). Made when called,
with the JLL's library identity as the JLL set it when loading (the `ccall`s to the C module are matched against it).
"""
cimguipack() = CLibrary(source = JLLRecipe(CImGuiPack_jll, joinpath(@__DIR__, "CImGuiPack.patch")),
                        archives = ["lib/libcimgui.a"],
                        ldflags = ["-sUSE_GLFW=3", "-sUSE_FREETYPE=1", "-sMIN_WEBGL_VERSION=2", "-sMAX_WEBGL_VERSION=2"],
                        libraries = [lib.libcimgui, WEB_C])

const DRIVER = JSPart(file = joinpath(@__DIR__, "cimgui.mjs"), suspending = true,
                      c_functions = ["cimgui_use_canvas", "cimgui_container_width", "cimgui_container_height",
                                     "cimgui_is_apple", "cimgui_wait_frame"])

function CImGui.web_part(::Type{A}; clear_color::NTuple{4, Real} = (0, 0, 0, 1), exports = Pair[]) where {A}
    # (its type, `Type{A}`, is then a singleton: the entry points' argument without a value, which JavaScript does not
    # pass)
    isconcretetype(A) || throw(ArgumentError(string("web_part: the app type must be a concrete type, as `struct MyApp ",
                                                    "end` or `MyApp{P}` with all its parameters, not ", A)))
    Part(entries = [Entry(cimgui_main, (Type{A}, Val{map(Float32, clear_color)}); name = "cimgui_main");
                    [state_entry(A, f, argtypes) for (f, argtypes) in exports]],
         # (exports: checked in the program's world, where the app's `init` is compiled)
         config = (; pre_image_hooks = isempty(exports) ? Any[] : Any[() -> check_state_type(A)]),
         c_libraries = [cimguipack()], js = [DRIVER],
         html_head = "<style>#stage{position:fixed;inset:0}#$CANVAS_ID{display:block;outline:none}</style>",
         html_body = """<div id="stage"><canvas id="$CANVAS_ID" tabindex="0"></canvas></div>""")
end

function state_entry(::Type{A}, f, argtypes::Tuple) where {A}
    Base.issingletontype(typeof(f)) ||
        throw(ArgumentError("web_part: an export is a function without captured values, not $f"))
    Entry(with_state, (Type{A}, typeof(f), argtypes...); name = string(nameof(f)))
end

"The type of the state of app `A`: of `init(A)`, as inferred."
state_type(::Type{A}) where {A} = Base.promote_op(CImGui.init, Type{A})

"`web_part`'s check at build time: the exports read the state with the type inferred, which must be concrete."
function check_state_type(::Type{A}) where {A}
    isconcretetype(state_type(A)) || error("web_part($A): `CImGui.init($A)` is inferred as $(state_type(A)), not a ",
                                           "concrete type: its state cannot be read by exports")
    nothing
end

"The page's app and its state, from its `init` (one app per page: its module has one entry point `cimgui_main`)."
const APP = Ref{Type}()
const STATE = Ref{Any}()

"The state of the page's app `A`, typed statically: inference folds `state_type(A)` in the program's world."
function app_state(::Type{A}) where {A}
    APP[] === A || throw(ArgumentError("web_part: the exports read the state of the page's one app"))
    STATE[]::state_type(A)
end

"An entry point of `web_part`'s `exports`: `f(state, args...)`."
with_state(::Type{A}, f::F, args...) where {A, F} = f(app_state(A), args...)

"""
`cimgui_main(A)` (entry point), as `CImGui.run` natively: `init(A)`, the GLFW window on the canvas, the backends, the
loop of frames until `ui!` returns `:imgui_exit_loop`, then the backends, the context and the window shut down.
"""
function cimgui_main(::Type{A}, ::Val{clear_color}) where {A, clear_color}
    state = CImGui.init(A)
    APP[] = A
    STATE[] = state
    ccall((:cimgui_use_canvas, WEB_C), Cvoid, (Ptr{UInt8}, Csize_t), CANVAS, ncodeunits(CANVAS))
    ccall((:glfwInit, WEB_C), Cint, ()) == 1 || error("glfwInit failed")
    for (hint, value) in ((GLFW_CLIENT_API, GLFW_OPENGL_ES_API), (GLFW_CONTEXT_VERSION_MAJOR, 3),
                          (GLFW_CONTEXT_VERSION_MINOR, 0), (GLFW_SCALE_TO_MONITOR, 1))
        ccall((:glfwWindowHint, WEB_C), Cvoid, (Cint, Cint), hint, value)
    end
    size = container_size()
    window = ccall((:glfwCreateWindow, WEB_C), Ptr{lib.GLFWwindow}, (Cint, Cint, Cstring, Ptr{Cvoid}, Ptr{Cvoid}),
                   size[1], size[2], "", C_NULL, C_NULL)
    window == C_NULL && error("glfwCreateWindow failed")
    ccall((:glfwMakeContextCurrent, WEB_C), Cvoid, (Ptr{lib.GLFWwindow},), window)
    lib.ImGui_ImplGlfw_InitForOpenGL(window, true) || error("ImGui_ImplGlfw_InitForOpenGL failed")
    # Emscripten only, so not in the bindings: ImGui's own wheel events of the canvas (Emscripten's GLFW's are
    # inaccurate). ImGui keeps the selector until its shutdown: in C memory (a string argument is a copy for the call).
    selector = c_string(CANVAS)
    ccall((:ImGui_ImplGlfw_InstallEmscriptenCallbacks, lib.libcimgui), Cvoid, (Ptr{lib.GLFWwindow}, Ptr{UInt8}), window,
          selector)
    # ImGui detects Apple platforms only with the contrib GLFW port: Cmd for Ctrl there
    CImGui.GetIO().ConfigMacOSXBehaviors = ccall((:cimgui_is_apple, WEB_C), Cint, ()) != 0
    lib.ImGui_ImplOpenGL3_Init("#version 300 es") || error("ImGui_ImplOpenGL3_Init failed")
    # no save and restore of GL state around ImGui's drawing (WebGL's state queries wait for the GPU): the frame sets
    # what the drawing relies on. Added by CImGuiPack.patch, so not in the bindings.
    ccall((:ImGui_ImplOpenGL3_SetRestoreState, lib.libcimgui), Cvoid, (Bool,), false)
    while true
        ccall((:cimgui_wait_frame, WEB_C), Cvoid, ())   # suspends until the next animation frame
        size, result = frame(A, state, window, size, clear_color)
        result === :imgui_exit_loop && break
    end
    lib.ImGui_ImplOpenGL3_Shutdown()
    lib.ImGui_ImplGlfw_Shutdown()
    Libc.free(selector)
    CImGui.DestroyContext(CImGui.GetCurrentContext())
    ccall((:glfwDestroyWindow, WEB_C), Cvoid, (Ptr{lib.GLFWwindow},), window)
    nothing
end

"""
One frame of `cimgui_main`'s loop: GLFW's events, the window following the canvas' container (`size`: the window's
size), then `render_frame`; returns the window's size and what `ui!` returned. A function of its own, returning every
frame: a WebAssembly engine runs a call in the code it had when called (no on-stack replacement), so the work of the
loop, which runs as long as the page, gets optimized code only in calls of its own.
"""
@noinline function frame(::Type{A}, state, window::Ptr{lib.GLFWwindow}, size::NTuple{2, Cint},
                         clear_color::NTuple{4, Float32}) where {A}
    ccall((:glfwPollEvents, WEB_C), Cvoid, ())
    new_size = container_size()
    new_size == size ||
        ccall((:glfwSetWindowSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Cint, Cint), window, new_size[1], new_size[2])
    new_size, CImGui.render_frame(() -> CImGui.ui!(A, state), () -> clear_framebuffer(window, clear_color))
end

"`s` as a C string in C memory (`Libc.malloc`), for the caller to free."
function c_string(s::String)
    p = Ptr{UInt8}(Libc.malloc(ncodeunits(s) + 1))
    p == C_NULL && throw(OutOfMemoryError())
    foreach(((i, b),) -> unsafe_store!(p, b, i), enumerate(codeunits(s)))
    unsafe_store!(p, 0x00, ncodeunits(s) + 1)
    p
end

container_size() = (ccall((:cimgui_container_width, WEB_C), Cint, ()), ccall((:cimgui_container_height, WEB_C), Cint, ()))

function clear_framebuffer(window::Ptr{lib.GLFWwindow}, (r, g, b, a)::NTuple{4, Float32})
    w, h = Ref{Cint}(0), Ref{Cint}(0)
    ccall((:glfwGetFramebufferSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Ref{Cint}, Ref{Cint}), window, w, h)
    ccall((:glDisable, WEB_C), Cvoid, (Cuint,), GL_SCISSOR_TEST)
    ccall((:glViewport, WEB_C), Cvoid, (Cint, Cint, Cint, Cint), 0, 0, w[], h[])
    ccall((:glClearColor, WEB_C), Cvoid, (Cfloat, Cfloat, Cfloat, Cfloat), r, g, b, a)
    ccall((:glClear, WEB_C), Cvoid, (Cuint,), GL_COLOR_BUFFER_BIT)
end

end
