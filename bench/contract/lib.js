// Helpers for the HTTP contract suite (bench:T1, root V1). No build branch
// (bench:C1): every helper reads only what root §I makes common to all builds.
import http from "k6/http";
import { parseHTML } from "k6/html";
import { sleep } from "k6";

export const TARGET = (__ENV.TARGET || "http://localhost:3101").replace(/\/+$/, "");
export const MAILPIT = (__ENV.MAILPIT || "http://localhost:8025").replace(/\/+$/, "");

const HOUR = 3600 * 1000;
const DAY = 24 * HOUR;

// Europe/Warsaw offset in hours at a UTC instant: CEST (+2) from the last
// Sunday of March 01:00 UTC to the last Sunday of October 01:00 UTC, else
// CET (+1). k6 has no Intl time zone data, so the EU rule is spelled out.
function lastSundayUtc(year, month) {
  const d = new Date(Date.UTC(year, month + 1, 0, 1));
  d.setUTCDate(d.getUTCDate() - d.getUTCDay());
  return d.getTime();
}

export function warsawOffset(ms) {
  const y = new Date(ms).getUTCFullYear();
  return ms >= lastSundayUtc(y, 2) && ms < lastSundayUtc(y, 9) ? 2 : 1;
}

// Local wall clock in Warsaw as a Date whose UTC fields read local time.
export function warsawLocal(ms) {
  return new Date(ms + warsawOffset(ms) * HOUR);
}

// UTC ms of 00:00 Warsaw on the given local date (YYYY-MM-DD).
export function warsawMidnight(isoDate) {
  const guess = Date.parse(`${isoDate}T00:00:00Z`);
  return guess - warsawOffset(guess - HOUR) * HOUR;
}

// The Monday of the week after next, as YYYY-MM-DD: 8 to 14 days ahead,
// past any minimum notice and inside the seed's booking horizon.
export function contractWeek(nowMs) {
  const local = warsawLocal(nowMs);
  const dow = (local.getUTCDay() + 6) % 7; // Monday = 0
  const monday = new Date(local.getTime() - dow * DAY + 14 * DAY);
  return monday.toISOString().slice(0, 10);
}

export function addDays(isoDate, n) {
  return new Date(Date.parse(`${isoDate}T12:00:00Z`) + n * DAY).toISOString().slice(0, 10);
}

// Every `<button id="slot-<unix>">` on a page, as unix seconds.
export function slotIds(body) {
  const ids = [];
  const re = /<button[^>]*\bid="slot-(\d+)"/g;
  let m = re.exec(body || "");
  while (m !== null) {
    ids.push(Number(m[1]));
    m = re.exec(body);
  }
  return ids;
}

// A slot belongs to the seed: Mon–Fri, 09:00 ≤ start, start + 30 min ≤ 17:00
// Warsaw, on the 30-minute grid aligned to 09:00 (root V3).
export function inSeedAvailability(unix) {
  const local = warsawLocal(unix * 1000);
  const dow = local.getUTCDay();
  const minutes = local.getUTCHours() * 60 + local.getUTCMinutes();
  return (
    dow >= 1 &&
    dow <= 5 &&
    local.getUTCSeconds() === 0 &&
    minutes >= 540 &&
    minutes + 30 <= 1020 &&
    (minutes - 540) % 30 === 0
  );
}

export function isoUtc(unix) {
  return new Date(unix * 1000).toISOString().replace(".000Z", "Z");
}

// Location path without scheme and host, so absolute and relative
// redirects compare equal.
export function locationPath(res) {
  const loc = (res && res.headers && res.headers.Location) || "";
  return loc.replace(/^https?:\/\/[^/]+/, "");
}

export function isRedirect(res) {
  return res.status === 302 || res.status === 303;
}

