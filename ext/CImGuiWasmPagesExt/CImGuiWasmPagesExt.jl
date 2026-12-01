# CImGui apps in the browser: the frame loop of `CImGui.init`/`CImGui.ui!` on a WebGL2 canvas, compiled to WebAssembly by
# WasmPages. No C of our own: GLFW and GL are Emscripten's JavaScript functions, ImGui the C module's, and the page's
# own facts JavaScript functions of `cimgui.mjs`, all called by `ccall`.
module CImGuiWasmPagesExt

import CImGui
import CImGui.lib as lib
import CImGuiPack_jll
using WasmPages: Part, CLibrary, JSPart
using WasmPages.WasmCodegen: Entry

"The `ccall` library of the functions the C module does not define: Emscripten's GLFW and GL, and `cimgui.mjs`'s."
const WEB_C = "cimgui_web_c"

"""
CImGuiPack built for wasm64 from CImGuiPack_jll's Yggdrasil recipe, patched (`CImGuiPack.patch`). Made when called,
with the JLL's library identity as the JLL set it when loading (the `ccall`s to the C module are matched against it).
"""
cimguipack() = CLibrary(jll = CImGuiPack_jll, patch = joinpath(@__DIR__, "CImGuiPack.patch"),
                        archives = ["lib/libcimgui.a"],
                        ldflags = ["-sUSE_GLFW=3", "-sUSE_FREETYPE=1", "-sMIN_WEBGL_VERSION=2", "-sMAX_WEBGL_VERSION=2"],
                        libraries = [lib.libcimgui, WEB_C])

const DRIVER = JSPart(file = joinpath(@__DIR__, "cimgui.mjs"),
                      c_functions = ["cimgui_container_width", "cimgui_container_height", "cimgui_is_apple"])

"""
    page(::Type{A}) -> (; state, window, size, clear_color)

The page of app `A`: `Ref`s of its state, its GLFW window and the window's size, and its clear colour. A method per app,
defined by `CImGui.web_part(A)` with the values in it, so they are imaged into the module.
"""
function page end

function CImGui.web_part(::Type{A}; clear_color::NTuple{4,Real} = (0f0, 0f0, 0f0, 1f0)) where {A}
    T = Core.Compiler.return_type(CImGui.init, Tuple{Type{A}})
    isconcretetype(T) ||
        throw(ArgumentError("CImGui.init(::Type{$A}) is inferred to return $T, not a concrete type"))
    data = (; state = Ref{T}(), window = Ref{Ptr{lib.GLFWwindow}}(C_NULL), size = Ref((Cint(0), Cint(0))), clear_color)
    @eval page(::Type{$A}) = $data
    Part(entries = [Entry(cimgui_init, (Type{A},); name = "cimgui_init"),
                    Entry(cimgui_frame, (Type{A},); name = "cimgui_frame")],
         c_libraries = [cimguipack()], js = [DRIVER],
         html_head = "<style>#stage{position:fixed;inset:0}#canvas{display:block;outline:none}</style>",
         html_body = """<div id="stage"><canvas id="canvas" tabindex="0"></canvas></div>""")
end

container_size() = (ccall((:cimgui_container_width, WEB_C), Cint, ()), ccall((:cimgui_container_height, WEB_C), Cint, ()))

function cimgui_init(::Type{A}) where {A}
    (; state, window, size) = page(A)
    ccall((:glfwInit, WEB_C), Cint, ()) == 1 || error("glfwInit failed")
    for (hint, value) in ((0x00022001, 0x00030002),   # GLFW_CLIENT_API: GLFW_OPENGL_ES_API
                          (0x00022002, 3),            # GLFW_CONTEXT_VERSION_MAJOR
                          (0x00022003, 0),            # GLFW_CONTEXT_VERSION_MINOR
                          (0x0002200C, 1))            # GLFW_SCALE_TO_MONITOR
        ccall((:glfwWindowHint, WEB_C), Cvoid, (Cint, Cint), hint, value)
    end
    w, h = size[] = container_size()
    win = ccall((:glfwCreateWindow, WEB_C), Ptr{lib.GLFWwindow}, (Cint, Cint, Cstring, Ptr{Cvoid}, Ptr{Cvoid}),
                w, h, "", C_NULL, C_NULL)
    win == C_NULL && error("glfwCreateWindow failed")
    window[] = win
    ccall((:glfwMakeContextCurrent, WEB_C), Cvoid, (Ptr{lib.GLFWwindow},), win)
    state[] = CImGui.init(A)
    lib.ImGui_ImplGlfw_InitForOpenGL(win, true) || error("ImGui_ImplGlfw_InitForOpenGL failed")
    # Emscripten only, so not in the bindings: ImGui's own wheel events of the canvas (Emscripten's GLFW's are
    # inaccurate). ImGui keeps the selector: a literal, which stays in the module's image.
    ccall((:ImGui_ImplGlfw_InstallEmscriptenCallbacks, lib.libcimgui), Cvoid, (Ptr{lib.GLFWwindow}, Cstring), win, "#canvas")
    # ImGui detects Apple platforms only with the contrib GLFW port: Cmd for Ctrl there
    CImGui.GetIO().ConfigMacOSXBehaviors = ccall((:cimgui_is_apple, WEB_C), Cint, ()) != 0
    lib.ImGui_ImplOpenGL3_Init("#version 300 es") || error("ImGui_ImplOpenGL3_Init failed")
    # no save and restore of GL state around ImGui's drawing (WebGL's state queries wait for the GPU): the frame sets
    # what the drawing relies on. Added by CImGuiPack.patch, so not in the bindings.
    ccall((:ImGui_ImplOpenGL3_SetRestoreState, lib.libcimgui), Cvoid, (Bool,), false)
    nothing
end

function cimgui_frame(::Type{A}) where {A}
    (; state, window, size, clear_color) = page(A)
    win = window[]
    ccall((:glfwPollEvents, WEB_C), Cvoid, ())
    w, h = container_size()
    if (w, h) != size[]
        ccall((:glfwSetWindowSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Cint, Cint), win, w, h)
        size[] = (w, h)
    end
    lib.ImGui_ImplOpenGL3_NewFrame()
    lib.ImGui_ImplGlfw_NewFrame()
    CImGui.NewFrame()
    CImGui.ui!(A, state[])
    CImGui.Render()
    fw, fh = Ref{Cint}(0), Ref{Cint}(0)
    ccall((:glfwGetFramebufferSize, WEB_C), Cvoid, (Ptr{lib.GLFWwindow}, Ref{Cint}, Ref{Cint}), win, fw, fh)
    ccall((:glDisable, WEB_C), Cvoid, (Cuint,), 0x0C11)   # GL_SCISSOR_TEST
    ccall((:glViewport, WEB_C), Cvoid, (Cint, Cint, Cint, Cint), 0, 0, fw[], fh[])
    r, g, b, a = clear_color
    ccall((:glClearColor, WEB_C), Cvoid, (Cfloat, Cfloat, Cfloat, Cfloat), r, g, b, a)
    ccall((:glClear, WEB_C), Cvoid, (Cuint,), 0x00004000)   # GL_COLOR_BUFFER_BIT
    lib.ImGui_ImplOpenGL3_RenderDrawData(Ptr{Cint}(CImGui.GetDrawData()))   # declared `Ptr{Cint}` in the bindings
    nothing
end

end
