// Takes the screenshots of the documentation. Started by dev/screenshots.sh.
const { chromium } = require("playwright");
const path = require("path");

const base = process.env.BASE_URL;
const ids = JSON.parse(process.env.SCREENSHOT_IDS);
const out = path.join(__dirname, "..", "docs", "images");
const desktop = { width: 1180, height: 820 };
const phone = { width: 375, height: 740 };
const heights = { attachments: 960, resend: 880, "poll-results": 1060 };
const project = `/projects/${ids.project}`;

// Name, path and, where needed, the steps before the picture is taken.
const pages = [
  ["start", project],
  ["event", `${project}/events/${ids.event}`],
  ["attendance", `${project}/events/${ids.event}/attendance`],
  ["layout", `${project}/layouts/new`, fillLayout],
  ["templates", `${project}/content-templates`],
  ["attachments", `${project}/campaigns/${ids.draft}`, scrollTo("#campaign-attachments")],
  ["email-preview", `${project}/events/${ids.event}/email-preview`],
  ["resend", `${project}/campaigns/${ids.sent}/resend`, chooseSegment],
  ["theme", `${project}/theme`],
  ["poll-results", `${project}/polls/${ids.poll}`],
];

// Pages of recipients: no login, light or dark is not theirs to pick.
const publicPages = [
  ["reply", ids.reply, { width: 430, height: 590 }],
  ["poll-answer", ids.answer, { width: 390, height: 664 }, answerFirstDate],
];

async function fillLayout(page) {
  await page.fill('input[name="layout[name]"]', "Example Club");
  await page.fill('textarea[name="layout[header]"]', "**Example Club** · News for our members");
  await page.waitForTimeout(1500);
}

async function chooseSegment(page) {
  await page.selectOption('select[name="segment_id"]', { label: "Choir" });
  await page.getByRole("button", { name: "Show recipients" }).click();
  await page.waitForLoadState("networkidle");
}

// The bar with the progress shows only after the first choice.
async function answerFirstDate(page) {
  await page.locator('#poll-date-form input[value="yes"]').first().check({ force: true });
}

function scrollTo(selector) {
  return async (page) => {
    await page.locator(selector).first().scrollIntoViewIfNeeded();
  };
}

async function open(browser, viewport, theme) {
  const context = await browser.newContext({
    viewport,
    deviceScaleFactor: 2,
    colorScheme: theme,
    locale: "en-GB",
    reducedMotion: "reduce",
  });
  await context.addInitScript((value) => {
    window.localStorage.setItem("eventletter-theme", value);
  }, theme);
  const page = await context.newPage();
  await page.goto(`${base}/auth/login`);
  await page.fill('input[type=email]', "demo@example.org");
  await page.fill('input[type=password]', "Example-Demo-Login");
  await Promise.all([page.waitForNavigation(), page.click('button.button--cta')]);
  return { context, page };
}

async function shot(page, name, url, prepare) {
  const response = await page.goto(base + url);
  if (!response.ok()) throw new Error(`${name}: ${url} answered ${response.status()}`);
  await page.waitForLoadState("networkidle");
  if (prepare) await prepare(page);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(out, `${name}.png`), animations: "disabled" });
  console.log(`${name}.png`);
}

(async () => {
  const browser = await chromium.launch();
  try {
    const dark = await open(browser, desktop, "dark");
    for (const [name, url, prepare] of pages) {
      await dark.page.setViewportSize({ ...desktop, height: heights[name] || desktop.height });
      await shot(dark.page, name, url, prepare);
    }

    const light = await open(browser, desktop, "light");
    await shot(light.page, "start-light", project);

    for (const [name, url, viewport, prepare] of publicPages) {
      const context = await browser.newContext({ viewport, deviceScaleFactor: 2, locale: "en-GB" });
      await shot(await context.newPage(), name, url, prepare);
    }

    const small = await open(browser, phone, "dark");
    await shot(small.page, "start-phone", project);
  } finally {
    await browser.close();
  }
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
