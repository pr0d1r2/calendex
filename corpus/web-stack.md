# Web stack

All four builds serve the same paths, form field names and element ids (root §I, root V1). Every page is rendered on the server (root C1), and all state-changing forms are CSRF-checked behind an owner session for `/admin/*` (root V11). Only Phoenix opens a socket, the LiveView on the slot page (root §I ws, phoenix C3). The two Go builds share every handler and template and differ only in the HTTP engine: chi on net/http against Fiber v3 on fasthttp (root C1, go C7).

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| route table | `rails/config/routes.rb` draws each pack's `config/routes/<pack>.rb`, e.g. `rails/packs/booking/config/routes/booking.rb` | `CalendexWeb.Router` (`phoenix/lib/calendex_web/router.ex`): scopes with `pipe_through :browser` | each node's `Routes()` returns a `web.Table` (`go/internal/web/table.go`), mounted by `web.NewRouter` and `mount` (`go/internal/web/router.go`, `nethttp.go`) | same tables, mounted by `mount`, `routes` and `fiberPath` in `go/internal/web/fiberweb/mount.go` |
| `/:slug` route | `constraints: { slug: }` with `/[a-z0-9-]+/`, drawn after the static paths | `get "/:slug"` drawn last in the router | `slugPattern` = `{slug:[a-z0-9-]+}` (`go/internal/booking/routes.go`); chi's tree prefers static segments | `fiberPath` turns it into a `regex()` constraint; `routes` registers routes with fewer parameters first |
| handler | controller action, e.g. `Booking::EventTypesController#show` | controller function, e.g. `Calendex.Booking.Web.EventTypeController.show/2` | `web.Handler` = `func(Request) Reply`, e.g. `(*site).show` in `go/internal/booking/booker.go` | same as go; `fiberweb.handle` adapts it |
| reading the request | `params`, `session` | `conn`, params map, `get_session/1` | `web.Request` interface (`go/internal/web/exchange.go`), `NetRequest` in `go/internal/web/nethttp.go` | `request` in `go/internal/web/fiberweb/request.go`, every string copied |
| answering | `render`, `redirect_to`, `head` | `render/3`, `redirect/2`, `live_render/3` | `web.Reply` (`Page`, `Error`, `Redirect`, `Text`), `Reply.Resolve`, written by `web.Write` | same `Reply.Resolve`, written by `fiberweb.write` |
| templates | ERB with strict locals, e.g. `rails/packs/booking/app/views/booking/event_types/show.html.erb`; layout `rails/app/views/layouts/application.html.erb` | HEEx `~H` inside modules, e.g. `Calendex.Booking.Web.EventTypeHTML.index/1`; layout `CalendexWeb.Layouts.root/1` | templ components, e.g. `slotPage` in `go/internal/booking/pages.templ`; layout `web.Layout` in `go/internal/web/layout.templ` | same as go |
| browser JS | Turbo Drive and Stimulus via importmap (`rails/config/importmap.rb`, `rails/app/javascript/application.js`); no frames or streams; `data: { turbo: false }` on the OAuth connect link | Phoenix and LiveView clients served from their packages (`Plug.Static` at `/vendor` in `CalendexWeb.Endpoint`), `phoenix/priv/static/assets/app.js` connects the `LiveSocket` | htmx vendored at `go/internal/web/static/htmx.min.js`, loaded by `web.Layout`; no `hx-` attribute is used yet | same as go; served by `fiberweb.asset` |
| slot page | plain form `#booking-form` | LiveView `Calendex.Booking.Web.SlotLive`, `live_render` from the controller, `phx-submit` plus `phx-trigger-action` | plain form, templ | same as go |
| session | Rails encrypted cookie store; `Auth.owner?(session)` in `rails/packs/auth/app/public/auth.rb` | `Plug.Session` cookie store, signed (`@session_options` in `CalendexWeb.Endpoint`) | own HMAC-SHA256 signed cookie `_calendex_session`, `codec` in `go/internal/auth/session.go` | same as go |
| CSRF | `protect_from_forgery` default of `ActionController::Base`, `csrf_meta_tags` | `plug :protect_from_forgery` in the `:browser` pipeline, `get_csrf_token()` in the root layout | `(*Auth).Gate` and `refuse` in `go/internal/auth/middleware.go`: net/http `CrossOriginProtection` plus token compare; `web.WithCSRFToken` for the layout | same `Gate`, via `fiberweb.gate` |
| admin guard | `Auth::AdminController` `before_action :require_owner` | `Calendex.Auth.RequireOwner` plug, and `on_mount` for LiveViews | in `Gate` via `guarded(path)`; `auth.OwnerOnly` wraps other owner-only routes | same as go |
| middleware order | Rails' Rack stack (includes `Rack::MethodOverride`), router, controller callbacks | Endpoint plugs: `Plug.Static`, `Plug.RequestId`, `Plug.Telemetry`, `Plug.Parsers`, `Plug.MethodOverride`, `Plug.Head`, `Plug.Session`, router, then the `:browser` pipeline | `router.Use(deps.Middleware...)` with `(*Auth).Middleware` on the whole router, then tables; `methodOverride` inside an `Override` sub-router | `recoverer.New()`, `gate`, `/up` and `/static/*`, `override` per prefix, then routes (`fiberweb.New`) |
| `/up` | `HealthController#show` | `CalendexWeb.UpController`, outside the `:browser` pipeline | `web.Up`, behind the gate | same `web.Up`, behind the gate |
| server | Puma, 10 workers × 3 threads | Bandit (`adapter: Bandit.PhoenixAdapter`), `MIX_ENV=prod` release | `http.Server` in `stack`, `go/cmd/calendex/main.go` | `fiberweb.Server` over fasthttp, prefork off (`go/cmd/calendex-fiber/main.go`) |
| parity test | n/a | n/a | `TestChiAndFiberAnswerEveryStepAlike` in `go/cmd/calendex-fiber/main_test.go` replays 83 requests on both stacks | same test |

