"""Create a first administrator and, optionally, two synthetic demo accounts."""
import argparse
import getpass
import os
import secrets

import psycopg

from app import add_user


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--demo', action='store_true')
    parser.add_argument('--reset-demo', action='store_true', help='replace only the three named demo accounts')
    args = parser.parse_args()
    if args.reset_demo and not args.demo:
        parser.error('--reset-demo requires --demo')
    accounts = [('admin', secrets.token_urlsafe(18) if args.demo else getpass.getpass('Пароль admin: '), 'admin')]
    if args.demo:
        accounts += [(role, secrets.token_urlsafe(18), role) for role in ('editor', 'reader')]
    with psycopg.connect(os.environ['EVENTDESK_OWNER_DSN']) as conn:
        conn.execute('SET LOCAL search_path = eventdesk, pg_catalog')
        for login, password, role in accounts:
            if args.reset_demo:
                conn.execute('DELETE FROM users WHERE login=%s AND app_role=%s', (login,role))
            add_user(conn, login, password, role)
    if args.demo:
        for login, password, _ in accounts:
            print(f'{login}: {password}')


if __name__ == '__main__':
    main()
