# Vendored static files

Served by the app itself at `/static/` (go C3), never from a CDN. Only the
`*.js` files here are embedded; this note is not served.

| file | upstream | sha256 of the upstream bytes |
|---|---|---|
| `htmx.min.js` | htmx 2.0.4, `https://unpkg.com/htmx.org@2.0.4/dist/htmx.min.js` | `e209dda5c8235479f3166defc7750e1dbcd5a5c1808b7792fc2e6733768fb447` |

The committed file is those bytes plus one final newline, which the
repository's hygiene checks require. To verify, drop the last byte and
hash the rest.
