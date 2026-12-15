SET search_path = eventdesk, pg_catalog;

CREATE VIEW v_events AS
SELECT e.id, e.title, e.starts_at, e.status, e.updated_at, e.venue_id, e.organizer_id,
       v.name AS venue, o.name AS organizer
FROM events e
JOIN venues v ON v.id = e.venue_id
JOIN organizers o ON o.id = e.organizer_id;

CREATE VIEW v_venue_load AS
SELECT v.id, v.name, v.capacity, count(DISTINCT e.id) AS event_count,
       count(r.participant_id) AS registration_count
FROM venues v
LEFT JOIN events e ON e.venue_id = v.id AND e.status <> 'cancelled'
LEFT JOIN registrations r ON r.event_id = e.id
GROUP BY v.id, v.name, v.capacity;

CREATE PROCEDURE update_event(p_id integer, p_title text, p_time timestamptz,
                              p_venue integer, p_organizer integer, p_status text)
LANGUAGE plpgsql SET search_path = eventdesk, pg_catalog AS $$
BEGIN
    UPDATE events SET title = p_title, starts_at = p_time, venue_id = p_venue,
                      organizer_id = p_organizer, status = p_status
    WHERE id = p_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'event not found' USING ERRCODE = 'P0002'; END IF;
END;
$$;

CREATE PROCEDURE register_participant(p_event integer, p_participant integer)
LANGUAGE plpgsql SET search_path = eventdesk, pg_catalog AS $$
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

CREATE PROCEDURE cancel_registration(p_event integer, p_participant integer)
LANGUAGE plpgsql SET search_path = eventdesk, pg_catalog AS $$
BEGIN
    DELETE FROM registrations WHERE event_id = p_event AND participant_id = p_participant;
    IF NOT FOUND THEN RAISE EXCEPTION 'registration not found' USING ERRCODE = 'P0002'; END IF;
END;
$$;

CREATE FUNCTION touch_event() RETURNS trigger LANGUAGE plpgsql
SET search_path = eventdesk, pg_catalog AS $$
BEGIN
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;

CREATE FUNCTION log_event() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = eventdesk, pg_catalog AS $$
BEGIN
    INSERT INTO event_audit(event_id, operation, actor, old_row, new_row)
    VALUES (coalesce(NEW.id, OLD.id), TG_OP,
            coalesce(nullif(current_setting('eventdesk.actor', true), ''), session_user),
            CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END,
            CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END);
    RETURN NULL;
END;
$$;

CREATE TRIGGER events_touch BEFORE UPDATE ON events FOR EACH ROW EXECUTE FUNCTION touch_event();
CREATE TRIGGER events_audit AFTER INSERT OR UPDATE OR DELETE ON events
FOR EACH ROW EXECUTE FUNCTION log_event();
