// The browser test of the test app (TestApp.jl), built in <root>: opens it with the harness <harness>, clicks, types,
// scrolls, screenshots (to <screenshot>) and resizes it, and prints JSON of what the app's exports read at each step,
// with the console log.
import { pathToFileURL } from 'node:url';
const [harness, root, screenshot] = process.argv.slice(2);
const { openPage } = await import(pathToFileURL(harness));
const s = await openPage({ root, width: 1000, height: 700 });
const x = (call) => s.eval(`wasmPages.modules.main.exports.${call}`);
const point = async (k) => [await x(`test_point(${k}, 1)`), await x(`test_point(${k}, 2)`)];
const display = async () => [await x('test_display(1)'), await x('test_display(2)')];
const click = async ([px, py]) => {
  await s.move(px, py); await s.frames(2);
  await s.down(); await s.frames(2);
  await s.up(); await s.frames(2);
};
try {
  const r = { ready: await s.eval('wasmPages.ready'), error: await s.eval('wasmPages.error') };
  const f0 = await s.eval('wasmPages.frames');
  await s.frames(10);
  r.frames = [f0, await s.eval('wasmPages.frames')];
  r.display = await display();

  const button = await point(1);
  for (let i = 0; i < 3; i++) await click(button);
  r.clicks = await x('test_clicks()');

  await click(await point(2));
  for (const k of 'abc12') { await s.key(k); await s.frames(2); }
  const bytes = [];
  for (let i = 1; ; i++) { const b = await x(`test_text(${i})`); if (b === 0) break; bytes.push(b); }
  r.text = String.fromCharCode(...bytes);

  const [cx, cy] = await point(3);
  await s.move(cx, cy); await s.frames(2);
  r.scroll = [await x('test_scroll()')];
  // one notch down (100 CSS pixels), as a wheel event of the canvas
  await s.eval(`document.getElementById('canvas').dispatchEvent(new WheelEvent('wheel',
    { deltaY: 100, deltaMode: 0, clientX: ${cx}, clientY: ${cy}, bubbles: true, cancelable: true })), true`);
  await s.frames(4);
  r.scroll.push(await x('test_scroll()'));

  r.plot = [];
  for (let i = 1; i <= 4; i++) r.plot.push(await x(`test_plot(${i})`));
  await s.screenshot(screenshot);

  // the canvas' container shrinks by 200 × 100
  await s.eval(`Object.assign(document.getElementById('stage').style, { right: '200px', bottom: '100px' }), true`);
  await s.frames(4);
  r.resized = await display();
  r.error = await s.eval('wasmPages.error');
  console.log(JSON.stringify({ value: r, logs: s.logs }));
} finally {
  await s.close();
}
