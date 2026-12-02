import { afterEach, beforeEach, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { wakeBookingTelegram } from "./telegram-wakeup";
const id = "11111111-1111-4111-8111-111111111111";
const fetcher = vi.fn();
beforeEach(() => {
  vi.stubGlobal("fetch", fetcher);
  fetcher.mockReset().mockResolvedValue({ ok: true });
  vi.stubEnv("NOTIFICATIONS_MODE", "live");
  vi.stubEnv("NOTIFICATIONS_EXTERNAL_APPROVED", "true");
  vi.stubEnv("NOTIFICATION_CRON_SECRET", "s".repeat(32));
  vi.stubEnv("KJM_ADMIN_BASE_URL", "https://admin.example");
  vi.stubEnv("NODE_ENV", "production");
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});
it("wakes only the saved booking using a private authenticated server call", async () => {
  await wakeBookingTelegram(id);
  expect(fetcher).toHaveBeenCalledWith(
    new URL(`https://admin.example/api/internal/notifications/booking/${id}`),
    expect.objectContaining({
      method: "POST",
      headers: { Authorization: `Bearer ${"s".repeat(32)}` },
      redirect: "error",
      cache: "no-store",
    }),
  );
});
it.each([
  ["NOTIFICATIONS_MODE", "disabled"],
  ["NOTIFICATIONS_EXTERNAL_APPROVED", "false"],
  ["NOTIFICATION_CRON_SECRET", "short"],
  ["KJM_ADMIN_BASE_URL", "http://admin.example"],
  ["KJM_ADMIN_BASE_URL", "https://user:password@admin.example"],
])("does not send with invalid configuration %s", async (name, value) => {
  vi.stubEnv(name, value);
  await wakeBookingTelegram(id);
  expect(fetcher).not.toHaveBeenCalled();
});
it("never fails the saved booking if ADMIN is unavailable", async () => {
  const log = vi.spyOn(console, "error").mockImplementation(() => {});
  fetcher.mockRejectedValue(new Error("secret"));
  await expect(wakeBookingTelegram(id)).resolves.toBeUndefined();
  expect(log).toHaveBeenCalledWith(
    "Telegram booking wakeup unavailable; queued alert requires retry.",
  );
  log.mockRestore();
});
