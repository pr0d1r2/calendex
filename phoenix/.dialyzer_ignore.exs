# Accepted Dialyzer warnings, each with its reason.
[
  # A router with no route yet: Phoenix's generated match clause can never
  # match. Goes with the first route (GET /up).
  {"deps/phoenix/lib/phoenix/router.ex", :pattern_match}
]
