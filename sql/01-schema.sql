CREATE SCHEMA eventdesk;
SET search_path = eventdesk, pg_catalog;

CREATE TABLE venues (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> ''),
    capacity integer NOT NULL CHECK (capacity > 0)
);
CREATE TABLE organizers (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);
CREATE TABLE events (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title text NOT NULL CHECK (btrim(title) <> ''),
    starts_at timestamptz NOT NULL,
    venue_id integer NOT NULL REFERENCES venues(id),
    organizer_id integer NOT NULL REFERENCES organizers(id),
    status text NOT NULL DEFAULT 'planned' CHECK (status IN ('planned', 'done', 'cancelled')),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE participants (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL CHECK (btrim(name) <> ''),
    email text NOT NULL UNIQUE CHECK (position('@' IN email) > 1)
);
CREATE TABLE registrations (
    event_id integer REFERENCES events(id) ON DELETE CASCADE,
    participant_id integer REFERENCES participants(id),
    registered_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (event_id, participant_id)
);
CREATE TABLE users (
    login text PRIMARY KEY CHECK (login ~ '^[a-z][a-z0-9_]{2,30}$'),
    password_hash text NOT NULL CHECK (password_hash ~ '^[0-9a-f]{64}$'),
    salt text NOT NULL CHECK (salt ~ '^[0-9a-f]{32}$'),
    app_role text NOT NULL CHECK (app_role IN ('reader', 'editor', 'admin'))
);
CREATE TABLE event_audit (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id integer NOT NULL,
    operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    actor text NOT NULL,
    old_row jsonb,
    new_row jsonb
);
CREATE INDEX events_venue_starts_idx ON events(venue_id, starts_at);
CREATE INDEX events_organizer_idx ON events(organizer_id);
CREATE INDEX registrations_participant_idx ON registrations(participant_id);
