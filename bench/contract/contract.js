// HTTP contract suite (bench:T1): the one definition of "this build serves
// root §I" (root V1, bench V1). Runs unchanged against any build:
//
//   k6 run -e TARGET=http://localhost:3101 bench/contract/contract.js
//
// SEED ASSUMPTION (the build's DB must hold it before the run):
//   - active event type, slug `intro-30`, duration 30 min, no required
//     questions, 0 buffers, minimum notice < 7 days, horizon ≥ 21 days;
//   - weekly availability Mon–Fri 09:00–17:00 in `Europe/Warsaw`
//     (`CALENDEX_TIME_ZONE=Europe/Warsaw`);
//   - no date overrides and no other bookings in the week the suite uses
//     (the Monday of the week after next); fake Google reports it free.
//   - owner email = OWNER_EMAIL (default owner@example.com), the build's
//     `CALENDEX_OWNER_EMAIL`.
//
// SERVICE DEPENDENCY: magic links and confirmation mail are read from
// Mailpit's HTTP API at MAILPIT (default http://localhost:8025):
// GET /api/v1/messages and GET /api/v1/message/{ID}. The build's SMTP_URL
// must point at the same Mailpit (root C7), and its job runner must run.
//
// One VU, one iteration; every check must pass (thresholds below).
import { check, group } from "k6";
import http from "k6/http";
import {
  TARGET,
  addDays,
  contractWeek,
  forgedToken,
  formState,
  get,
  inSeedAvailability,
  isRedirect,
  isoUtc,
  locationPath,
  magicLinkPath,
  magicLinksNow,
  mailTo,
  normalized,
  post,
  slotIds,
  warsawMidnight,
} from "./lib.js";

export const options = {
  vus: 1,
  iterations: 1,
  thresholds: { checks: ["rate==1"] },
};

const SLUG = "intro-30";
const TZ = "Europe/Warsaw";
const OWNER = __ENV.OWNER_EMAIL || "owner@example.com";
const ADMIN_PAGES = ["/admin", "/admin/availability", "/admin/overrides", "/admin/event_types", "/admin/calendar"];

function slotPage(week, tz) {
  return get(`/${SLUG}?week=${week}&tz=${encodeURIComponent(tz)}`);
}

function inWeek(week) {
  const from = warsawMidnight(week) / 1000;
  const to = warsawMidnight(addDays(week, 7)) / 1000;
  return (unix) => unix >= from && unix < to;
}

function book(startUnix, email, state) {
  return post(
    `/${SLUG}/bookings`,
    { start_at: isoUtc(startUnix), tz: TZ, name: "Contract Suite", email },
    state,
  );
}

function readiness() {
  const res = http.get(`${TARGET}/up`);
  return check(res, { "GET /up → 200": (r) => r.status === 200 });
}

function index() {
  const res = get("/");
  check(res, {
    "GET / → 200": (r) => r.status === 200,
    "GET / lists intro-30": (r) => /href="(https?:\/\/[^/"]+)?\/intro-30["?]/.test(r.body || ""),
  });
}

// Slot page: week & tz params, `<button id="slot-<unix>">` (root §I, V3, V4).
function slots(week) {
  const res = slotPage(week, TZ);
  const ids = slotIds(res.body);
  const next = slotIds(slotPage(addDays(week, 7), TZ).body);
  const utc = slotIds(slotPage(week, "UTC").body);
  check(res, {
    "GET /:slug?week&tz → 200": (r) => r.status === 200,
    // The notice marks a page whose free/busy call failed (root V5); the
    // fake answers here, so the page is whole. bench/slots.js counts a page
    // with it as an error (bench B4).
    "slot page has no #google-notice while Google answers": (r) => !/id="google-notice"/.test(r.body || ""),
    "slot page has slot buttons": () => ids.length > 0,
    "every slot inside Mon–Fri 09:00–17:00 Warsaw on 30 min grid": () =>
      ids.length > 0 && ids.every(inSeedAvailability),
    "every slot inside the 7 days from week": () => ids.length > 0 && ids.every(inWeek(week)),
    "week param moves the page by 7 days": () =>
      next.length > 0 && next.every(inWeek(addDays(week, 7))),
    "tz param keeps slot ids (unix UTC)": () =>
      utc.length === ids.length && [...utc].sort().every((u, i) => u === [...ids].sort()[i]),
  });
  return { page: res, ids };
}

