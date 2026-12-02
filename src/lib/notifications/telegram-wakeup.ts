import "server-only";
import { z } from "zod";

/** Called only after booking ownership/finalization succeeds. ADMIN owns delivery and leases. */
export async function wakeBookingTelegram(bookingId: string) {
  if (
    process.env.NOTIFICATIONS_MODE !== "live" ||
    process.env.NOTIFICATIONS_EXTERNAL_APPROVED !== "true"
  )
    return;
  const secret =
    process.env.NOTIFICATION_CRON_SECRET || process.env.CRON_SECRET;
  if (!secret || secret.length < 32 || !z.uuid().safeParse(bookingId).success)
    return;
  try {
    const base = new URL(process.env.KJM_ADMIN_BASE_URL || "");
    const local =
      process.env.NODE_ENV === "development" &&
      base.protocol === "http:" &&
      ["localhost", "127.0.0.1"].includes(base.hostname);
    if (
      (base.protocol !== "https:" && !local) ||
      base.username ||
      base.password
    )
      return;
    const response = await fetch(
      new URL(`/api/internal/notifications/booking/${bookingId}`, base),
      {
        method: "POST",
        headers: { Authorization: `Bearer ${secret}` },
        cache: "no-store",
        redirect: "error",
        signal: AbortSignal.timeout(25000),
      },
    );
    if (!response.ok)
      console.error(
        "Telegram booking wakeup unavailable; queued alert requires retry.",
      );
  } catch {
    // The booking stays saved. A scheduler can retry the existing durable queue.
    console.error(
      "Telegram booking wakeup unavailable; queued alert requires retry.",
    );
  }
}
