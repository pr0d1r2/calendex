package fiberweb

import (
	"calendex/internal/web"
	"cmp"
	"slices"
	"strings"

	"github.com/gofiber/fiber/v3"
)

// route is one table route at its full Fiber path, with its params.
type route struct {
	method string
	path   string
	params int
	handle web.Handler
}

// routes are the tables' routes as Fiber registers them: chi routes a
// static segment before a parameter wherever both match, Fiber in
// registration order, so routes with fewer parameters go first.
func routes(tables []web.Table) []route {
	var all []route

	for _, table := range tables {
		for _, r := range table.Routes {
			for _, path := range fullPaths(table.Prefix, r.Path) {
				all = append(all, route{
					method: r.Method, path: fiberPath(path), params: strings.Count(path, "{"), handle: r.Handle,
				})
			}
		}
	}

	slices.SortStableFunc(all, func(a, b route) int { return cmp.Compare(a.params, b.params) })

	return all
}

// fullPaths are the paths a table route answers: under a prefix, "/" is
// the prefix itself with and without the slash, as chi's Route mounts a
// sub-router on both.
func fullPaths(prefix, path string) []string {
	if prefix != "" && path == "/" {
		return []string{prefix, prefix + "/"}
	}

	return []string{prefix + path}
}

// fiberPath is a chi pattern in Fiber's syntax: {name} is :name, and
// {name:regexp} a regex constraint anchored at both ends, as chi
// anchors its own.
func fiberPath(pattern string) string {
	var out strings.Builder

	for {
		start := strings.IndexByte(pattern, '{')
		if start < 0 {
			out.WriteString(pattern)

			return out.String()
		}

		end := strings.IndexByte(pattern[start:], '}') + start
		out.WriteString(pattern[:start])

		name, expr, constrained := strings.Cut(pattern[start+1:end], ":")
		out.WriteString(":" + name)

		if constrained {
			out.WriteString("<regex(^" + expr + "$)>")
		}

		pattern = pattern[end+1:]
	}
}

// mount registers the tables on app: each Override prefix's method
// reader first, then every route.
func mount(app *fiber.App, tables []web.Table) {
	for _, table := range tables {
		if table.Override {
			app.Use(table.Prefix, override)
		}
	}

	for _, r := range routes(tables) {
		app.Add([]string{r.method}, r.path, handle(r.handle))
	}
}

// override routes a POST under its prefix as the method its `_method`
// field names (web.OverrideMethod, availability:V3); Fiber places the
// request in that method's routes from here on.
func override(c fiber.Ctx) error {
	var req web.Request = newRequest(c)
	if method, ok := web.OverrideMethod(req); ok {
		c.Method(method)
	}

	return c.Next() //nolint:wrapcheck // the route's own error, for Fiber's error handler.
}

// gate runs g before routing (auth:V3): its refusal answers instead of
// any route, and the session cookie it hands back goes out with whatever
// the response is, a router 404 or 405 included.
func gate(g web.Gate) fiber.Handler {
	return func(c fiber.Ctx) error {
		pass := g(newRequest(c))
		c.SetContext(pass.Context)

		var err error
		if pass.Refusal != nil {
			err = write(c, *pass.Refusal)
		} else {
			err = c.Next()
		}

		if cookie := pass.Cookie(); cookie != "" {
			c.Response().Header.Add(fiber.HeaderSetCookie, cookie)
		}

		return err //nolint:wrapcheck // the route's own error, for Fiber's error handler.
	}
}
