// Package auth is the auth node (go/internal C1): magic-link sign-in, the
// owner session, CSRF, /login, /logout and the admin guard. Its law is the
// SPEC.md beside this file, its readings rails/packs/auth/README.md, and
// the choices the Go build made where neither said are in README.md.
//
// cmd/calendex builds it with New, registers its worker with AddWorkers,
// and mounts Middleware on every route and Routes beside the other nodes'.
// Other nodes read the session with Owner, CSRFToken, Flash and Value,
// render CSRFInput in every state-changing form and LogoutForm on every
// admin page; /admin and /admin/* are guarded without their help.
// calendar and booking derive their keys from the secret with DeriveKey.
package auth