## Rails → Phoenix

- `before_action` and Rack middleware become plugs. A pipeline is a named list of plugs that a scope pipes through. `phoenix/lib/calendex_web/router.ex`:

  ```elixir
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {CalendexWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, %{"content-security-policy" => "default-src 'self'"}
  end
  ```

- A view template becomes a function component in the same module, so the compiler checks it and coverage reaches it. There is no separate `.erb` file:

  ```elixir
  def index(assigns) do
    ~H"""
    <main>
      <h1>Book a meeting</h1>
      <p :if={@offerings == []} id="no-event-types">Nothing to book right now.</p>
  ```

- A LiveView can be rendered from an ordinary controller. That keeps the 404 problem page a normal HTTP status (a LiveView mount has none). `phoenix/lib/booking/web/event_type_controller.ex`:

  ```elixir
  _offering ->
    session = %{"slug" => slug, "week" => params["week"], "tz" => params["tz"]}
    live_render(conn, SlotLive, session: session)
  ```

- **LiveView join.** `mount/3` runs twice: once for the plain HTTP render, then again when the browser's `LiveSocket` joins over `/live`. Whatever `mount` computes, it computes twice, including the free/busy call to the fake Google:

  ```elixir
  def mount(_params, %{"slug" => slug} = session, socket) do
    case Availability.event_type(slug) do
      nil -> {:ok, redirect(socket, to: "/" <> slug)}
      offering -> {:ok, assign_page(socket, offering, session)}
    end
  end
  ```

- To keep the booking POST identical to the other builds (root V1), the slot button submits to the LiveView, which then makes the browser post the real form over HTTP:

  ```heex
  <.form
    for={%{}}
    action={"/#{@offering.slug}/bookings"}
    id="booking-form"
    phx-submit="book"
    phx-trigger-action={@trigger}
  >
  ```

- The admin `before_action` becomes a plug for controllers and an `on_mount` hook for LiveViews (`Calendex.Auth.RequireOwner`):

  ```elixir
  def on_mount(:default, _params, session, socket) do
    case Auth.owner?(session) do
      true -> {:cont, socket}
      false -> {:halt, LiveView.redirect(socket, to: @login, status: 303)}
    end
  end
  ```

## Rails → Go

- `routes.rb` becomes data. Each node returns a table of method, path and handler, and the web stack decides how to mount it. `go/internal/booking/routes.go`:

  ```go
  return web.Table{Routes: []web.Route{
      {Method: http.MethodGet, Path: "/", Handle: s.index},
      {Method: http.MethodGet, Path: "/admin", Handle: s.admin},
      {Method: http.MethodGet, Path: "/b/{token}", Handle: s.confirmation},
      {Method: http.MethodPost, Path: "/b/{token}/cancel", Handle: s.cancel},
  ```

