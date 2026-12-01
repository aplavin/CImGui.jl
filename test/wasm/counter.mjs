// The browser test of the counter app (CounterApp.jl), built in <root>: 100 frames send Add(2), then three clicks of
// "Add 1"; prints JSON of the totals the app shows and the console log.
import { pathToFileURL } from 'node:url';
const [harness, root] = process.argv.slice(2);
const { openPage } = await import(pathToFileURL(harness));
const s = await openPage({ root, width: 800, height: 600 });
const x = (call) => s.eval(`wasmPages.modules.main.exports.${call}`);
// frames until the total is `n`: whether it got there
const until = async (n) => {
  for (let i = 0; i < 600; i++) {
    if ((await x('test_total()')) === n) return true;
    await s.frames(1);
  }
  return false;
};
try {
  const r = { ready: await s.eval('wasmPages.ready'), error: await s.eval('wasmPages.error') };
  r.reached = [await until(200)];
  const button = [await x('test_button(1)'), await x('test_button(2)')];
  for (let i = 0; i < 3; i++) {
    await s.move(...button); await s.frames(2);
    await s.down(); await s.frames(2);
    await s.up(); await s.frames(2);
  }
  r.reached.push(await until(203));
  r.total = await x('test_total()');
  r.clicks = await x('test_clicks()');
  r.error = await s.eval('wasmPages.error');
  console.log(JSON.stringify({ value: r, logs: s.logs }));
} finally {
  await s.close();
}
