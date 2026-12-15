"""Local educational event management web application."""
from contextlib import contextmanager
from datetime import datetime
from hashlib import pbkdf2_hmac
from hmac import compare_digest
from http import HTTPStatus
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit
import argparse
import json
import os
import re
import secrets
import threading
import time

import psycopg
from psycopg import sql
from psycopg.rows import dict_row

ASSETS = Path(__file__).with_name('web')
APP_ROLES = {'reader', 'editor', 'admin'}
LOGIN_PATTERN = re.compile(r'[a-z][a-z0-9_]{2,30}')
ITERATIONS = 600_000
SESSION_SECONDS = 3600
SESSIONS = {}
SESSION_LOCK = threading.Lock()


def password_digest(password, salt):
    return pbkdf2_hmac('sha256', password.encode('utf-8'), bytes.fromhex(salt), ITERATIONS).hex()


@contextmanager
def database(role, actor=None):
    with psycopg.connect(os.environ['EVENTDESK_DSN'], row_factory=dict_row) as connection:
        connection.execute(sql.SQL('SET LOCAL ROLE {}').format(sql.Identifier(f'eventdesk_{role}')))
        connection.execute("SET LOCAL search_path = eventdesk, pg_catalog")
        connection.execute("SET LOCAL TIME ZONE 'Europe/Moscow'")
        if actor is not None:
            connection.execute("SELECT set_config('eventdesk.actor', %s, true)", (actor,))
        yield connection


def add_user(connection, login, password, role):
    if not isinstance(login, str) or not LOGIN_PATTERN.fullmatch(login):
        raise ValueError('Логин: от 3 до 31 строчной латинской буквы, цифры и подчёркивания')
    if not isinstance(role, str) or role not in APP_ROLES:
        raise ValueError('Выберите допустимую роль')
    if not isinstance(password, str) or not 12 <= len(password) <= 128:
        raise ValueError('Пароль должен содержать от 12 до 128 символов')
    salt = secrets.token_hex(16)
    connection.execute('INSERT INTO users(login,password_hash,salt,app_role) VALUES (%s,%s,%s,%s)',
                       (login, password_digest(password, salt), salt, role))


def authenticate(login, password):
    if not isinstance(login, str) or not isinstance(password, str) or len(password) > 128:
        return None
    with database('auth') as connection:
        user = connection.execute('SELECT login,password_hash,salt,app_role FROM users WHERE login=%s',
                                  (login,)).fetchone()
    salt = user['salt'] if user else '0' * 32
    expected = user['password_hash'] if user else '0' * 64
    matches = compare_digest(password_digest(password, salt), expected)
    return {'login': user['login'], 'role': user['app_role']} if user and matches else None


def new_session(user):
    token = secrets.token_urlsafe(32)
    now = time.monotonic()
    with SESSION_LOCK:
        for stale in [key for key, (_, expiry) in SESSIONS.items() if expiry <= now]:
            del SESSIONS[stale]
        SESSIONS[token] = (user, now + SESSION_SECONDS)
    return token


def values(payload):
    title = payload['title']
    if not isinstance(title, str) or not 1 <= len(title.strip()) <= 150:
        raise ValueError('Название должно содержать от 1 до 150 символов')
    status = payload['status']
    if status not in ('planned', 'done', 'cancelled'):
        raise ValueError('Выберите допустимый статус')
    start = datetime.fromisoformat(payload['starts_at'])
    if start.tzinfo is None:
        raise ValueError('Укажите часовой пояс даты')
    return title.strip(), start, int(payload['venue_id']), int(payload['organizer_id']), status


