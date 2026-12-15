--
-- PostgreSQL database dump
--

\restrict MlSnw066Z8axUsD5Qa6e9keajpuoIt624nfCwaDAvFvp30Sh2Leb5Qp4HQ8ajUx

-- Dumped from database version 17.12
-- Dumped by pg_dump version 17.12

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
-- Name: eventdesk; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA eventdesk;


--
-- Name: cancel_registration(integer, integer); Type: PROCEDURE; Schema: eventdesk; Owner: -
--

CREATE PROCEDURE eventdesk.cancel_registration(IN p_event integer, IN p_participant integer)
    LANGUAGE plpgsql
    SET search_path TO 'eventdesk', 'pg_catalog'
    AS $$
BEGIN
    DELETE FROM registrations WHERE event_id = p_event AND participant_id = p_participant;
    IF NOT FOUND THEN RAISE EXCEPTION 'registration not found' USING ERRCODE = 'P0002'; END IF;
END;
$$;


--
-- Name: log_event(); Type: FUNCTION; Schema: eventdesk; Owner: -
--

CREATE FUNCTION eventdesk.log_event() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'eventdesk', 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO event_audit(event_id, operation, actor, old_row, new_row)
    VALUES (coalesce(NEW.id, OLD.id), TG_OP,
            coalesce(nullif(current_setting('eventdesk.actor', true), ''), session_user),
            CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END,
            CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END);
    RETURN NULL;
END;
$$;


--
-- Name: register_participant(integer, integer); Type: PROCEDURE; Schema: eventdesk; Owner: -
--

CREATE PROCEDURE eventdesk.register_participant(IN p_event integer, IN p_participant integer)
    LANGUAGE plpgsql
    SET search_path TO 'eventdesk', 'pg_catalog'
    AS $$
DECLARE limit_people integer;
        event_status text;
BEGIN
    SELECT v.capacity, e.status INTO limit_people, event_status
    FROM events e JOIN venues v ON v.id = e.venue_id
    WHERE e.id = p_event FOR UPDATE OF e;
    IF NOT FOUND THEN RAISE EXCEPTION 'event not found' USING ERRCODE = 'P0002'; END IF;
    IF event_status <> 'planned' THEN RAISE EXCEPTION 'registration closed'; END IF;
    IF EXISTS (SELECT 1 FROM registrations WHERE event_id=p_event AND participant_id=p_participant) THEN
        RAISE EXCEPTION 'participant already registered' USING ERRCODE = '23505';
    END IF;
    IF (SELECT count(*) FROM registrations WHERE event_id = p_event) >= limit_people THEN
        RAISE EXCEPTION 'no places available';
    END IF;
    INSERT INTO registrations(event_id, participant_id) VALUES (p_event, p_participant);
END;
$$;


--
-- Name: touch_event(); Type: FUNCTION; Schema: eventdesk; Owner: -
--

CREATE FUNCTION eventdesk.touch_event() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'eventdesk', 'pg_catalog'
    AS $$
BEGIN
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;


--
-- Name: update_event(integer, text, timestamp with time zone, integer, integer, text); Type: PROCEDURE; Schema: eventdesk; Owner: -
--

CREATE PROCEDURE eventdesk.update_event(IN p_id integer, IN p_title text, IN p_time timestamp with time zone, IN p_venue integer, IN p_organizer integer, IN p_status text)
    LANGUAGE plpgsql
    SET search_path TO 'eventdesk', 'pg_catalog'
    AS $$
BEGIN
    UPDATE events SET title = p_title, starts_at = p_time, venue_id = p_venue,
                      organizer_id = p_organizer, status = p_status
    WHERE id = p_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'event not found' USING ERRCODE = 'P0002'; END IF;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: event_audit; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.event_audit (
    id bigint NOT NULL,
    event_id integer NOT NULL,
    operation text NOT NULL,
    changed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    actor text NOT NULL,
    old_row jsonb,
    new_row jsonb,
    CONSTRAINT event_audit_operation_check CHECK ((operation = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text])))
);


--
-- Name: event_audit_id_seq; Type: SEQUENCE; Schema: eventdesk; Owner: -
--