// What a browser would send back with a form: every hidden input of the
// form posting to `action` (else of the first POST form), plus the page's
// `<meta name="csrf-token">` as `X-CSRF-Token`. Root §I names no token
// field, so the suite replays whatever the build put in the page.
export function formState(res, action) {
  const fields = {};
  const headers = {};
  if (!res || !res.body) return { fields, headers };
  const doc = parseHTML(res.body);
  const forms = doc.find("form").toArray();
  let form =
    forms.find((el) => (el.attr("action") || "").replace(/^https?:\/\/[^/]+/, "") === action) || null;
  if (form === null) {
    form = forms.find((el) => (el.attr("method") || "").toLowerCase() === "post") || null;
  }
  if (form !== null) {
    for (const el of form.find('input[type="hidden"]').toArray()) {
      const name = el.attr("name");
      if (name) fields[name] = el.attr("value") || "";
    }
  }
  const meta = doc.find('meta[name="csrf-token"]').attr("content");
  if (meta) headers["X-CSRF-Token"] = meta;
  return { fields, headers };
}

// The same form state with a forged token (root V11): every hidden field
// whose name says token (csrf, authenticity, token) and the
// `X-CSRF-Token` header replaced, so neither of the two ways a build may
// read it carries the real one. Other hidden fields stay as sent.
export function forgedToken(state) {
  const fields = {};
  for (const [name, value] of Object.entries(state.fields)) {
    fields[name] = /csrf|authenticity|token/i.test(name) ? "forged-token" : value;
  }
  return { fields, headers: Object.assign({}, state.headers, { "X-CSRF-Token": "forged-token" }) };
}

// Page body with per-response secrets blanked: hidden input values and the
// CSRF meta tag differ on every response by design.
export function normalized(body) {
  return (body || "")
    .replace(/(<input[^>]*type="hidden"[^>]*value=")[^"]*"/g, '$1"')
    .replace(/(<meta[^>]*name="csrf-token"[^>]*content=")[^"]*"/g, '$1"');
}

export function post(path, fields, state, jar) {
  const params = {
    redirects: 0,
    headers: Object.assign({ "Content-Type": "application/x-www-form-urlencoded" }, state.headers),
  };
  if (jar) params.jar = jar;
  return http.post(`${TARGET}${path}`, Object.assign({}, state.fields, fields), params);
}

export function get(path, jar) {
  const params = { redirects: 0 };
  if (jar) params.jar = jar;
  return http.get(`${TARGET}${path}`, params);
}

// Mailpit HTTP API: messages to `address` created at or after `sinceMs`,
// polled for up to `seconds`. Returns full messages (Text, HTML). With
// `wanted`, a poll counts only once some message satisfies it, so a
// notice sent by a job just before cannot end the wait early (bench T5).
export function mailTo(address, sinceMs, seconds, wanted) {
  const want = address.toLowerCase();
  for (let i = 0; i <= seconds * 2; i++) {
    const list = http.get(`${MAILPIT}/api/v1/messages?limit=100`, { tags: { name: "mailpit" } });
    if (list.status === 200) {
      const hits = (list.json("messages") || []).filter(
        (m) =>
          Date.parse(m.Created) >= sinceMs - 1000 &&
          (m.To || []).some((t) => (t.Address || "").toLowerCase() === want),
      );
      if (hits.length > 0) {
        const full = hits.map((m) => http.get(`${MAILPIT}/api/v1/message/${m.ID}`).json());
        if (!wanted || full.some(wanted)) return full;
      }
    }
    if (i < seconds * 2) sleep(0.5);
  }
  return [];
}

// The `/login/<token>` links in mail to `address` from `sinceMs` on, as
// Mailpit holds them now, without waiting. Taken before a POST /login so
// the link it mails can be told from one sent just before (bench B2: the
// calendar connect's own sign-in a second earlier, already redeemed).
export function magicLinksNow(address, sinceMs) {
  return new Set(
    mailTo(address, sinceMs, 0)
      .map(magicLinkPath)
      .filter((l) => l !== null),
  );
}

// First `/login/<token>` link in a message, as a path.
export function magicLinkPath(message) {
  const text = `${message.Text || ""}\n${message.HTML || ""}`;
  const m = text.match(/\/login\/([A-Za-z0-9_\-.~%]+)/);
  return m ? `/login/${m[1]}` : null;
}
