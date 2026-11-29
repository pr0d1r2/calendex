--
-- PostgreSQL database dump
--


-- Dumped from database version 18.7
-- Dumped by pg_dump version 18.7

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: oban_job_state; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.oban_job_state AS ENUM (
    'available',
    'suspended',
    'scheduled',
    'executing',
    'retryable',
    'completed',
    'discarded',
    'cancelled'
);


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: availability_rules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.availability_rules (
    id bigint NOT NULL,
    weekday integer NOT NULL,
    start_time time without time zone NOT NULL,
    end_time time without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT availability_rules_start_before_end CHECK ((start_time < end_time)),
    CONSTRAINT availability_rules_weekday_range CHECK (((weekday >= 0) AND (weekday <= 6)))
);


--
-- Name: TABLE availability_rules; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.availability_rules IS 'Weekly hours, wall-clock in CALENDEX_TIME_ZONE (.:V4)';


--
-- Name: COLUMN availability_rules.weekday; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.availability_rules.weekday IS '0 Sunday .. 6 Saturday';


--
-- Name: COLUMN availability_rules.start_time; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.availability_rules.start_time IS 'Local wall-clock start, inclusive';


--
-- Name: COLUMN availability_rules.end_time; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.availability_rules.end_time IS 'Local wall-clock end, exclusive';


--
-- Name: availability_rules_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.availability_rules_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: availability_rules_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.availability_rules_id_seq OWNED BY public.availability_rules.id;


--
-- Name: bookings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bookings (
    id bigint NOT NULL,
    event_type_id bigint NOT NULL,
    start_at timestamp(6) without time zone NOT NULL,
    end_at timestamp(6) without time zone NOT NULL,
    buffer_before interval DEFAULT '00:00:00'::interval NOT NULL,
    buffer_after interval DEFAULT '00:00:00'::interval NOT NULL,
    name character varying NOT NULL,
    email character varying NOT NULL,
    answers jsonb DEFAULT '{}'::jsonb NOT NULL,
    tz character varying NOT NULL,
    token_sha256 character varying NOT NULL,
    google_event_id character varying,
    meet_url character varying,
    cancelled_at timestamp(6) without time zone,
    sequence integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT bookings_sequence_not_negative CHECK ((sequence >= 0)),
    CONSTRAINT bookings_start_before_end CHECK ((start_at < end_at))
);


--
-- Name: TABLE bookings; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.bookings IS 'Booked meetings of the booker pages (booking §I)';


--
-- Name: COLUMN bookings.event_type_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.event_type_id IS 'Event type booked; no foreign key, see booking README';


--
-- Name: COLUMN bookings.start_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.start_at IS 'Meeting start, UTC (.:V4)';


--
-- Name: COLUMN bookings.end_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.end_at IS 'Meeting end, UTC, exclusive';


--
-- Name: COLUMN bookings.buffer_before; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.buffer_before IS 'Event type buffer before, kept free';


--
-- Name: COLUMN bookings.buffer_after; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.buffer_after IS 'Event type buffer after, kept free';


--
-- Name: COLUMN bookings.name; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.name IS 'Booker name';


--
-- Name: COLUMN bookings.email; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.email IS 'Booker email';


--
-- Name: COLUMN bookings.answers; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.answers IS 'Answers to the event type questions by key';


--
-- Name: COLUMN bookings.tz; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.tz IS 'Booker zone, Area/City, for pages and mail (.:V4)';


--
-- Name: COLUMN bookings.token_sha256; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.token_sha256 IS 'Hex SHA-256 of the booker token (.:V9)';


--
-- Name: COLUMN bookings.google_event_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.google_event_id IS 'Google event id once inserted (.:V6)';


--
-- Name: COLUMN bookings.meet_url; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.meet_url IS 'Meet link of the Google event (.:V6)';


--
-- Name: COLUMN bookings.cancelled_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.cancelled_at IS 'When the booker cancelled; null while active';


--
-- Name: COLUMN bookings.sequence; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bookings.sequence IS '.ics SEQUENCE, +1 per reschedule (.:V7)';