// Booking, confirmation, cancel, reschedule (root §I, V2, V9).
function booking(week, page, ids, runId) {
  // Distinct free slots from the week's end, away from the first slots.
  const [slotA, slotB, slotC, slotD, slotE] = ids.slice(-5);
  const email = `contract-${runId}@example.com`;
  const since = Date.now();
  const action = `/${SLUG}/bookings`;

  // CSRF: no token, fresh cookie jar → refused, nothing booked (root V11).
  const forged = post(
    action,
    { start_at: isoUtc(slotE), tz: TZ, name: "Forged", email: `forged-${runId}@example.com` },
    { fields: {}, headers: {} },
    new http.CookieJar(),
  );
  check(forged, {
    "booking POST without CSRF token refused (4xx)": (r) => r.status >= 400 && r.status < 500,
    "booking POST without CSRF token books nothing": () =>
      slotIds(slotPage(week, TZ).body).includes(slotE),
  });

  const invalid = book(slotD, "not-an-email", formState(page, action));
  check(invalid, { "booking POST invalid email → 422": (r) => r.status === 422 });

  const made = book(slotA, email, formState(page, action));
  const pathA = locationPath(made);
  check(made, {
    "booking POST → 303": (r) => r.status === 303,
    "booking POST → Location /b/:token": () => /^\/b\/[^/?#]+$/.test(pathA),
  });

  const taken = book(slotA, `taken-${runId}@example.com`, formState(slotPage(week, TZ), action));
  check(taken, { "booking POST taken slot → 409": (r) => r.status === 409 });
  check(null, {
    "booked slot leaves the slot page": () => !slotIds(slotPage(week, TZ).body).includes(slotA),
  });

  const other = book(slotB, `other-${runId}@example.com`, formState(slotPage(week, TZ), action));
  const pathB = locationPath(other);
  check(other, { "second booking POST → 303": (r) => r.status === 303 });

  const confirmation = get(pathA);
  check(confirmation, { "GET /b/:token → 200": (r) => r.status === 200 });
  check(get("/b/not-a-real-token"), { "GET /b/<unknown> → 4xx": (r) => r.status >= 400 && r.status < 500 });

  const mail = mailTo(email, since, 20);
  check(mail, { "confirmation mail reaches booker (Mailpit)": (m) => m.length > 0 });

  // Reschedule: page lists slots; taken target → 409; free target → 303.
  const reschedulePage = get(`${pathA}/reschedule`);
  check(reschedulePage, {
    "GET /b/:token/reschedule → 200": (r) => r.status === 200,
    "reschedule page has slot buttons": (r) => slotIds(r.body).length > 0,
  });
  const clash = post(`${pathA}/reschedule`, { start_at: isoUtc(slotB) }, formState(reschedulePage, `${pathA}/reschedule`));
  check(clash, { "reschedule POST taken slot → 409": (r) => r.status === 409 });
  const moved = post(
    `${pathA}/reschedule`,
    { start_at: isoUtc(slotC) },
    formState(get(`${pathA}/reschedule`), `${pathA}/reschedule`),
  );
  check(moved, {
    "reschedule POST → 303": (r) => r.status === 303,
    "reschedule POST → Location /b/:token": () => locationPath(moved) === pathA,
  });

  // Cancel: CSRF-less POST refused; with token → 303 back to the booking.
  const forgedCancel = post(`${pathA}/cancel`, {}, { fields: {}, headers: {} }, new http.CookieJar());
  check(forgedCancel, {
    "cancel POST without CSRF token refused (4xx)": (r) => r.status >= 400 && r.status < 500,
  });
  const cancelled = post(`${pathA}/cancel`, {}, formState(get(pathA), `${pathA}/cancel`));
  check(cancelled, {
    "cancel POST → 303": (r) => r.status === 303,
    "cancel POST → Location /b/:token": () => locationPath(cancelled) === pathA,
  });
  check(get(pathA), { "GET /b/:token after cancel → 200": (r) => r.status === 200 });

  // A cancelled booking is never moved (root V9): reschedule page and POST
  // answer 303 back to the booking (rails/packs/booking/README.md, binding
  // by root C16), and the booking's page shows the same time after. slotD
  // is free: the invalid-email POST above booked nothing. The token comes
  // from the booking's page, else, when that page has no form or meta, the
  // slot page.
  const lateView = get(`${pathA}/reschedule`);
  check(lateView, {
    "GET /b/:token/reschedule after cancel → 303 /b/:token": (r) =>
      r.status === 303 && locationPath(r) === pathA,
  });
  const before = get(pathA);
  let lateState = formState(before, `${pathA}/reschedule`);
  if (Object.keys(lateState.fields).length === 0 && Object.keys(lateState.headers).length === 0) {
    lateState = formState(slotPage(week, TZ), action);
  }
  const lateMove = post(`${pathA}/reschedule`, { start_at: isoUtc(slotD) }, lateState);
  check(lateMove, {
    "reschedule POST after cancel → 303 /b/:token": (r) => r.status === 303 && locationPath(r) === pathA,
    "reschedule POST after cancel moves nothing": () => normalized(get(pathA).body) === normalized(before.body),
  });

  // Leave the week as found, so the suite can run again.
  if (pathB) post(`${pathB}/cancel`, {}, formState(get(pathB), `${pathB}/cancel`));
}

// Owner sign-in by magic link, admin guard (root §I, V9, V11).
function admin(runId) {
  const jar = new http.CookieJar();
  for (const path of ADMIN_PAGES) {
    const res = get(path, jar);
    check(res, {
      [`GET ${path} without session → redirect /login`]: (r) =>
        isRedirect(r) && locationPath(r) === "/login",
    });
  }

  const loginPage = get("/login", jar);
  check(loginPage, { "GET /login → 200": (r) => r.status === 200 });

  const stranger = `stranger-${runId}@example.com`;
  const since = Date.now();
  // A sign-in link mailed just before (bench/connect-calendar.sh signs in
  // too) is already redeemed: only a link new since this POST counts (B2).
  const seen = magicLinksNow(OWNER, since);
  const fresh = (l) => l !== null && !seen.has(l);
  const forOwner = post("/login", { email: OWNER }, formState(loginPage, "/login"), jar);
  const forStranger = post("/login", { email: stranger }, formState(get("/login", jar), "/login"), jar);
  check(forStranger, {
    "POST /login same status whatever email": (r) => r.status === forOwner.status,
    "POST /login same page whatever email": (r) =>
      isRedirect(r)
        ? locationPath(r) === locationPath(forOwner)
        : normalized(r.body) === normalized(forOwner.body),
  });

  // Any owner mail since `since` may come first (a booking notice sent by a
  // job); take the link from whichever message carries one (bench T5).
  const ownerMail = mailTo(OWNER, since, 20, (m) => fresh(magicLinkPath(m)));
  const link = ownerMail.map(magicLinkPath).find(fresh) || null;
  check(link, { "magic link mailed to owner (Mailpit)": (l) => l !== null });
  check(mailTo(stranger, since, 2), { "no mail for other email": (m) => m.length === 0 });

  if (link === null) return;
  const redeemed = get(link, jar);
  check(redeemed, {
    "GET /login/:token → 303 /admin": (r) => r.status === 303 && locationPath(r) === "/admin",
  });
  for (const path of ADMIN_PAGES) {
    check(get(path, jar), { [`GET ${path} with session → 200`]: (r) => r.status === 200 });
  }
  const reused = get(link, new http.CookieJar());
  check(reused, {
    "magic link single use": (r) => !(isRedirect(r) && locationPath(r) === "/admin"),
  });

  // A forged token on a state-changing admin form → 403 (root V11), with the
  // owner signed in, and nothing changes. The override form (`#override-form`,
  // rails/packs/availability/README.md) is sent with its hidden fields only,
  // no date, so even a build that let it through could store nothing.
  const overrides = get("/admin/overrides", jar);
  const overrideRows = (body) => ((body || "").match(/id="override-\d+"/g) || []).length;
  const forgedAdmin = post(
    "/admin/overrides",
    {},
    forgedToken(formState(overrides, "/admin/overrides")),
    jar,
  );
  check(forgedAdmin, { "admin form POST with forged CSRF token → 403": (r) => r.status === 403 });
  check(get("/admin/overrides", jar), {
    "admin form POST with forged CSRF token stores nothing": (r) =>
      r.status === 200 && overrideRows(r.body) === overrideRows(overrides.body),
  });
  const forgedOut = post("/logout", {}, forgedToken(formState(get("/admin", jar), "/logout")), jar);
  check(forgedOut, { "POST /logout with forged CSRF token → 403": (r) => r.status === 403 });
  check(get("/admin", jar), { "POST /logout with forged CSRF token keeps the session": (r) => r.status === 200 });

  const forgedLogout = post("/logout", {}, { fields: {}, headers: {} }, jar);
  check(forgedLogout, {
    "POST /logout without CSRF token refused (4xx)": (r) => r.status >= 400 && r.status < 500,
  });
  const out = post("/logout", {}, formState(get("/admin", jar), "/logout"), jar);
  check(out, { "POST /logout → 2xx | 3xx": (r) => r.status >= 200 && r.status < 400 });
  check(get("/admin", jar), {
    "GET /admin after logout → redirect /login": (r) => isRedirect(r) && locationPath(r) === "/login",
  });
}

// A thrown error ends the iteration without failing a check, so the suite
// records it as one: a crash is red, never silently green.
export default function () {
  try {
    run();
  } catch (e) {
    console.error(String(e && e.stack ? e.stack : e));
    check(null, { "suite ran without exception": () => false });
  }
}

function run() {
  if (!readiness()) return; // closed port or DB down: one red check, no cascade.
  const runId = `${Date.now()}`;
  const week = contractWeek(Date.now());
  group("event types", index);
  const { page, ids } = group("slot page", () => slots(week));
  group("booking", () => {
    if (check(ids, { "≥ 5 free slots in contract week": (s) => s.length >= 5 })) {
      booking(week, page, ids, runId);
    }
  });
  group("admin", () => admin(runId));
}
