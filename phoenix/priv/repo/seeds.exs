# The seed the HTTP contract suite assumes (bench/contract/README.md, root
# V1; booking README Seed): event type intro-30, 30 minutes, no buffers, no
# notice, 60 days ahead, and weekly hours Monday to Friday 09:00-17:00 in the
# owner's zone (CALENDEX_TIME_ZONE=Europe/Warsaw). Idempotent: run it again
# and nothing changes; other rows are left alone. Never in test: no test
# alias runs it, and the test databases hold only what each test builds.
#
#     mix run priv/repo/seeds.exs
alias Calendex.Availability.AvailabilityRule
alias Calendex.Availability.EventType
alias Calendex.Repo

if is_nil(Repo.get_by(EventType, slug: "intro-30")) do
  Repo.insert!(%EventType{slug: "intro-30", name: "Intro call", duration_min: 30})
end

for weekday <- 1..5,
    is_nil(
      Repo.get_by(AvailabilityRule,
        weekday: weekday,
        start_time: ~T[09:00:00],
        end_time: ~T[17:00:00]
      )
    ) do
  Repo.insert!(%AvailabilityRule{
    weekday: weekday,
    start_time: ~T[09:00:00],
    end_time: ~T[17:00:00]
  })
end
