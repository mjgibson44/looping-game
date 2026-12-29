// Renders the Google Play graphics (android/store/graphics/*.svg) to PNG with Playwright's Chromium.
// Usage: node scripts/render_svg.js
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const folder = path.join(__dirname, '../android/store/graphics');
(async () => {
  const browser = await chromium.launch();
  for (const file of fs.readdirSync(folder).filter((f) => f.endsWith('.svg'))) {
    const svg = fs.readFileSync(path.join(folder, file), 'utf8');
    const [, width, height] = svg.match(/width="(\d+)" height="(\d+)"/).map(Number);
    const page = await browser.newPage({ viewport: { width, height } });
    await page.setContent(`<style>body{margin:0}svg{display:block}</style>${svg}`);
    await page.screenshot({ path: path.join(folder, file.replace('.svg', '.png')) });
  }
  await browser.close();
})();
