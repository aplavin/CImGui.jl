// The page of a CImGui app (CImGui.web_part): the canvas of its GLFW window; the page's facts and the wait for the next
// animation frame the app's loop asks for (page functions of "c"); the driver starting that loop, `cimgui_main`.
const canvas = () => document.getElementById('canvas');

// resolved when the loop first waits for a frame: the app is initialised
let initialised;
const started = new Promise((resolve) => { initialised = resolve; });

export const cOptions = () => ({ canvas: canvas() });

export const imports = (ctx) => ({
  c: {
    // the window follows the canvas' container
    cimgui_container_width: () => Math.max(1, Math.floor(canvas().parentElement.clientWidth)),
    cimgui_container_height: () => Math.max(1, Math.floor(canvas().parentElement.clientHeight)),
    cimgui_is_apple: () => (/Mac|iPhone|iPad|iPod/.test(navigator.platform || navigator.userAgent) ? 1 : 0),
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
  const c = canvas();
  c.addEventListener('contextmenu', (e) => e.preventDefault());
  ctx.page.frames = 0;
  // the app's loop, for good: a failure (in `init` too) stops the page
  const loop = ctx.exports.cimgui_main();
  loop.then(() => ctx.fail('The app stopped', new Error('cimgui_main returned')), (e) => ctx.fail('The app failed', e));
  await Promise.race([started, loop]);
  c.focus();
}
