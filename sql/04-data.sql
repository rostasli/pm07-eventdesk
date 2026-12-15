SET search_path = eventdesk, pg_catalog;

INSERT INTO venues(name,capacity) VALUES ('Большой зал',80), ('Медиацентр',24), ('Учебная аудитория',16);
INSERT INTO organizers(name) VALUES ('Учебный отдел'), ('Проектная лаборатория'), ('Студенческий клуб');
INSERT INTO participants(name,email) VALUES
('Участник 01','participant01@example.invalid'), ('Участник 02','participant02@example.invalid'),
('Участник 03','participant03@example.invalid'), ('Участник 04','participant04@example.invalid');
INSERT INTO events(title,starts_at,venue_id,organizer_id,status) VALUES
('День открытых дверей','2026-11-02 12:00+03',1,1,'planned'),
('Мастер-класс по базам данных','2026-11-12 15:30+03',2,2,'planned'),
('Проектная конференция','2026-11-20 11:00+03',1,1,'done');
INSERT INTO registrations(event_id,participant_id) VALUES (1,1),(1,2),(2,2),(3,3);
