# web: one core, two web stacks

The Go build serves the same nodes on two web stacks (root C1 `go` and
`go-fiber`, owner 2026-11-22; go C3, C6, C7):

| stack | binary | port | engine | router |
|---|---|---|---|---|
| `go` | `cmd/calendex` | 3103 | net/http | chi v5 |
| `go-fiber` | `cmd/calendex-fiber` | 3104 | fasthttp | Fiber v3 |

Everything below HTTP is shared: `internal/app` wires the same nodes,
sqlc queries, River jobs, templ views and mail for both. No node imports
chi or Fiber; `.go-arch-lint.yml` refuses it (only `web` may use chi,
only `fiberweb` Fiber).

## The transport-neutral layer (this package)

- `Request`: the reads a handler makes, each with its net/http
  namesake's meaning: `Param`, `Query` (first value), `FormValue` (body
  before query), `PostFormValue`, `PostForm`, `Header`, `Cookie`,
  `Method`, `Path`, `Host`, `Context`.
- `Reply`: `Page` (templ, rendered in full first; a failed render is a
  500 with the node's text), `Error` (= `http.Error`), `NotFound`,
  `Redirect` (= `http.Redirect`: HTML type for GET and HEAD, link body
  for GET), `Text`. `Resolve` turns one into status, headers and bytes;
  both stacks copy that onto the wire, so they answer the same bytes.
- `Table`: a node's routes, paths in chi's pattern syntax. `Prefix`
  mounts them as a chi sub-router (its `/` is the prefix with and without
  the slash); `Override` reads Rack's `_method` field first
  (`OverrideMethod`, availability V3).
- `Gate` / `Pass`: what runs before routing on every request. auth's
  `Gate` loads the session, refuses a cross-origin state change (net/http's
  `CrossOriginProtection`, fed a probe request), checks the CSRF token and
  guards `/admin`; the pass carries the context to route with, the
  refusal, and the Set-Cookie to send with whatever the response is.

`NetRequest`, `Serve`, `Write` and `NewRouter` are the chi side;
`fiberweb` is the Fiber side.

## What moved out of the chi handlers (wave-19)

Every handler in auth, availability, booking and calendar became a
`web.Handler` (Request → Reply); `Routes()` became a `web.Table`. The
pieces that wrote to `http.ResponseWriter` (`render`, `failed`,
`problem`, `back`, `http.Error`, `http.NotFound`, `http.Redirect`) now
return replies; `scoped` and `readRequest` read `PostForm()`. auth's
session, CSRF and admin guard became `Gate`; chi's `Middleware` is that
gate plus the cookie writer. `RequireOwner` (net/http) became
`OwnerOnly` (neutral) for the OAuth callback. `methodOverride` moved
here from availability. `cmd/calendex`'s wiring and run loop moved to
`internal/app`. The chi tests stayed green through it, and the chi
build answers as before.

## Fiber settings (go C6, root C8)

`fiberweb.Config()` keeps Fiber's production defaults (Concurrency
262144, 4 MiB body limit, `Immutable` off) except where chi routes or
answers otherwise:

| setting | why |
|---|---|
| `StrictRouting`, `CaseSensitive` | chi tells `/login/` and `/Intro-30` from `/login` and `/intro-30` |
| `DisableHeadAutoRegister` | chi answers HEAD on a GET route with 405 |
| `DisableDefaultContentType` | an empty 405 carries no type under chi |
| `DisableFlashMessages` | no Fiber flash cookie; the session holds the flash |
| `ReadTimeout`, `WriteTimeout`, `IdleTimeout`, `BodyLimit` | `web.ReadTimeout` 5 s, `WriteTimeout` 30 s, `IdleTimeout` 60 s, `BodyLimit` 4 MiB (Fiber's default), the same numbers chi's `http.Server` takes |
| `ErrorHandler` | net/http's 404 text, an empty 405 with `Allow`, else the status text |

Prefork is off: one process, `GOMAXPROCS` = cores, one pgx pool of
`GOMAXPROCS` connections and one River client, as the chi build. Prefork
would start one child per core, each with its own pool and River client,
which breaks the root C8 pool rule and runs every job queue N times; and
on macOS `SO_REUSEPORT` does not spread connections across the children.

Fiber routes in registration order where chi prefers a static segment,
so `fiberweb` registers routes with fewer parameters first; a
`{name:regexp}` becomes a `regex()` constraint anchored at both ends, as
chi anchors its own.

## Parity (go V5)

`cmd/calendex-fiber`'s `TestChiAndFiberAnswerEveryStepAlike` plays one
script of 83 requests (every root §I route, the refusals around them,
the owner's admin pages, `_method` overrides, the OAuth connect and
state check, the static file, 404 and 405) against chi and against Fiber
over the same nodes and database state (since wave 28 also `/static/`
and a POST to a static file), and wants the same status,
Location, Content-Type, Set-Cookie shape and body at every step, CSRF
and booking tokens and the OAuth state masked. `bench/contract` is run
against both (`bench/run-contract.sh go-fiber`).

## Known differences

Edges no test or contract step reaches, kept as they are:

- A panicking handler: net/http drops the connection, Fiber's `recover`
  middleware answers 500 (without it fasthttp would end the process).
- A client that disconnects: net/http cancels the request's context;
  fasthttp's is never cancelled, so the handler runs to its end.
- Malformed query strings and bodies: fasthttp's parser and net/http's
  disagree on bad escapes and `;`.
- `/static/`: since wave 28 both stacks serve `web.Asset`, GET only:
  the embedded file typed by extension, else 404; no ranges, no listing
  (chi's file server listed the directory).
- Request limits: chi's `http.Server` has `ReadHeaderTimeout` and
  `ReadTimeout` 5 s, `WriteTimeout` 30 s, `IdleTimeout` 60 s, and the
  router's first middleware refuses a `Content-Length` over 4 MiB with
  Fiber's 413 text and cuts a chunked body there (`http.MaxBytesReader`),
  before the gate parses a form. Fiber's `WriteTimeout` bounds writing
  the response only; net/http's also the handler. A chunked body over
  the limit: Fiber answers 413, chi lets the handler read it as a cut
  form (a CSRF 403 on a state change).
- Fiber normalizes `.` and `..` path segments before routing; chi does
  not.
- Strings a Fiber handler reads are copies, since fasthttp reuses its
  buffers once the handler returns.
  `TestReadsKeptPastARequestSurviveTheNextOnItsConnection` keeps request
  A's reads, sends B on the same connection and wants A's unchanged; an
  uncopied `Path()` fails it.