- A controller action becomes a plain function from a request to a reply value. It never touches the response writer, which is what lets two HTTP engines share it. `go/internal/web/exchange.go`:

  ```go
  // Handler answers one request; the web stack writes its Reply.
  type Handler func(Request) Reply
  ```

- `render` becomes a templ component rendered in full into a buffer first, so a failing template is a clean 500 rather than half a page (`Reply.Resolve`):

  ```go
  case pageKind:
      var body bytes.Buffer

      err := r.page.Render(ctx, &body)
      if err != nil {
          return Error(http.StatusInternalServerError, r.failText).Resolve(ctx, method)
      }
  ```

- ERB's `<%= csrf_meta_tags %>` becomes templ control flow that reads the request context:

  ```templ
  if token := CSRFToken(ctx); token != "" {
      <meta name="csrf-token" content={ token }/>
  }
  ```

- `protect_from_forgery` and `before_action :require_owner` become one `Gate` that runs before routing on every request. `go/internal/auth/middleware.go`:

  ```go
  sent := req.Header(CSRFHeader)
  if sent == "" {
      sent = req.PostFormValue(CSRFField)
  }

  if subtle.ConstantTimeCompare([]byte(sent), []byte(s.CSRF)) != 1 {
      return web.Error(http.StatusForbidden, "invalid CSRF token"), true
  }
  ```

- Rails gives you `Rack::MethodOverride` for free. In chi you write it, and you find out that a mounted sub-router routes by the method its parent matched (`methodOverride` in `go/internal/web/nethttp.go`):

  ```go
  r.Method = method
  // chi routes a mounted router by the method its parent matched,
  // not r.Method, so both must change.
  if rctx := chi.RouteContext(r.Context()); rctx != nil {
      rctx.RouteMethod = method
  }
  ```

## Rails → go-fiber

- **Transport-neutral handlers.** Fiber mounts the very same `web.Handler` values. The adapter is one line:

  ```go
  func handle(h web.Handler) fiber.Handler {
      return func(c fiber.Ctx) error { return write(c, h(newRequest(c))) }
  }
  ```

- **The ctx reuse hazard.** fasthttp pools its request context and reuses its byte buffers once the handler returns. A string read from it and kept, for example by a goroutine or a cache, can silently change under you. Rails and net/http never do this. `fiberweb` copies every string it hands to a handler, by hand:

  ```go
  // request is a Fiber request read as a web.Request, straight off the
  // pooled fasthttp context (go C3: no net/http adaptor). Every string it
  // hands out is a copy, so nothing a handler keeps points into a buffer
  // fasthttp reuses for the next request.
  ```

  ```go
  func (r *request) Param(name string) string { return strings.Clone(r.c.Params(name)) }
  ```

- **Routing order.** chi prefers a static segment wherever a parameter also matches. Fiber matches in registration order, so the adapter sorts routes by parameter count:

  ```go
  slices.SortStableFunc(all, func(a, b route) int { return cmp.Compare(a.params, b.params) })
  ```

- **Matching chi's answers.** Several Fiber defaults would answer differently from chi, so `fiberweb.Config` switches them off:

  ```go
  return fiber.Config{
      StrictRouting:             true,
      CaseSensitive:             true,
      DisableHeadAutoRegister:   true,
      DisableDefaultContentType: true,
      DisableFlashMessages:      true,
      ReadTimeout:               readTimeout,
      ErrorHandler:              errorHandler,
  }
  ```

- **Prefork off.** One process keeps one pgx pool and one River client (root C8). Prefork would multiply both and run every job queue once per child (`go/internal/web/README.md`, go C6). The binary's doc comment says so: "One process, no prefork".

## What differs and why

