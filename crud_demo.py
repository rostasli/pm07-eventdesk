"""Reproduce the four CRUD commands on stage 1 schema, then roll back."""
import os
import psycopg

with psycopg.connect(os.environ['EVENTDESK_OWNER_DSN']) as conn:
    conn.execute("SET LOCAL search_path=eventdesk,pg_catalog")
    event_id = conn.execute("""INSERT INTO events(title,starts_at,venue_id,organizer_id)
                            VALUES (%s,%s,%s,%s) RETURNING id""",
                            ('CRUD: тест','2026-11-25 12:00+03',1,1)).fetchone()[0]
    print('CREATE',event_id)
    print('READ',conn.execute("SELECT title FROM events WHERE id=%s",(event_id,)).fetchone())
    print('UPDATE',conn.execute("UPDATE events SET title=%s WHERE id=%s RETURNING title",
                               ('CRUD: изменено',event_id)).fetchone())
    print('DELETE',conn.execute("DELETE FROM events WHERE id=%s RETURNING id",(event_id,)).fetchone())
    conn.rollback()
