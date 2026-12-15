# EventDesk

Учебный проект по теме № 25 «Автоматизация учёта проведения мероприятий». Данные демонстрационные. Приложение ведёт список мероприятий, регистрации участников и журнал изменений.

## Установка и запуск

Понадобятся PostgreSQL 17 или новее, Python 3.12 или новее и клиент `psql`. Команды ниже запускаются в PowerShell в корне проекта.

```powershell
python -m pip install -r requirements.txt
createdb -U postgres eventdesk
psql -X -v ON_ERROR_STOP=1 -U postgres -d eventdesk -f sql/01-schema.sql -f sql/02-objects.sql -f sql/03-roles.sql -f sql/04-data.sql
psql -X -U postgres -d eventdesk -c '\password eventdesk_service'
```

Для первого входа задайте адрес подключения с правами владельца и запустите `python bootstrap.py`. Команда создаёт пользователя `admin` с паролем, который вы введёте. На свежей базе вариант `python bootstrap.py --demo` создаёт три учебные учётные записи и выводит сгенерированные пароли. Храните секреты подключения локально.

```powershell
$env:EVENTDESK_OWNER_DSN = 'host=127.0.0.1 dbname=eventdesk user=postgres'
python bootstrap.py --demo
$env:EVENTDESK_DSN = 'host=127.0.0.1 dbname=eventdesk user=eventdesk_service'
python app.py
```

Если PostgreSQL запрашивает пароль, используйте локальный файл `pgpass.conf` или добавьте свой пароль к строке подключения текущего процесса. Откройте http://127.0.0.1:8765. Приложение рассчитано на учебный запуск на одном компьютере.

- Читатель открывает мероприятия и отчёты.
- Редактор также изменяет мероприятия и управляет регистрациями.
- Администратор дополнительно создаёт учётные записи и просматривает аудит.

## Восстановление демонстрационной базы

`sql/dump_final.sql` содержит структуру и сгенерированные данные. Создайте пустую БД, подготовьте роли через `sql/00-restore-logins.sql`, затем выполните дамп командой `psql -X -v ON_ERROR_STOP=1 -U postgres -d eventdesk_restore -f sql/dump_final.sql`.

Для входа в восстановленную базу задайте пароль служебного пользователя `eventdesk_service` командой `\password` в psql. На отдельной восстановленной учебной базе выполните `python bootstrap.py --demo --reset-demo`, указав её в `EVENTDESK_OWNER_DSN`. Команда заменяет пароли только демонстрационных логинов `admin`, `editor` и `reader`.

`sql/05-queries.sql` содержит примеры INNER, LEFT и RIGHT JOIN и агрегатный отчёт. SQL-дамп и репозиторий не содержат документов практики или подписей.
