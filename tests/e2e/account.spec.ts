import { admin, createUser, deleteUser, type TestUser } from "./support/admin";
import { expect, formAlert, hydrated, logIn, test } from "./support/fixtures";
import { en } from "./support/messages";

const EXPORT_KEYS = [
  "account",
  "profile",
  "private",
  "skill_level",
  "participations",
  "guests_registered",
  "matches",
  "memberships",
  "series",
  "gallery_uploads",
];

async function withUser(o: Parameters<typeof createUser>[0], run: (user: TestUser) => Promise<void>) {
  const user = await createUser(o);
  try {
    await run(user);
  } finally {
    await deleteUser(user.id).catch(() => undefined);
  }
}

test("member downloads their data export", async ({ asUser, users }) => {
  const page = await asUser(users.memberA);
  await page.goto("/profile");
  await expect(page.getByRole("link", { name: "Download my data" })).toBeVisible();

  const response = await page.request.get("/api/me/export");
  expect(response.status()).toBe(200);
  expect(response.headers()["content-disposition"]).toMatch(
    /^attachment; filename="twogether-export-\d{4}-\d{2}-\d{2}\.json"$/,
  );
  const body = await response.json();
  expect(Object.keys(body).sort()).toEqual([...EXPORT_KEYS].sort());
  expect(body.profile.full_name).toBe(users.memberA.fullName);
});

test("member deletes their account and cannot sign in again", async ({ browser }) => {
  await withUser({ label: "delete-self" }, async (user) => {
    const context = await browser.newContext();
    try {
      const page = await context.newPage();
      await page.goto("/login");
      await logIn(page, user.email, user.password);
      await page.waitForURL("/dashboard");

      await page.goto("/profile");
      const trigger = page.getByRole("button", { name: "Delete account", exact: true });
      await hydrated(trigger);
      await trigger.click();
      const dialog = page.getByRole("dialog");
      await dialog.getByLabel(`Type ${user.email} to confirm`).fill(user.email);
      await dialog.getByRole("button", { name: "Delete my account" }).click();

      await expect(page.getByText(en.accountDeleted.message).first()).toBeVisible({ timeout: 30_000 });
      await expect(page).toHaveURL(/\/(en)?$/);
    } finally {
      await context.close();
    }

    const fresh = await browser.newContext();
    try {
      const page = await fresh.newPage();
      await page.goto("/login");
      await logIn(page, user.email, user.password);
      await expect(formAlert(page)).toBeVisible();
      await expect(page).toHaveURL(/\/login/);
    } finally {
      await fresh.close();
    }
  });
});

test("host who owns a scheduled session cannot delete their account", async ({ browser, makeSession }) => {
  await withUser({ label: "delete-host", role: "host" }, async (host) => {
    await makeSession(host);
    const context = await browser.newContext();
    try {
      const page = await context.newPage();
      await page.goto("/login");
      await logIn(page, host.email, host.password);
      await page.waitForURL("/dashboard");

      await page.goto("/profile");
      const trigger = page.getByRole("button", { name: "Delete account", exact: true });
      await hydrated(trigger);
      await trigger.click();
      const dialog = page.getByRole("dialog");
      await dialog.getByLabel(`Type ${host.email} to confirm`).fill(host.email);
      await dialog.getByRole("button", { name: "Delete my account" }).click();

      await expect(dialog.getByRole("alert")).toHaveText(
        "You own upcoming sessions. Hand them over or cancel them before deleting your account.",
      );
      await page.goto("/dashboard");
      await expect(page).toHaveURL(/\/dashboard/);
    } finally {
      await context.close();
    }
  });
});

test("admin deletes a member from the admin table", async ({ browser }) => {
  const adminUser = await createUser({ label: "admin-del", role: "admin" });
  try {
    await withUser({ label: "doomed" }, async (doomed) => {
      const context = await browser.newContext();
      try {
        const page = await context.newPage();
        await page.goto("/login");
        await logIn(page, adminUser.email, adminUser.password);
        await page.waitForURL("/dashboard");

        await page.goto("/admin");
        const row = page.getByRole("row").filter({ hasText: doomed.fullName });
        const trigger = row.getByRole("button", { name: "Delete member" });
        await hydrated(trigger);
        await trigger.click();
        const dialog = page.getByRole("dialog");
        await dialog.getByLabel(`Type ${doomed.email} to confirm`).fill(doomed.email);

        await dialog.getByRole("button", { name: "Delete member" }).click();

        // The open modal aria-hides the table, so a role query sees no rows until the dialog closes.
        await expect(page.getByText("Member deleted").first()).toBeVisible({ timeout: 30_000 });
        await expect(dialog).toHaveCount(0);
        await expect(page.getByRole("row").filter({ hasText: adminUser.fullName })).toHaveCount(1);
        await expect(row).toHaveCount(0);
        const { data } = await admin().from("profiles").select("id").eq("id", doomed.id);
        expect(data ?? []).toHaveLength(0);
      } finally {
        await context.close();
      }
    });
  } finally {
    await deleteUser(adminUser.id).catch(() => undefined);
  }
});
