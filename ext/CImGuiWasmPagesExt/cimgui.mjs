// The page of a CImGui app (CImGui.web_part): the canvas of its GLFW window, which the app names; the page's facts and
// the wait for the next animation frame the app's loop asks for (page functions of "c"); the driver starting that
// loop, `cimgui_main`. Page facts: `wasmPages.frames`, the number of animation frames the loop waited for.
let canvas = null;

// resolved when the loop first waits for a frame: the app is initialised
let initialised;
const started = new Promise((resolve) => { initialised = resolve; });

export const imports = (ctx) => ({
  c: {
    // the canvas of the selector: Emscripten's (its GLFW's window), before glfwInit
    cimgui_use_canvas: (p, n) => {
      canvas = document.querySelector(ctx.host.string(p, n));
      canvas.addEventListener('contextmenu', (e) => e.preventDefault());
      ctx.C.canvas = canvas;
    },
    // the window follows the canvas' container
    cimgui_container_width: () => Math.max(1, Math.floor(canvas.parentElement.clientWidth)),
    cimgui_container_height: () => Math.max(1, Math.floor(canvas.parentElement.clientHeight)),
    cimgui_is_apple: () => (/mac|iphone|ipad|ipod/i.test(navigator.userAgentData?.platform ?? navigator.userAgent) ? 1 : 0),
    // suspending: until the next animation frame
    cimgui_wait_frame: new WebAssembly.Suspending(() => {
      initialised();
      return new Promise((resolve) => requestAnimationFrame(() => {
        ctx.page.frames++;
        resolve();
      }));
    }),
  },
});

export async function run(ctx) {
  ctx.page.frames = 0;
  // the app's loop: its end (`ui!` returned :imgui_exit_loop) or a failure (in `init` too) stops the page
  const loop = ctx.exports.cimgui_main();
  loop.then(() => ctx.fail('The app stopped', 'its loop ended'), (e) => ctx.fail('The app failed', e));
  // (an end or failure before the first frame is reported above: no canvas to focus)
  const waiting = await Promise.race([started.then(() => true), loop.then(() => false, () => false)]);
  if (waiting) canvas.focus();
}