REPORTS = {
    'inner': """SELECT e.title AS "Мероприятие",v.name AS "Площадка",o.name AS "Организатор"
                FROM events e INNER JOIN venues v ON v.id=e.venue_id
                INNER JOIN organizers o ON o.id=e.organizer_id ORDER BY e.id""",
    'left': """SELECT v.name AS "Площадка",e.title AS "Мероприятие"
               FROM venues v LEFT JOIN events e ON e.venue_id=v.id ORDER BY v.id,e.id""",
    'right': """SELECT p.name AS "Участник",e.title AS "Мероприятие"
                FROM registrations r RIGHT JOIN participants p ON r.participant_id=p.id
                LEFT JOIN events e ON e.id=r.event_id ORDER BY p.id,e.id""",
    'load': """SELECT name AS "Площадка",capacity AS "Вместимость",event_count AS "Мероприятия",
               registration_count AS "Регистрации" FROM v_venue_load ORDER BY id""",
}


class APIError(Exception):
    def __init__(self, status, message):
        self.status = status
        super().__init__(message)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.dispatch()

    def do_POST(self):
        self.dispatch()

    def do_PUT(self):
        self.dispatch()

    def do_DELETE(self):
        self.dispatch()

    def response(self, status, body, content_type='application/json; charset=utf-8', cookie=None):
        data = (body if isinstance(body, bytes) else
                json.dumps(body, ensure_ascii=False, default=str).encode('utf-8'))
        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Security-Policy', "default-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        if cookie:
            self.send_header('Set-Cookie', cookie)
        self.end_headers()
        self.wfile.write(data)

    def payload(self):
        if self.headers.get_content_type() != 'application/json':
            raise APIError(415, 'Ожидается JSON')
        size = int(self.headers.get('Content-Length', '0'))
        if not 0 < size <= 8192:
            raise APIError(400, 'Недопустимый размер запроса')
        payload = json.loads(self.rfile.read(size))
        if not isinstance(payload, dict):
            raise APIError(400, 'Ожидается объект JSON')
        return payload

    def token(self):
        cookie = SimpleCookie(self.headers.get('Cookie', ''))
        return cookie['eventdesk'].value if 'eventdesk' in cookie else None

    def user(self):
        with SESSION_LOCK:
            entry = SESSIONS.get(self.token())
        if entry is None or entry[1] <= time.monotonic():
            raise APIError(401, 'Войдите в систему')
        return entry[0]

    def dispatch(self):
        path = urlsplit(self.path)
        host = self.headers.get('Host', '')
        if host not in {f'127.0.0.1:{self.server.server_port}', f'localhost:{self.server.server_port}'}:
            return self.response(400, {'error': 'Используйте локальный адрес приложения'})
        if self.command != 'GET' and self.headers.get('Origin') not in (None, f'http://{host}'):
            return self.response(403, {'error': 'Запросы с других сайтов запрещены'})
        try:
            if self.command == 'GET' and path.path in ('/', '/app.js', '/style.css'):
                name, kind = {'/': ('index.html', 'text/html'), '/app.js': ('app.js', 'text/javascript'),
                              '/style.css': ('style.css', 'text/css')}[path.path]
                return self.response(200, (ASSETS / name).read_bytes(), f'{kind}; charset=utf-8')
            if self.command == 'POST' and path.path == '/api/login':
                data = self.payload()
                user = authenticate(data['login'], data['password'])
                if user is None:
                    raise APIError(401, 'Неверный логин или пароль')
                with SESSION_LOCK:
                    SESSIONS.pop(self.token(), None)
                return self.response(200, user, cookie=f'eventdesk={new_session(user)}; Path=/; HttpOnly; SameSite=Strict; Max-Age=3600')
            user = self.user()
            if self.command == 'GET' and path.path == '/api/session':
                return self.response(200, user)
            if self.command == 'POST' and path.path == '/api/logout':
                with SESSION_LOCK:
                    SESSIONS.pop(self.token(), None)
                return self.response(200, {}, cookie='eventdesk=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0')
            with database(user['role'], user['login']) as connection:
                status, result = self.route(path, user, connection)
            self.response(status, result)
        except APIError as error:
            self.response(error.status, {'error': str(error)})
        except (ValueError, KeyError, TypeError):
            self.response(400, {'error': 'Проверьте значения полей'})
        except psycopg.Error as error:
            messages = {'23505': (409, 'Такая запись уже существует'),
                        '23503': (409, 'Запись связана с другими данными или выбранный справочник устарел'),
                        '42501': (403, 'У вашей роли нет разрешения'),
                        'P0002': (404, 'Запись не найдена'),
                        'P0001': (409, 'Операция недоступна для выбранного мероприятия'),
                        '23514': (400, 'Нарушено ограничение данных')}
            if error.sqlstate not in messages:
                self.log_error('PostgreSQL: %s (%s)', type(error).__name__, error.sqlstate)
            status, message = messages.get(error.sqlstate, (503, 'Ошибка базы данных'))
            self.response(status, {'error': message})

    def route(self, path, user, connection):
        method, endpoint = self.command, path.path
        if method == 'GET':
            return self.read(endpoint, parse_qs(path.query), user, connection)
        if endpoint == '/api/users' and method == 'POST':
            if user['role'] != 'admin':
                raise APIError(403, 'Доступно администратору')
            data = self.payload()
            try:
                add_user(connection, data['login'], data['password'], data['role'])
            except ValueError as error:
                raise APIError(400, str(error)) from error
            return HTTPStatus.CREATED, {}
        if user['role'] == 'reader':
            raise APIError(403, 'Роль «Читатель» может только просматривать данные')
        if endpoint == '/api/events' and method == 'POST':
            row = connection.execute("""INSERT INTO events(title,starts_at,venue_id,organizer_id,status)
                                        VALUES (%s,%s,%s,%s,%s) RETURNING id""", values(self.payload())).fetchone()
            return HTTPStatus.CREATED, row
        match = re.fullmatch(r'/api/events/(\d{1,9})', endpoint)
        if match and method in ('PUT', 'DELETE'):
            event_id = int(match[1])
            if method == 'PUT':
                connection.execute('CALL update_event(%s,%s,%s,%s,%s,%s)',
                                   (event_id, *values(self.payload())))
            elif not connection.execute('DELETE FROM events WHERE id=%s RETURNING id', (event_id,)).fetchone():
                raise APIError(404, 'Мероприятие не найдено')
            return HTTPStatus.OK, {}
        if endpoint == '/api/registrations' and method in ('POST', 'DELETE'):
            data = self.payload()
            query = 'CALL register_participant(%s,%s)' if method == 'POST' else 'CALL cancel_registration(%s,%s)'
            connection.execute(query,(int(data['event_id']), int(data['participant_id'])))
            return HTTPStatus.OK, {}
        raise APIError(404, 'Страница не найдена')

    @staticmethod
    def read(endpoint, query, user, connection):
        if endpoint == '/api/events':
            search = query.get('q', [''])[0][:150]
            return 200, connection.execute("""SELECT * FROM v_events
                WHERE strpos(lower(title),lower(%s)) > 0 OR %s = ''
                ORDER BY starts_at,id LIMIT 300""", (search,search)).fetchall()
        if endpoint == '/api/catalogs':
            return 200, {table: connection.execute(sql.SQL('SELECT id,name FROM {} ORDER BY id').format(sql.Identifier(table))).fetchall()
                         for table in ('venues','organizers','participants')}
        if endpoint == '/api/reports' and query.get('kind', [''])[0] in REPORTS:
            return 200, connection.execute(REPORTS[query['kind'][0]]).fetchall()
        if endpoint in ('/api/users', '/api/audit'):
            if user['role'] != 'admin':
                raise APIError(403, 'Доступно администратору')
            statement = ('SELECT login,app_role FROM users ORDER BY login' if endpoint == '/api/users' else
                         'SELECT event_id,operation,actor,changed_at FROM event_audit ORDER BY id DESC LIMIT 50')
            return 200, connection.execute(statement).fetchall()
        raise APIError(404, 'Страница не найдена')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=8765)
    args = parser.parse_args()
    if 'EVENTDESK_DSN' not in os.environ:
        parser.error('Укажите EVENTDESK_DSN для пользователя eventdesk_service')
    with ThreadingHTTPServer(('127.0.0.1', args.port), Handler) as server:
        print(f'EventDesk: http://127.0.0.1:{server.server_port}', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    main()
