DO $$
DECLARE label text;
BEGIN
    FOREACH label IN ARRAY ARRAY['eventdesk_reader','eventdesk_editor','eventdesk_admin','eventdesk_auth',
        'eventdesk_read_user','eventdesk_edit_user','eventdesk_admin_user','eventdesk_service']
    LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = label) THEN
            EXECUTE format('CREATE ROLE %I %s', label,
                CASE WHEN label LIKE '%user' OR label = 'eventdesk_service' THEN 'LOGIN' ELSE 'NOLOGIN' END);
        END IF;
    END LOOP;
END;
$$;

GRANT eventdesk_reader TO eventdesk_editor;
GRANT eventdesk_editor TO eventdesk_admin;
GRANT eventdesk_reader TO eventdesk_read_user;
GRANT eventdesk_editor TO eventdesk_edit_user;
GRANT eventdesk_admin TO eventdesk_admin_user;
GRANT eventdesk_auth TO eventdesk_service WITH INHERIT FALSE;
GRANT eventdesk_reader TO eventdesk_service WITH INHERIT FALSE;
GRANT eventdesk_editor TO eventdesk_service WITH INHERIT FALSE;
GRANT eventdesk_admin TO eventdesk_service WITH INHERIT FALSE;

REVOKE ALL ON SCHEMA eventdesk FROM PUBLIC;
REVOKE ALL ON ALL ROUTINES IN SCHEMA eventdesk FROM PUBLIC;
GRANT USAGE ON SCHEMA eventdesk TO eventdesk_reader, eventdesk_editor, eventdesk_admin, eventdesk_auth;
GRANT SELECT ON eventdesk.v_events, eventdesk.v_venue_load, eventdesk.venues,
    eventdesk.organizers, eventdesk.participants, eventdesk.registrations TO eventdesk_reader;
GRANT SELECT (id,title,venue_id,organizer_id) ON eventdesk.events TO eventdesk_reader;
GRANT SELECT, INSERT, UPDATE, DELETE ON eventdesk.events TO eventdesk_editor;
GRANT INSERT, DELETE ON eventdesk.registrations TO eventdesk_editor;
GRANT USAGE ON SEQUENCE eventdesk.events_id_seq TO eventdesk_editor;
GRANT EXECUTE ON PROCEDURE eventdesk.update_event(integer,text,timestamptz,integer,integer,text),
    eventdesk.register_participant(integer,integer), eventdesk.cancel_registration(integer,integer)
TO eventdesk_editor;
GRANT SELECT (login, app_role), INSERT ON eventdesk.users TO eventdesk_admin;
GRANT SELECT ON eventdesk.event_audit TO eventdesk_admin;
GRANT SELECT ON eventdesk.users TO eventdesk_auth;
