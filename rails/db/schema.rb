# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_25_210458) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "availability_rules", comment: "Weekly hours, wall-clock in CALENDEX_TIME_ZONE (.:V4)", force: :cascade do |t|
    t.integer "weekday", null: false, comment: "0 Sunday .. 6 Saturday"
    t.time "start_time", null: false, comment: "Local wall-clock start, inclusive"
    t.time "end_time", null: false, comment: "Local wall-clock end, exclusive"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["weekday", "start_time"], name: "index_availability_rules_on_weekday_and_start_time"
    t.check_constraint "start_time < end_time", name: "availability_rules_start_before_end"
    t.check_constraint "weekday >= 0 AND weekday <= 6", name: "availability_rules_weekday_range"
  end

  create_table "bookings", comment: "Booked meetings of the booker pages (booking §I)", force: :cascade do |t|
    t.bigint "event_type_id", null: false, comment: "Event type booked; no foreign key, see booking README"
    t.datetime "start_at", null: false, comment: "Meeting start, UTC (.:V4)"
    t.datetime "end_at", null: false, comment: "Meeting end, UTC, exclusive"
    t.interval "buffer_before", default: "PT0S", null: false, comment: "Event type buffer before, kept free"
    t.interval "buffer_after", default: "PT0S", null: false, comment: "Event type buffer after, kept free"
    t.string "name", null: false, comment: "Booker name"
    t.string "email", null: false, comment: "Booker email"
    t.jsonb "answers", default: {}, null: false, comment: "Answers to the event type questions by key"
    t.string "tz", null: false, comment: "Booker zone, Area/City, for pages and mail (.:V4)"
    t.string "token_sha256", null: false, comment: "Hex SHA-256 of the booker token (.:V9)"
    t.string "google_event_id", comment: "Google event id once inserted (.:V6)"
    t.string "meet_url", comment: "Meet link of the Google event (.:V6)"
    t.datetime "cancelled_at", comment: "When the booker cancelled; null while active"
    t.integer "sequence", default: 0, null: false, comment: ".ics SEQUENCE, +1 per reschedule (.:V7)"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_type_id"], name: "index_bookings_on_event_type_id"
    t.index ["token_sha256"], name: "index_bookings_on_token_sha256", unique: true
    t.check_constraint "sequence >= 0", name: "bookings_sequence_not_negative"
    t.check_constraint "start_at < end_at", name: "bookings_start_before_end"
    t.exclusion_constraint "tsrange((start_at - buffer_before), (end_at + buffer_after)) WITH &&", where: "cancelled_at IS NULL", using: :gist, name: "bookings_no_overlap"
  end

  create_table "calendar_credentials", comment: "Owner Google OAuth tokens, one row while connected (.:V10)", force: :cascade do |t|
    t.text "refresh_token", null: false, comment: "Active Record Encryption ciphertext of the refresh token (.:V10)"
    t.text "access_token", null: false, comment: "Bearer token for the calendar API"
    t.datetime "expires_at", null: false, comment: "When Google said the access token expires"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "date_overrides", comment: "Hours added or removed on one date (.:V3, .:V4)", force: :cascade do |t|
    t.date "date", null: false, comment: "Local date in CALENDEX_TIME_ZONE"
    t.time "start_time", null: false, comment: "Local wall-clock start, inclusive"
    t.time "end_time", null: false, comment: "Local wall-clock end, exclusive"
    t.string "kind", null: false, comment: "add | remove"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["date", "start_time"], name: "index_date_overrides_on_date_and_start_time"
    t.check_constraint "kind::text = 'add'::text OR kind::text = 'remove'::text", name: "date_overrides_kind"
    t.check_constraint "start_time < end_time", name: "date_overrides_start_before_end"
  end

  create_table "event_types", comment: "What the owner offers to book (availability §I)", force: :cascade do |t|
    t.string "slug", null: false, comment: "Booker path /:slug, [a-z0-9-]+, unique"
    t.string "name", null: false, comment: "Title shown to the booker"
    t.integer "duration_min", null: false, comment: "Meeting length in minutes, 5..480"
    t.integer "buffer_before_min", default: 0, null: false, comment: "Free minutes kept before"
    t.integer "buffer_after_min", default: 0, null: false, comment: "Free minutes kept after"
    t.integer "min_notice_min", default: 0, null: false, comment: "Earliest start, minutes from now"
    t.integer "horizon_days", default: 60, null: false, comment: "Latest start, days from today"
    t.jsonb "questions", default: [], null: false, comment: "Booker questions: [{key, label, required}]"
    t.boolean "active", default: true, null: false, comment: "Listed on / and bookable"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_event_types_on_slug", unique: true
    t.check_constraint "buffer_before_min >= 0 AND buffer_after_min >= 0 AND min_notice_min >= 0", name: "event_types_minutes_not_negative"
    t.check_constraint "duration_min >= 5 AND duration_min <= 480", name: "event_types_duration_range"
    t.check_constraint "horizon_days >= 1", name: "event_types_horizon_positive"
    t.check_constraint "slug::text ~ '^[a-z0-9-]+$'::text", name: "event_types_slug_format"
  end

  create_table "login_tokens", comment: "Owner magic-link tokens, SHA-256 only (.:V9)", force: :cascade do |t|
    t.string "token_sha256", limit: 64, null: false, comment: "Hex SHA-256 of the mailed token"
    t.datetime "expires_at", null: false, comment: "Issued at + 15 minutes"
    t.datetime "used_at", comment: "Set when redeemed; a used token never signs in again"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_sha256"], name: "index_login_tokens_on_token_sha256", unique: true
  end

  create_table "solid_queue_batch_executions", comment: "Solid Queue batch executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", comment: "Solid Queue batches (rails C4)", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", comment: "Solid Queue blocked executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", comment: "Solid Queue claimed executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", comment: "Solid Queue failed executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", comment: "Solid Queue jobs (rails C4)", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", comment: "Solid Queue pauses (rails C4)", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", comment: "Solid Queue processes (rails C4)", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", comment: "Solid Queue ready executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", comment: "Solid Queue recurring executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", comment: "Solid Queue recurring tasks (rails C4)", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", comment: "Solid Queue scheduled executions (rails C4)", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", comment: "Solid Queue semaphores (rails C4)", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
