# rails

Detail moved out of `SPEC.md` to keep it under its token ceiling.

## Gate rows (C5)

The paradigm `docs/RUBY.md` rows: rubocop (all cops and plugins), reek,
flog, flay, brakeman, bundler-audit, licence allow-list, erb_lint, schema
from empty equals `db/schema.rb`, database_consistency, packwerk validate
and check, SimpleCov at 100% lines, branches and methods, mirror specs both
ways, query budget and N+1 (`strict_loading` by default), production
eager-load.

Beyond them, `rspec-integration` (T4): `packs/*/integration` specs run
against a fake Google that `spec/integration_helper.rb` builds from
`fixtures/` and starts on a free port, over real HTTP. They run with
`BUNDLE_WITHOUT=test`, so WebMock is never loaded and cannot load
`net/http` for the app (calendar B1). Run them alone with
`BUNDLE_WITHOUT=test bundle exec rspec -O .rspec-integration packs/*/integration`.

## View coverage (V2, T3, B4)

`cover_views` in `spec/spec_helper.rb` turns on Ruby's eval coverage.
ActionView compiles each template with `module_eval(source, path, offset)`,
so the hits land on the `.erb` file. SimpleCov compiles the templates nobody
rendered at exit, so they report at 0%, and the merge of the
`parallel_rspec` workers adds up the hits per line.

Ruby keys eval coverage by path. A second compile of the same path in one
process resets that file's entry, so the report keeps only the hits since
the last compile. B4 was this:

- rspec-rails runs controller specs without `render_views` on an empty
  stand-in template. It builds a new `Template` with the source `""` and the
  real path for every lookup, so every stubbed render compiles again.
- With the random order, the view spec of `calendar/connections/show` could
  render the page first and a stubbed `POST /admin/calendar/disconnect`
  example compile `""` over it afterwards. That worker then held a 2-line
  entry, and the other worker held the full template at 0%. The merge gave
  2 of 12 lines, 16.67%, in about 1 run in 3. Run on its own, the same
  order reported 100% of 2 lines instead, which looked right but wasn't.
- A layout without strict locals has one `Template` for each set of local
  names a render passes, so it compiled again too.

The fix:

- `config.render_views` in `spec/rails_helper.rb`, so controller specs
  render the real templates and measure them too.
- `<%# locals: (**) -%>` on the layout. With strict locals Rails keeps one
  `Template` per file.
- `spec/support/template_compiles.rb` raises on the second compile of an app
  template in one process. The example that recompiles fails whatever the
  order or the split, instead of coverage drifting.

To reproduce on the old code, run
`bundle exec rspec --seed 1 packs/calendar/spec/controllers/calendar/connections_controller_spec.rb packs/calendar/spec/views/calendar/connections/show.html.erb_spec.rb`:
`coverage/.resultset.json` then holds a 2-entry line array for
`show.html.erb`. Seed 2 puts the stub first and keeps the full array.

`cover` names templates by a pattern, not a glob. SimpleCov would try to
simulate templates a glob matched, and it warns that it can't.