ALTER TABLE eventdesk.event_audit ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME eventdesk.event_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: events; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.events (
    id integer NOT NULL,
    title text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    venue_id integer NOT NULL,
    organizer_id integer NOT NULL,
    status text DEFAULT 'planned'::text NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT events_status_check CHECK ((status = ANY (ARRAY['planned'::text, 'done'::text, 'cancelled'::text]))),
    CONSTRAINT events_title_check CHECK ((btrim(title) <> ''::text))
);


--
-- Name: events_id_seq; Type: SEQUENCE; Schema: eventdesk; Owner: -
--

ALTER TABLE eventdesk.events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME eventdesk.events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: organizers; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.organizers (
    id integer NOT NULL,
    name text NOT NULL,
    CONSTRAINT organizers_name_check CHECK ((btrim(name) <> ''::text))
);


--
-- Name: organizers_id_seq; Type: SEQUENCE; Schema: eventdesk; Owner: -
--

ALTER TABLE eventdesk.organizers ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME eventdesk.organizers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: participants; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.participants (
    id integer NOT NULL,
    name text NOT NULL,
    email text NOT NULL,
    CONSTRAINT participants_email_check CHECK ((POSITION(('@'::text) IN (email)) > 1)),
    CONSTRAINT participants_name_check CHECK ((btrim(name) <> ''::text))
);


--
-- Name: participants_id_seq; Type: SEQUENCE; Schema: eventdesk; Owner: -
--

