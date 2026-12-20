// Playwright MCP browser_run_code: open the preview in comparison mode, then pass this file as the page function.
async page => {
  const check = (condition, message) => { if (!condition) throw Error(message) };
  const layouts = ['nordic', 'arcane', 'minimalist'];
  const visible = page.locator('article:visible');
  const report = [];
  await page.reload();
  for (const width of [1440, 1024, 390, 320]) {
    await page.setViewportSize({width, height: 850});
    const positions = await visible.evaluateAll(items => items.map(item => item.getBoundingClientRect().top));
    check(positions.length === 3, 'missing preview');
    check(new Set(positions).size === (width > 1000 ? 1 : 3), 'comparison layout at ' + width);
    check(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'overflow at ' + width);
    for (const layout of layouts) {
      await page.locator('.' + layout + ' .label button').click();
      await page.locator('nav a[href="#' + layout + '"][aria-current]').waitFor();
      check(await visible.count() === 1, 'full width mode');
      const firstHeading = visible.locator('h3').first();
      check(await firstHeading.textContent() === 'What this mod does and why', 'missing opening heading');
      check(await visible.locator('h3 + .intro').count() === 1, 'missing introduction below heading');
      const intro = await visible.locator('.intro').innerText();
      check(['different inventory icons', 'know the spell', 'only read the tome'].every(phrase => intro.includes(phrase)), 'missing distinction between known and read');
      const headings = await visible.locator('h3').allTextContents();
      check(headings.length === 6 && !headings.includes('Why it helps'), 'expected a single combined introduction');
      check(await visible.locator('dt').count() === 3, 'missing legend');
      const otherMods = visible.locator('.other-mods');
      check(await otherMods.getByRole('heading', {name: 'My Other Mods'}).isVisible(), 'missing mod links section');
      const targets = await otherMods.locator('a').evaluateAll(links => links.map(link => link.href));
      const expected = [174815, 173346, 152473].map(id => 'https://www.nexusmods.com/skyrimspecialedition/mods/' + id);
      check(targets.join() === expected.join(), 'incorrect links to other mods');
      const credit = visible.locator('p').filter({hasText: 'I adapted the eye icon'});
      check(await credit.locator('a[href="https://www.nexusmods.com/profile/Dodowingster"]').count() === 1, 'missing author credit');
      check(await credit.locator('a[href="https://www.nexusmods.com/skyrimspecialedition/mods/98619"]').count() === 1, 'missing icon source');
      const install = visible.locator('h3 + p').filter({hasText: 'Install Dynamic Inventory Icon Injector'});
      check(await install.locator('a[href="https://www.nexusmods.com/skyrimspecialedition/mods/174136"]').count() === 1, 'missing DIII link');
      check((await install.innerText()).includes('all the requirements') && !(await visible.innerText()).includes('Address Library'), 'DIII requirements');
      check(await visible.evaluate(el => el.scrollWidth <= el.clientWidth), 'article overflow');
      await visible.locator('.shot').click();
      const viewer = page.getByRole('dialog');
      await viewer.waitFor();
      check(await viewer.locator('img').evaluate(img => img.naturalWidth === 706 && img.width <= innerWidth), 'full image');
      if (layout === 'arcane') await viewer.locator('button').click();
      else await page.keyboard.press('Escape');
      await viewer.waitFor({state:'hidden'});
      await page.getByText('Compare all').click();
      await page.locator('nav a[href="#compare"][aria-current]').waitFor();
    }
    report.push(width + 'px passed');
  }
  for (const layout of layouts) {
    await page.locator('nav a[href="#' + layout + '"]').click();
    await page.locator('nav a[href="#' + layout + '"][aria-current]').waitFor();
    await page.reload();
    check(await page.locator('.' + layout + ' article').isVisible(), 'deep link ' + layout);
    if (layout !== 'minimalist') {
      await visible.locator('.banner').evaluate(element => {
        const image = new Image();
        image.src = getComputedStyle(element).backgroundImage.match(/url\("([^"]+)"\)/)[1];
        return image.decode();
      });
    }
  }
  await page.setViewportSize({width: 1512, height: 900});
  await page.getByText('Compare all').click();
  return report;
}