- **Three ways to render on the server.** Rails sends full pages and lets Turbo Drive swap the `<body>`. Phoenix renders HTTP HTML, then keeps a stateful LiveView process per open slot page. Go renders templ to bytes and stops there. The interactivity layer is thinner than the stack names suggest: Rails uses no Turbo frames or streams, Go loads htmx but no template uses an `hx-` attribute, and Phoenix uses LiveView on one page only, to stay byte-compatible with the shared contract (root V1, phoenix C3).
- **The LiveView join cost a second free/busy call.** The connected mount repeated the HTTP mount, so a real Phoenix booker triggered two fake Google calls where Rails and Go trigger one (`bench/results/2026-11-22/verdict.md`, caveats). Since wave 28 the controller computes the week once and passes it, packed, in the LiveView session (`Calendex.Booking.Week.packed/3`); the socket mount reuses it for at most 10 s, so a later reconnect asks Google again (root C4). The join itself has a p95 of 59 ms at 50 ms fake latency and 8 ms at 0 ms (`bench/results/2026-11-29/summary.md`). It was 268 ms on 2026-11-22, before the fix for Phoenix calendar B1: an `httpc` default profile queued up to 5 calls per busy keep-alive connection. Go had the mirror bug (Go calendar B1): the default transport keeps 2 idle connections per host, so the build dialled per call and ran out of ports in TIME_WAIT. Both were HTTP client bugs that the server-side benchmark exposed.
- **CSRF refusals differ in status.** The Rails comment in `Auth::AdminController` says a bad token is refused with 422. Phoenix's `Plug.CSRFProtection` answers 403, and Go's `Gate` answers 403. The contract suite does not compare refusal statuses, so this stays a known difference.
- **Who owns the middleware.** Rails and Phoenix put CSRF, sessions and method override in the framework's stack. Go implements them as one `Gate` function in the auth node so that both engines run identical code. The price is owning the session format (`codec`) and the CSRF check yourself.
- **Boundaries around the router.** Phoenix's router has to name every node's controllers, so Boundary refused it inside the web shell (phoenix auth B1). It became its own top-level boundary with only inbound references unchecked. Go avoids this because nodes return tables and only `internal/app` names nodes. go-arch-lint refuses chi outside `web` and Fiber outside `fiberweb` (`bench/parity.md`).
- **chi vs Fiber: known edge differences.** These are recorded in `go/internal/web/README.md` and no test reaches them. A panicking handler drops the connection under net/http but gets a 500 from Fiber's `recover`. A client disconnect cancels net/http's context but not fasthttp's. The two parsers disagree on malformed queries and bodies. Fiber normalises `.` and `..` before routing.
- **Fiber's ctx hazard has no linter.** `bench/parity.md` records it as go-fiber's one extra tooling gap (15 against go's 14). The candidate tool is a new `golang.org/x/tools/go/analysis` pass that flags a `fiber.Ctx`, or a string or slice read from it, escaping the handler.
- **The bench outcome, chi vs Fiber (`bench/results/2026-11-29/verdict.md`).** The two Go stacks have the same latency within noise in every scenario: slot page p95 at 50/s is 55.4 ms on both at 50 ms fake latency, booking POST p95 is 58.6 against 58.7 ms, and both reach the same 6400/s peak. The one consistent engine difference is server CPU: fasthttp serves the same pages with 9–11 % less CPU at 3200/s and 6400/s, at both latencies, and the ranges do not overlap. That saving does not raise the peak on this machine, where k6 shares the cores. Fiber holds 10–20 MiB more memory. The HTTP engine changes no root C17 outcome, and its only measured advantage is CPU.

## Exercises

1. **Use the htmx that Go already ships.** Give the `#previous-week` and `#next-week` links in `days` (`go/internal/booking/pages.templ`) `hx-get`, `hx-select="main"`, `hx-target="main"` and `hx-push-url="true"`, then run `templ generate`. Proof: a new assertion in `go/internal/booking/pages_templ_test.go` for the attributes, and `TestChiAndFiberAnswerEveryStepAlike` in `go/cmd/calendex-fiber/main_test.go` staying green (both stacks get it for free). `bench/contract` must still pass, since the hrefs stay.
2. **Feel the Fiber ctx hazard.** Remove `strings.Clone` from `(*request).Param` in `go/internal/web/fiberweb/request.go`. Then add a test to `go/internal/web/fiberweb/request_test.go` whose handler keeps `Param("slug")` in a variable after it returns, sends a second request with another slug through `app.Test`, and asserts that the kept value is unchanged. Watch it fail, then restore the clone and watch it pass.
3. **Make the Phoenix LiveView join cheap.** Done in wave 28 through the LiveView session (`Week.packed/3`, `Week.reused/4`). Try the alternatives: in `phoenix/lib/booking/web/slot_live.ex`, avoid the second free/busy fetch on the connected mount, either by branching on `connected?/1` or by loading the week with `assign_async/3`, and compare. Proof: a test in `phoenix/test/booking/web/slot_live_test.exs` that starts the Bypass fake with `Calendex.Calendar.Google.open/0` (`phoenix/test/support/google.ex`), connects a calendar, counts free/busy requests during one `live/2` mount and expects 1. The test "connects over the socket and shows the week (phoenix C3)" must stay green.