ALTER TABLE eventdesk.participants ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME eventdesk.participants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: registrations; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.registrations (
    event_id integer NOT NULL,
    participant_id integer NOT NULL,
    registered_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: users; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.users (
    login text NOT NULL,
    password_hash text NOT NULL,
    salt text NOT NULL,
    app_role text NOT NULL,
    CONSTRAINT users_app_role_check CHECK ((app_role = ANY (ARRAY['reader'::text, 'editor'::text, 'admin'::text]))),
    CONSTRAINT users_login_check CHECK ((login ~ '^[a-z][a-z0-9_]{2,30}$'::text)),
    CONSTRAINT users_password_hash_check CHECK ((password_hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT users_salt_check CHECK ((salt ~ '^[0-9a-f]{32}$'::text))
);


--
-- Name: venues; Type: TABLE; Schema: eventdesk; Owner: -
--

CREATE TABLE eventdesk.venues (
    id integer NOT NULL,
    name text NOT NULL,
    capacity integer NOT NULL,
    CONSTRAINT venues_capacity_check CHECK ((capacity > 0)),
    CONSTRAINT venues_name_check CHECK ((btrim(name) <> ''::text))
);


--
-- Name: v_events; Type: VIEW; Schema: eventdesk; Owner: -
--

CREATE VIEW eventdesk.v_events AS
 SELECT e.id,
    e.title,
    e.starts_at,
    e.status,
    e.updated_at,
    e.venue_id,
    e.organizer_id,
    v.name AS venue,
    o.name AS organizer
   FROM ((eventdesk.events e
     JOIN eventdesk.venues v ON ((v.id = e.venue_id)))
     JOIN eventdesk.organizers o ON ((o.id = e.organizer_id)));


--
-- Name: v_venue_load; Type: VIEW; Schema: eventdesk; Owner: -
--

CREATE VIEW eventdesk.v_venue_load AS
 SELECT v.id,
    v.name,
    v.capacity,
    count(DISTINCT e.id) AS event_count,
    count(r.participant_id) AS registration_count
   FROM ((eventdesk.venues v
     LEFT JOIN eventdesk.events e ON (((e.venue_id = v.id) AND (e.status <> 'cancelled'::text))))
     LEFT JOIN eventdesk.registrations r ON ((r.event_id = e.id)))
  GROUP BY v.id, v.name, v.capacity;


--
-- Name: venues_id_seq; Type: SEQUENCE; Schema: eventdesk; Owner: -
--

ALTER TABLE eventdesk.venues ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME eventdesk.venues_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Data for Name: event_audit; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.event_audit OVERRIDING SYSTEM VALUE VALUES (1, 1, 'INSERT', '2026-12-15 20:46:12.600755+03', 'postgres', NULL, '{"id": 1, "title": "День открытых дверей", "status": "planned", "venue_id": 1, "starts_at": "2026-11-02T12:00:00+03:00", "updated_at": "2026-12-15T20:46:12.599327+03:00", "organizer_id": 1}');
INSERT INTO eventdesk.event_audit OVERRIDING SYSTEM VALUE VALUES (2, 2, 'INSERT', '2026-12-15 20:46:12.601379+03', 'postgres', NULL, '{"id": 2, "title": "Мастер-класс по базам данных", "status": "planned", "venue_id": 2, "starts_at": "2026-11-12T15:30:00+03:00", "updated_at": "2026-12-15T20:46:12.599997+03:00", "organizer_id": 2}');
INSERT INTO eventdesk.event_audit OVERRIDING SYSTEM VALUE VALUES (3, 3, 'INSERT', '2026-12-15 20:46:12.601519+03', 'postgres', NULL, '{"id": 3, "title": "Проектная конференция", "status": "done", "venue_id": 1, "starts_at": "2026-11-20T11:00:00+03:00", "updated_at": "2026-12-15T20:46:12.600008+03:00", "organizer_id": 1}');


--
-- Data for Name: events; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.events OVERRIDING SYSTEM VALUE VALUES (1, 'День открытых дверей', '2026-11-02 12:00:00+03', 1, 1, 'planned', '2026-12-15 20:46:12.599327+03');
INSERT INTO eventdesk.events OVERRIDING SYSTEM VALUE VALUES (2, 'Мастер-класс по базам данных', '2026-11-12 15:30:00+03', 2, 2, 'planned', '2026-12-15 20:46:12.599997+03');
INSERT INTO eventdesk.events OVERRIDING SYSTEM VALUE VALUES (3, 'Проектная конференция', '2026-11-20 11:00:00+03', 1, 1, 'done', '2026-12-15 20:46:12.600008+03');


--
-- Data for Name: organizers; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.organizers OVERRIDING SYSTEM VALUE VALUES (1, 'Учебный отдел');
INSERT INTO eventdesk.organizers OVERRIDING SYSTEM VALUE VALUES (2, 'Проектная лаборатория');
INSERT INTO eventdesk.organizers OVERRIDING SYSTEM VALUE VALUES (3, 'Студенческий клуб');


--
-- Data for Name: participants; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.participants OVERRIDING SYSTEM VALUE VALUES (1, 'Участник 01', 'participant01@example.invalid');
INSERT INTO eventdesk.participants OVERRIDING SYSTEM VALUE VALUES (2, 'Участник 02', 'participant02@example.invalid');
INSERT INTO eventdesk.participants OVERRIDING SYSTEM VALUE VALUES (3, 'Участник 03', 'participant03@example.invalid');
INSERT INTO eventdesk.participants OVERRIDING SYSTEM VALUE VALUES (4, 'Участник 04', 'participant04@example.invalid');


--
-- Data for Name: registrations; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.registrations VALUES (1, 1, '2026-12-15 20:46:12.550759+03');
INSERT INTO eventdesk.registrations VALUES (1, 2, '2026-12-15 20:46:12.550759+03');
INSERT INTO eventdesk.registrations VALUES (2, 2, '2026-12-15 20:46:12.550759+03');
INSERT INTO eventdesk.registrations VALUES (3, 3, '2026-12-15 20:46:12.550759+03');


--
-- Data for Name: users; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.users VALUES ('admin', 'f6a1230a64713ba2b9821f1acb99101e57d48c14042b74a909dcab95fa0aaec8', 'bd486c881689a37edd1da6f6d11f0d4d', 'admin');
INSERT INTO eventdesk.users VALUES ('editor', '62f07e9ab5a48d6b1254b53283fac1547a9819817021b4cc44ecf0e941a7b8cc', 'fd60510126ad73cb742a5751121d2115', 'editor');
INSERT INTO eventdesk.users VALUES ('reader', '954b933a131c23f798e884e999eccbf4a5f64562ef8d69d014fef5be3701c46c', 'ccb3f7f285e5bf3ccb15dce34708ca42', 'reader');


--
-- Data for Name: venues; Type: TABLE DATA; Schema: eventdesk; Owner: -
--

INSERT INTO eventdesk.venues OVERRIDING SYSTEM VALUE VALUES (1, 'Большой зал', 80);
INSERT INTO eventdesk.venues OVERRIDING SYSTEM VALUE VALUES (2, 'Медиацентр', 24);
INSERT INTO eventdesk.venues OVERRIDING SYSTEM VALUE VALUES (3, 'Учебная аудитория', 16);


--
-- Name: event_audit_id_seq; Type: SEQUENCE SET; Schema: eventdesk; Owner: -
--

SELECT pg_catalog.setval('eventdesk.event_audit_id_seq', 6, true);


--
-- Name: events_id_seq; Type: SEQUENCE SET; Schema: eventdesk; Owner: -
--

SELECT pg_catalog.setval('eventdesk.events_id_seq', 4, true);


--
-- Name: organizers_id_seq; Type: SEQUENCE SET; Schema: eventdesk; Owner: -
--

SELECT pg_catalog.setval('eventdesk.organizers_id_seq', 3, true);


--
-- Name: participants_id_seq; Type: SEQUENCE SET; Schema: eventdesk; Owner: -
--

SELECT pg_catalog.setval('eventdesk.participants_id_seq', 4, true);


--
-- Name: venues_id_seq; Type: SEQUENCE SET; Schema: eventdesk; Owner: -
--

SELECT pg_catalog.setval('eventdesk.venues_id_seq', 3, true);


--
-- Name: event_audit event_audit_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.event_audit
    ADD CONSTRAINT event_audit_pkey PRIMARY KEY (id);


--
-- Name: events events_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);


--
-- Name: organizers organizers_name_key; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.organizers
    ADD CONSTRAINT organizers_name_key UNIQUE (name);


--
-- Name: organizers organizers_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.organizers
    ADD CONSTRAINT organizers_pkey PRIMARY KEY (id);


--
-- Name: participants participants_email_key; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.participants
    ADD CONSTRAINT participants_email_key UNIQUE (email);


--
-- Name: participants participants_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.participants
    ADD CONSTRAINT participants_pkey PRIMARY KEY (id);


--
-- Name: registrations registrations_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.registrations
    ADD CONSTRAINT registrations_pkey PRIMARY KEY (event_id, participant_id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (login);


--
-- Name: venues venues_name_key; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.venues
    ADD CONSTRAINT venues_name_key UNIQUE (name);


--
-- Name: venues venues_pkey; Type: CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.venues
    ADD CONSTRAINT venues_pkey PRIMARY KEY (id);


--
-- Name: events_organizer_idx; Type: INDEX; Schema: eventdesk; Owner: -
--

CREATE INDEX events_organizer_idx ON eventdesk.events USING btree (organizer_id);


--
-- Name: events_venue_starts_idx; Type: INDEX; Schema: eventdesk; Owner: -
--

CREATE INDEX events_venue_starts_idx ON eventdesk.events USING btree (venue_id, starts_at);


--
-- Name: registrations_participant_idx; Type: INDEX; Schema: eventdesk; Owner: -
--

CREATE INDEX registrations_participant_idx ON eventdesk.registrations USING btree (participant_id);


--
-- Name: events events_audit; Type: TRIGGER; Schema: eventdesk; Owner: -
--

CREATE TRIGGER events_audit AFTER INSERT OR DELETE OR UPDATE ON eventdesk.events FOR EACH ROW EXECUTE FUNCTION eventdesk.log_event();


--
-- Name: events events_touch; Type: TRIGGER; Schema: eventdesk; Owner: -
--

CREATE TRIGGER events_touch BEFORE UPDATE ON eventdesk.events FOR EACH ROW EXECUTE FUNCTION eventdesk.touch_event();


--
-- Name: events events_organizer_id_fkey; Type: FK CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.events
    ADD CONSTRAINT events_organizer_id_fkey FOREIGN KEY (organizer_id) REFERENCES eventdesk.organizers(id);


--
-- Name: events events_venue_id_fkey; Type: FK CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.events
    ADD CONSTRAINT events_venue_id_fkey FOREIGN KEY (venue_id) REFERENCES eventdesk.venues(id);


--
-- Name: registrations registrations_event_id_fkey; Type: FK CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.registrations
    ADD CONSTRAINT registrations_event_id_fkey FOREIGN KEY (event_id) REFERENCES eventdesk.events(id) ON DELETE CASCADE;


--
-- Name: registrations registrations_participant_id_fkey; Type: FK CONSTRAINT; Schema: eventdesk; Owner: -
--

ALTER TABLE ONLY eventdesk.registrations
    ADD CONSTRAINT registrations_participant_id_fkey FOREIGN KEY (participant_id) REFERENCES eventdesk.participants(id);


--
-- Name: SCHEMA eventdesk; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA eventdesk TO eventdesk_reader;
GRANT USAGE ON SCHEMA eventdesk TO eventdesk_editor;
GRANT USAGE ON SCHEMA eventdesk TO eventdesk_admin;
GRANT USAGE ON SCHEMA eventdesk TO eventdesk_auth;


--
-- Name: PROCEDURE cancel_registration(IN p_event integer, IN p_participant integer); Type: ACL; Schema: eventdesk; Owner: -
--

REVOKE ALL ON PROCEDURE eventdesk.cancel_registration(IN p_event integer, IN p_participant integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE eventdesk.cancel_registration(IN p_event integer, IN p_participant integer) TO eventdesk_editor;


--
-- Name: FUNCTION log_event(); Type: ACL; Schema: eventdesk; Owner: -
--

REVOKE ALL ON FUNCTION eventdesk.log_event() FROM PUBLIC;


--
-- Name: PROCEDURE register_participant(IN p_event integer, IN p_participant integer); Type: ACL; Schema: eventdesk; Owner: -
--

REVOKE ALL ON PROCEDURE eventdesk.register_participant(IN p_event integer, IN p_participant integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE eventdesk.register_participant(IN p_event integer, IN p_participant integer) TO eventdesk_editor;


--
-- Name: FUNCTION touch_event(); Type: ACL; Schema: eventdesk; Owner: -
--

REVOKE ALL ON FUNCTION eventdesk.touch_event() FROM PUBLIC;


--
-- Name: PROCEDURE update_event(IN p_id integer, IN p_title text, IN p_time timestamp with time zone, IN p_venue integer, IN p_organizer integer, IN p_status text); Type: ACL; Schema: eventdesk; Owner: -
--

REVOKE ALL ON PROCEDURE eventdesk.update_event(IN p_id integer, IN p_title text, IN p_time timestamp with time zone, IN p_venue integer, IN p_organizer integer, IN p_status text) FROM PUBLIC;
GRANT ALL ON PROCEDURE eventdesk.update_event(IN p_id integer, IN p_title text, IN p_time timestamp with time zone, IN p_venue integer, IN p_organizer integer, IN p_status text) TO eventdesk_editor;


--
-- Name: TABLE event_audit; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.event_audit TO eventdesk_admin;


--
-- Name: TABLE events; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE eventdesk.events TO eventdesk_editor;


--
-- Name: COLUMN events.id; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(id) ON TABLE eventdesk.events TO eventdesk_reader;


--
-- Name: COLUMN events.title; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(title) ON TABLE eventdesk.events TO eventdesk_reader;


--
-- Name: COLUMN events.venue_id; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(venue_id) ON TABLE eventdesk.events TO eventdesk_reader;


--
-- Name: COLUMN events.organizer_id; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(organizer_id) ON TABLE eventdesk.events TO eventdesk_reader;


--
-- Name: SEQUENCE events_id_seq; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT USAGE ON SEQUENCE eventdesk.events_id_seq TO eventdesk_editor;


--
-- Name: TABLE organizers; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.organizers TO eventdesk_reader;


--
-- Name: TABLE participants; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.participants TO eventdesk_reader;


--
-- Name: TABLE registrations; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.registrations TO eventdesk_reader;
GRANT INSERT,DELETE ON TABLE eventdesk.registrations TO eventdesk_editor;


--
-- Name: TABLE users; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT INSERT ON TABLE eventdesk.users TO eventdesk_admin;
GRANT SELECT ON TABLE eventdesk.users TO eventdesk_auth;


--
-- Name: COLUMN users.login; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(login) ON TABLE eventdesk.users TO eventdesk_admin;


--
-- Name: COLUMN users.app_role; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT(app_role) ON TABLE eventdesk.users TO eventdesk_admin;


--
-- Name: TABLE venues; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.venues TO eventdesk_reader;


--
-- Name: TABLE v_events; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.v_events TO eventdesk_reader;


--
-- Name: TABLE v_venue_load; Type: ACL; Schema: eventdesk; Owner: -
--

GRANT SELECT ON TABLE eventdesk.v_venue_load TO eventdesk_reader;


--
-- PostgreSQL database dump complete
--

\unrestrict MlSnw066Z8axUsD5Qa6e9keajpuoIt624nfCwaDAvFvp30Sh2Leb5Qp4HQ8ajUx

