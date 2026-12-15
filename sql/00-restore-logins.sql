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