--
-- Name: bookings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bookings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bookings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bookings_id_seq OWNED BY public.bookings.id;


--
-- Name: calendar_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_credentials (
    id bigint NOT NULL,
    refresh_token text NOT NULL,
    access_token text NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: TABLE calendar_credentials; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.calendar_credentials IS 'Owner Google OAuth tokens, one row while connected (.:V10)';


--
-- Name: COLUMN calendar_credentials.refresh_token; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calendar_credentials.refresh_token IS 'Ciphertext of the refresh token, keyed from CALENDEX_SECRET_KEY (.:V10)';


--
-- Name: COLUMN calendar_credentials.access_token; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calendar_credentials.access_token IS 'Bearer token for the calendar API';


--
-- Name: COLUMN calendar_credentials.expires_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calendar_credentials.expires_at IS 'When Google said the access token expires';


--
-- Name: calendar_credentials_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.calendar_credentials_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: calendar_credentials_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.calendar_credentials_id_seq OWNED BY public.calendar_credentials.id;


--
-- Name: date_overrides; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.date_overrides (
    id bigint NOT NULL,
    date date NOT NULL,
    start_time time without time zone NOT NULL,
    end_time time without time zone NOT NULL,
    kind character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT date_overrides_kind CHECK ((((kind)::text = 'add'::text) OR ((kind)::text = 'remove'::text))),
    CONSTRAINT date_overrides_start_before_end CHECK ((start_time < end_time))
);


--
-- Name: TABLE date_overrides; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.date_overrides IS 'Hours added or removed on one date (.:V3, .:V4)';


--
-- Name: COLUMN date_overrides.date; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.date_overrides.date IS 'Local date in CALENDEX_TIME_ZONE';


--
-- Name: COLUMN date_overrides.start_time; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.date_overrides.start_time IS 'Local wall-clock start, inclusive';


--
-- Name: COLUMN date_overrides.end_time; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.date_overrides.end_time IS 'Local wall-clock end, exclusive';


--
-- Name: COLUMN date_overrides.kind; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.date_overrides.kind IS 'add | remove';


--
-- Name: date_overrides_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.date_overrides_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: date_overrides_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.date_overrides_id_seq OWNED BY public.date_overrides.id;


--
-- Name: event_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.event_types (
    id bigint NOT NULL,
    slug character varying NOT NULL,
    name character varying NOT NULL,
    duration_min integer NOT NULL,
    buffer_before_min integer DEFAULT 0 NOT NULL,
    buffer_after_min integer DEFAULT 0 NOT NULL,
    min_notice_min integer DEFAULT 0 NOT NULL,
    horizon_days integer DEFAULT 60 NOT NULL,
    questions jsonb DEFAULT '[]'::jsonb NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT event_types_duration_range CHECK (((duration_min >= 5) AND (duration_min <= 480))),
    CONSTRAINT event_types_horizon_positive CHECK ((horizon_days >= 1)),
    CONSTRAINT event_types_minutes_not_negative CHECK (((buffer_before_min >= 0) AND (buffer_after_min >= 0) AND (min_notice_min >= 0))),
    CONSTRAINT event_types_slug_format CHECK (((slug)::text ~ '^[a-z0-9-]+$'::text))
);


--
-- Name: TABLE event_types; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.event_types IS 'What the owner offers to book (availability §I)';


--
-- Name: COLUMN event_types.slug; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.slug IS 'Booker path /:slug, [a-z0-9-]+, unique';


--
-- Name: COLUMN event_types.name; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.name IS 'Title shown to the booker';


--
-- Name: COLUMN event_types.duration_min; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.duration_min IS 'Meeting length in minutes, 5..480';


--
-- Name: COLUMN event_types.buffer_before_min; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.buffer_before_min IS 'Free minutes kept before';


--
-- Name: COLUMN event_types.buffer_after_min; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.buffer_after_min IS 'Free minutes kept after';


--
-- Name: COLUMN event_types.min_notice_min; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.min_notice_min IS 'Earliest start, minutes from now';


--
-- Name: COLUMN event_types.horizon_days; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.horizon_days IS 'Latest start, days from today';


--
-- Name: COLUMN event_types.questions; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.questions IS 'Booker questions: [{key, label, required}]';


--
-- Name: COLUMN event_types.active; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.event_types.active IS 'Listed on / and bookable';


--
-- Name: event_types_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.event_types_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: event_types_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.event_types_id_seq OWNED BY public.event_types.id;


--
-- Name: login_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_tokens (
    id bigint NOT NULL,
    token_sha256 character varying(64) NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    used_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: TABLE login_tokens; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.login_tokens IS 'Owner magic-link tokens, SHA-256 only (.:V9)';


--
-- Name: COLUMN login_tokens.token_sha256; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.login_tokens.token_sha256 IS 'Hex SHA-256 of the mailed token';


--
-- Name: COLUMN login_tokens.expires_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.login_tokens.expires_at IS 'Issued at + 15 minutes';


--
-- Name: COLUMN login_tokens.used_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.login_tokens.used_at IS 'Set when redeemed; a used token never signs in again';


--
-- Name: login_tokens_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.login_tokens_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: login_tokens_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.login_tokens_id_seq OWNED BY public.login_tokens.id;


--
-- Name: oban_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.oban_jobs (
    id bigint NOT NULL,
    state public.oban_job_state DEFAULT 'available'::public.oban_job_state NOT NULL,
    queue text DEFAULT 'default'::text NOT NULL,
    worker text NOT NULL,
    args jsonb DEFAULT '{}'::jsonb NOT NULL,
    errors jsonb[] DEFAULT ARRAY[]::jsonb[] NOT NULL,
    attempt integer DEFAULT 0 NOT NULL,
    max_attempts integer DEFAULT 20 NOT NULL,
    inserted_at timestamp without time zone DEFAULT timezone('UTC'::text, now()) NOT NULL,
    scheduled_at timestamp without time zone DEFAULT timezone('UTC'::text, now()) NOT NULL,
    attempted_at timestamp without time zone,
    completed_at timestamp without time zone,
    attempted_by text[],
    discarded_at timestamp without time zone,
    priority integer DEFAULT 0 NOT NULL,
    tags text[] DEFAULT ARRAY[]::text[],
    meta jsonb DEFAULT '{}'::jsonb,
    cancelled_at timestamp without time zone,
    CONSTRAINT attempt_range CHECK (((attempt >= 0) AND (attempt <= max_attempts))),
    CONSTRAINT positive_max_attempts CHECK ((max_attempts > 0)),
    CONSTRAINT queue_length CHECK (((char_length(queue) > 0) AND (char_length(queue) < 128))),
    CONSTRAINT worker_length CHECK (((char_length(worker) > 0) AND (char_length(worker) < 128)))
);


--
-- Name: TABLE oban_jobs; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.oban_jobs IS '14';


--
-- Name: oban_jobs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.oban_jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: oban_jobs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.oban_jobs_id_seq OWNED BY public.oban_jobs.id;


--
-- Name: oban_peers; Type: TABLE; Schema: public; Owner: -
--

CREATE UNLOGGED TABLE public.oban_peers (
    name text NOT NULL,
    node text NOT NULL,
    started_at timestamp without time zone NOT NULL,
    expires_at timestamp without time zone NOT NULL
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version bigint NOT NULL,
    inserted_at timestamp(0) without time zone
);


--
-- Name: availability_rules id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.availability_rules ALTER COLUMN id SET DEFAULT nextval('public.availability_rules_id_seq'::regclass);


--
-- Name: bookings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings ALTER COLUMN id SET DEFAULT nextval('public.bookings_id_seq'::regclass);


--
-- Name: calendar_credentials id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_credentials ALTER COLUMN id SET DEFAULT nextval('public.calendar_credentials_id_seq'::regclass);


--
-- Name: date_overrides id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.date_overrides ALTER COLUMN id SET DEFAULT nextval('public.date_overrides_id_seq'::regclass);


--
-- Name: event_types id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_types ALTER COLUMN id SET DEFAULT nextval('public.event_types_id_seq'::regclass);


--
-- Name: login_tokens id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_tokens ALTER COLUMN id SET DEFAULT nextval('public.login_tokens_id_seq'::regclass);


--
-- Name: oban_jobs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_jobs ALTER COLUMN id SET DEFAULT nextval('public.oban_jobs_id_seq'::regclass);


--
-- Name: availability_rules availability_rules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.availability_rules
    ADD CONSTRAINT availability_rules_pkey PRIMARY KEY (id);


--
-- Name: bookings bookings_no_overlap; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_no_overlap EXCLUDE USING gist (tsrange((start_at - buffer_before), (end_at + buffer_after)) WITH &&) WHERE ((cancelled_at IS NULL));


--
-- Name: bookings bookings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_pkey PRIMARY KEY (id);


--
-- Name: calendar_credentials calendar_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_credentials
    ADD CONSTRAINT calendar_credentials_pkey PRIMARY KEY (id);


--
-- Name: date_overrides date_overrides_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.date_overrides
    ADD CONSTRAINT date_overrides_pkey PRIMARY KEY (id);


--
-- Name: event_types event_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_types
    ADD CONSTRAINT event_types_pkey PRIMARY KEY (id);


--
-- Name: login_tokens login_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_tokens
    ADD CONSTRAINT login_tokens_pkey PRIMARY KEY (id);


--
-- Name: oban_jobs non_negative_priority; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.oban_jobs
    ADD CONSTRAINT non_negative_priority CHECK ((priority >= 0)) NOT VALID;


--
-- Name: oban_jobs oban_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_jobs
    ADD CONSTRAINT oban_jobs_pkey PRIMARY KEY (id);


--
-- Name: oban_peers oban_peers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_peers
    ADD CONSTRAINT oban_peers_pkey PRIMARY KEY (name);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: index_availability_rules_on_weekday_and_start_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_availability_rules_on_weekday_and_start_time ON public.availability_rules USING btree (weekday, start_time);


--
-- Name: index_bookings_on_event_type_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bookings_on_event_type_id ON public.bookings USING btree (event_type_id);


--
-- Name: index_bookings_on_token_sha256; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_bookings_on_token_sha256 ON public.bookings USING btree (token_sha256);


--
-- Name: index_calendar_credentials_singleton; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_calendar_credentials_singleton ON public.calendar_credentials USING btree ((true));


--
-- Name: index_date_overrides_on_date_and_start_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_date_overrides_on_date_and_start_time ON public.date_overrides USING btree (date, start_time);


--
-- Name: index_event_types_on_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_event_types_on_slug ON public.event_types USING btree (slug);


--
-- Name: index_login_tokens_on_token_sha256; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_login_tokens_on_token_sha256 ON public.login_tokens USING btree (token_sha256);


--
-- Name: oban_jobs_args_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_args_index ON public.oban_jobs USING gin (args);


--
-- Name: oban_jobs_meta_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_meta_index ON public.oban_jobs USING gin (meta);


--
-- Name: oban_jobs_state_cancelled_at_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_state_cancelled_at_index ON public.oban_jobs USING btree (state, cancelled_at);


--
-- Name: oban_jobs_state_discarded_at_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_state_discarded_at_index ON public.oban_jobs USING btree (state, discarded_at);


--
-- Name: oban_jobs_state_queue_priority_scheduled_at_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_state_queue_priority_scheduled_at_id_index ON public.oban_jobs USING btree (state, queue, priority, scheduled_at, id);


--
-- PostgreSQL database dump complete
--


INSERT INTO public."schema_migrations" (version) VALUES (20261125000000);
INSERT INTO public."schema_migrations" (version) VALUES (20261125200000);
INSERT INTO public."schema_migrations" (version) VALUES (20261125211000);
INSERT INTO public."schema_migrations" (version) VALUES (20261125211100);
INSERT INTO public."schema_migrations" (version) VALUES (20261125211200);
INSERT INTO public."schema_migrations" (version) VALUES (20261125300000);
INSERT INTO public."schema_migrations" (version) VALUES (20261126100000);
INSERT INTO public."schema_migrations" (version) VALUES (20261202100000);
