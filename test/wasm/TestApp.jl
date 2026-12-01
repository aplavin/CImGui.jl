# The app of the browser tests: a button counting clicks, a text input, a scrolling child window and a line plot; and
# the exports the tests read it by.
module TestApp

import CImGui as ig
import ImPlot
using CImGui.lib: ImVec2, ImVec4

struct App end

mutable struct State
    clicks::Int32
    text::Vector{UInt8}
    scroll::Float32
    # centres of the button, the text input and the child window
    points::NTuple{3,ImVec2}
    # the plot's frame: min x, min y, max x, max y
    plot::NTuple{4,Float32}
end

function ig.init(::Type{App})
    ig.CreateContext()
    ImPlot.CreateContext()
    ig.GetIO().IniFilename = C_NULL
    State(0, zeros(UInt8, 32), 0, ntuple(_ -> ImVec2(0, 0), 3), (0, 0, 0, 0))
end

function item_centre()
    lo, hi = ig.GetItemRectMin(), ig.GetItemRectMax()
    ImVec2((lo.x + hi.x) / 2, (lo.y + hi.y) / 2)
end

function ig.ui!(::Type{App}, s::State)
    ig.SetNextWindowPos((0, 0))
    ig.SetNextWindowSize((500, 400))
    ig.Begin("Test")
    ig.Button("Click me") && (s.clicks += 1)
    button = item_centre()
    ig.InputText("Text", s.text, length(s.text))
    input = item_centre()
    ig.BeginChild("Lines", (0, 150), ig.ImGuiChildFlags_Borders)
    for i in 1:100
        ig.TextUnformatted(string("line ", i))
    end
    s.scroll = ig.GetScrollY()
    ig.EndChild()
    s.points = (button, input, item_centre())
    ig.End()

    ig.SetNextWindowPos((0, 400))
    ig.SetNextWindowSize((500, 300))
    ig.Begin("Plot")
    if ImPlot.BeginPlot("Line", ImVec2(-1, -1))
        ImPlot.SetupAxesLimits(0, 1, 0, 1)
        ImPlot.PlotLine("y", [0.0, 1.0], [0.0, 1.0]; spec = ImPlot.ImPlotSpec(LineColor = ImVec4(1, 0, 1, 1), LineWeight = 5))
        p, size = ImPlot.GetPlotPos(), ImPlot.GetPlotSize()
        s.plot = (p.x, p.y, p.x + size.x, p.y + size.y)
        ImPlot.EndPlot()
    end
    ig.End()
    nothing
end

## exports of the test page

const EXT = something(Base.get_extension(ig, :CImGuiWasmPagesExt))
state() = EXT.page(App).state[]
test_clicks() = state().clicks
"Byte `i` of the text input's buffer."
test_text(i::Int32) = Int32(state().text[i])
test_scroll() = state().scroll
"Coordinate `i` of the centre of item `k`: the button, the text input, the child window."
test_point(k::Int32, i::Int32) = (p = state().points[k]; i == 1 ? p.x : p.y)
test_plot(i::Int32) = state().plot[i]
"Coordinate `i` of ImGui's display size."
test_display(i::Int32) = (d = unsafe_load(ig.GetIO().DisplaySize); i == 1 ? d.x : d.y)

end
