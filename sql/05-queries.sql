SET search_path = eventdesk, pg_catalog;

SELECT e.title,v.name AS venue
FROM events e INNER JOIN venues v ON v.id=e.venue_id ORDER BY e.id;

-- INNER JOIN: only events with matching venue and organizer.
SELECT e.id,e.title,v.name AS venue,o.name AS organizer
FROM events e INNER JOIN venues v ON v.id=e.venue_id
INNER JOIN organizers o ON o.id=e.organizer_id ORDER BY e.id;

-- LEFT JOIN: also shows a venue with no events.
SELECT v.name AS venue,e.title
FROM venues v LEFT JOIN events e ON e.venue_id=v.id ORDER BY v.id,e.id;

-- RIGHT JOIN: also shows a participant without a registration.
SELECT p.name AS participant,e.title
FROM registrations r RIGHT JOIN participants p ON r.participant_id=p.id
LEFT JOIN events e ON e.id=r.event_id ORDER BY p.id,e.id;

SELECT v.name, count(*) AS event_count
FROM venues v INNER JOIN events e ON e.venue_id=v.id
GROUP BY v.id,v.name HAVING count(*) >= 2 ORDER BY v.id;
