const path = require('path');
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');

const shots = [
  ['iphone.html', '#a', 'iphone-ways-in.png', 984],
  ['iphone.html', '#b', 'iphone-in-use.png', 984],
  ['iphone.html', '#g', 'iphone-guardrails.png', 984],
  ['mac.html', '#m', 'mac.png', 1640],
];

(async () => {
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  for (const [file, part, out, width] of shots) {
    const page = await (await browser.newContext({ deviceScaleFactor: 2, viewport: { width, height: 1200 } })).newPage();
    const answer = await page.goto('file://' + path.join(__dirname, file)).catch(() => null);
    if (!answer) continue;
    await page.waitForLoadState('load');
    await (await page.$(part)).screenshot({ path: path.join(__dirname, out) });
  }
  await browser.close();
})();
