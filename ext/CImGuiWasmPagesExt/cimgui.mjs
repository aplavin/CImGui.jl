// The page of a CImGui app (CImGui.web_part): the canvas of its GLFW window, the page's facts the frame loop asks for
// (page functions of "c"), and the driver calling `cimgui_init` once and `cimgui_frame` per animation frame.
const canvas = () => document.getElementById('canvas');

export const cOptions = () => ({ canvas: canvas() });

export const imports = () => ({
  c: {
    // the window follows the canvas' container
    cimgui_container_width: () => Math.max(1, Math.floor(canvas().parentElement.clientWidth)),
    cimgui_container_height: () => Math.max(1, Math.floor(canvas().parentElement.clientHeight)),
    cimgui_is_apple: () => (/Mac|iPhone|iPad|iPod/.test(navigator.platform || navigator.userAgent) ? 1 : 0),
  },
});

export function run(ctx) {
  // frames are synchronous calls
  if (ctx.jspi) throw new Error(`module ${ctx.name} uses JavaScript Promise Integration, which CImGui's frame loop does not`);
  const c = canvas();
  c.addEventListener('contextmenu', (e) => e.preventDefault());
  ctx.exports.cimgui_init();
  c.focus();
  ctx.page.frames = 0;
  const frame = () => {
    try {
      ctx.exports.cimgui_frame();
    } catch (e) {
      ctx.fail('A frame failed', e);
      return;
    }
    ctx.page.frames++;
    requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
}
