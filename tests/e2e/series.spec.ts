import { randomBytes } from "node:crypto";
import type { Page } from "@playwright/test";
import { admin, deleteSeries } from "./support/admin";
import { E2E_SESSION_PREFIX } from "./support/sweep";
import { expect, hydrated, test } from "./support/fixtures";

test.use({ viewport: { width: 1280, height: 800 } });

const WAIT = { timeout: 15_000 };

function jakartaTomorrow(): string {
  const today = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Jakarta" }).format(new Date());
  const next = new Date(`${today}T00:00:00Z`);
  next.setUTCDate(next.getUTCDate() + 1);
  return next.toISOString().slice(0, 10);
}

function weekRows(page: Page) {
  return page.locator("tbody").getByRole("row");
}

function rowsWithStatus(page: Page, status: string) {
  return weekRows(page).filter({ has: page.getByText(status, { exact: true }) });
}

async function createSeriesViaForm(page: Page, title: string): Promise<string> {
  await page.goto("/series/new");
  const submit = page.getByRole("button", { name: "Create series" });
  await hydrated(submit);

  await page.getByLabel("Title").fill(title);
  await page.getByLabel("First date").fill(jakartaTomorrow());
  await page.getByLabel("Location", { exact: true }).fill("E2E Hall");
  await submit.click();

  await expect(page).toHaveURL(/\/series\/[0-9a-f-]{36}$/, WAIT);
  await expect(page.getByRole("heading", { name: title })).toBeVisible();
  return new URL(page.url()).pathname.split("/")[2];
}

test.describe("recurring series", () => {
  let createdId: string | null = null;

  test.afterEach(async () => {
    if (createdId) await deleteSeries(createdId);
    createdId = null;
  });

  test("host creates a weekly series, publishes all drafts, and both locales list them", async ({
    asUser,
    users,
    browser,
  }) => {
    const title = `${E2E_SESSION_PREFIX}series ${randomBytes(3).toString("hex")}`;
    const host = await asUser(users.host);
    createdId = await createSeriesViaForm(host, title);

    await expect(weekRows(host)).toHaveCount(8, WAIT);
    await expect(rowsWithStatus(host, "draft")).toHaveCount(8);

    const openPublish = host.getByRole("button", { name: "Publish drafts" });
    await hydrated(openPublish);
    await openPublish.click();
    const dialog = host.getByRole("dialog", { name: "Publish drafts?" });
    await dialog.getByRole("button", { name: "Publish all drafts" }).click();
    await expect(dialog).toBeHidden(WAIT);
    await expect(rowsWithStatus(host, "scheduled")).toHaveCount(8, WAIT);

    const { data, error } = await admin()
      .from("sessions")
      .select("status, title")
      .eq("series_id", createdId);
    expect(error).toBeNull();
    expect(data).toHaveLength(8);
    expect(data?.every((row) => row.status === "scheduled" && row.title === title)).toBe(true);

    const visitor = await browser.newContext();
    try {
      const page = await visitor.newPage();
      for (const locale of ["en", "id"]) {
        await page.goto(`/${locale}/sessions`);
        await expect(page.getByText(title, { exact: true }).first()).toBeVisible(WAIT);
      }
    } finally {
      await visitor.close();
    }
  });

  test("host skips a draft week and it stays skipped after reload", async ({ asUser, users }) => {
    const title = `${E2E_SESSION_PREFIX}series ${randomBytes(3).toString("hex")}`;
    const host = await asUser(users.host);
    createdId = await createSeriesViaForm(host, title);

    const firstDraft = rowsWithStatus(host, "draft").first();
    const skip = firstDraft.getByRole("button", { name: "Skip", exact: true });
    await hydrated(skip);
    const date = (await firstDraft.getByRole("cell").first().innerText()).trim();
    await skip.click();

    const row = weekRows(host).filter({ hasText: date });
    await expect(row.getByText("Skipped", { exact: true })).toBeVisible(WAIT);

    await host.reload();
    await expect(row.getByText("Skipped", { exact: true })).toBeVisible(WAIT);
    await expect(row.getByRole("button", { name: "Unskip" })).toBeVisible();

    const { data, error } = await admin()
      .from("series_skips")
      .select("occurrence_date")
      .eq("series_id", createdId);
    expect(error).toBeNull();
    expect(data).toHaveLength(1);
  });
});

test("member visiting the series list is redirected to the dashboard", async ({ asUser, users }) => {
  const page = await asUser(users.memberA);
  await page.goto("/series");
  await expect(page).toHaveURL("/dashboard");
});
