const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const b = await chromium.launch();
  for (const [name, w, h] of [['thumbnail', 1920, 1080], ['icon', 512, 512]]) {
    const p = await b.newPage({ viewport: { width: w, height: h } });
    await p.goto('file://' + path.join(__dirname, name + '.svg'));
    await p.screenshot({ path: path.join(__dirname, name + '.png') });
    await p.close();
  }
  await b.close();
})();
