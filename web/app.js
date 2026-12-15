'use strict';
const byId = id => document.getElementById(id);
const statuses = {planned:'Запланировано',done:'Проведено',cancelled:'Отменено'};
const roles = {reader:'Читатель',editor:'Редактор',admin:'Администратор'};
const dateFormat = new Intl.DateTimeFormat('ru-RU',{dateStyle:'short',timeStyle:'short',timeZone:'Europe/Moscow'});
let user;
let catalogs;
let editing;
const writable = () => user.role !== 'reader';

async function api(path, method = 'GET', body) {
  const options = {method};
  if (body !== undefined) {
    options.headers = {'Content-Type':'application/json'};
    options.body = JSON.stringify(body);
  }
  const response = await fetch('/api/' + path, options);
  const data = await response.json();
  if (!response.ok) throw new Error(data.error);
  return data;
}

function message(text, error = false) {
  const box = byId('message');
  box.textContent = text;
  box.hidden = !text;
  box.classList.toggle('error', error);
}

function node(tag, value) {
  const element = document.createElement(tag);
  if (value !== undefined) element.textContent = value ?? '—';
  return element;
}

function table(container, headers, rows) {
  if (!rows.length) {
    container.replaceChildren(node('p','Записей нет.'));
    return;
  }
  const result = node('table');
  const head = result.createTHead().insertRow();
  for (const header of headers) head.append(node('th',header));
  const body = result.createTBody();
  for (const row of rows) {
    const target = body.insertRow();
    for (const value of row) {
      const cell = target.insertCell();
      if (value instanceof Node) cell.append(value);
      else cell.textContent = value ?? '—';
    }
  }
  container.replaceChildren(result);
}

function options(select, rows, key = 'name') {
  select.replaceChildren(...rows.map(row => {
    const option = node('option',row[key]);
    option.value = row.id;
    return option;
  }));
}

function eventActions(event) {
  const actions = node('div');
  const edit = node('button','Изменить');
  edit.className = 'secondary';
  edit.onclick = () => openEditor(event);
  const remove = node('button','Удалить');
  remove.className = 'danger';
  remove.onclick = () => run(async () => {
    if (!confirm('Удалить мероприятие и связанные регистрации?')) return;
    await api('events/' + event.id,'DELETE');
    await events();
    message('Мероприятие удалено');
  });
  actions.append(edit,remove);
  return actions;
}

async function events() {
  const query = byId('search').elements.q.value;
  const rows = await api('events?q=' + encodeURIComponent(query));
  const headers = ['Название','Дата и время (МСК)','Площадка','Организатор','Статус'];
  if (writable()) headers.push('Действия');
  table(byId('events-table'),headers,rows.map(event => {
    const cols = [event.title,dateFormat.format(new Date(event.starts_at)),event.venue,event.organizer,statuses[event.status]];
    if (writable()) cols.push(eventActions(event));
    return cols;
  }));
  options(byId('registration').elements.event_id, rows,'title');
}

function openEditor(event) {
  editing = event?.id;
  const form = byId('event-form');
  form.reset();
  byId('editor-title').textContent = event ? 'Редактирование мероприятия' : 'Новое мероприятие';
  byId('editor-message').textContent = '';
  if (event) {
    for (const field of ['title','venue_id','organizer_id','status']) form.elements[field].value = event[field];
    form.elements.starts_at.value = event.starts_at.replace(' ','T').slice(0,16);
  }
  byId('event-dialog').showModal();
}

async function reports() {
  const rows = await api('reports?kind=' + byId('report-select').value);
  table(byId('report-table'),Object.keys(rows[0] ?? {}),rows.map(Object.values));
}

async function admin() {
  const [accounts,audit] = await Promise.all([api('users'),api('audit')]);
  table(byId('user-table'),['Логин','Роль'],accounts.map(account => [account.login,roles[account.app_role]]));
  table(byId('audit-table'),['ID','Операция','Пользователь','Время (МСК)'],
    audit.map(entry => [entry.event_id,entry.operation,entry.actor,dateFormat.format(new Date(entry.changed_at))]));
}

async function panel(name) {
  const loaders = {events,reports,admin};
  for (const section of Object.keys(loaders)) byId(section).hidden = section !== name;
  for (const button of document.querySelectorAll('nav button')) button.setAttribute('aria-pressed',String(button.dataset.panel === name));
  await loaders[name]();
}

async function enter(account) {
  user = account;
  byId('account-name').textContent = account.login + ' · ' + roles[account.role];
  for (const id of ['account','workspace']) byId(id).hidden = false;
  byId('login-view').hidden = true;
  byId('admin-tab').hidden = account.role !== 'admin';
  byId('add-event').hidden = !writable();
  byId('registration').hidden = !writable();
  catalogs = await api('catalogs');
  options(byId('event-form').elements.venue_id,catalogs.venues);
  options(byId('event-form').elements.organizer_id,catalogs.organizers);
  options(byId('registration').elements.participant_id,catalogs.participants);
  await panel('events');
}

async function run(action) {
  message('');
  try { await action(); } catch (error) { message(error.message,true); }
}

function handle(formId, action) {
  byId(formId).onsubmit = event => {
    event.preventDefault();
    const data = Object.fromEntries(new FormData(event.currentTarget));
    run(() => action(data,event.submitter));
  };
}

handle('login',async data => {const account = await api('login','POST',data);byId('login').reset();await enter(account);});
handle('search',events);
handle('registration',async (data, button) => {
  const adding = button?.value !== 'cancel';
  await api('registrations',adding ? 'POST' : 'DELETE',data);
  message(adding ? 'Участник зарегистрирован' : 'Регистрация отменена');
});
handle('event-form',async data => {
  try {
    data.starts_at += ':00+03:00';
    await api(editing ? 'events/' + editing : 'events',editing ? 'PUT' : 'POST',data);
    byId('event-dialog').close();
    await events();
    message('Мероприятие сохранено');
  } catch (error) { byId('editor-message').textContent = error.message; }
});
handle('add-user',async data => {
  await api('users','POST',data);
  byId('add-user').reset();
  await admin();
  message('Пользователь создан');
});
byId('logout').onclick = () => run(async () => {
  await api('logout','POST');
  user = undefined;
  byId('workspace').hidden = true;
  byId('account').hidden = true;
  byId('login-view').hidden = false;
});
byId('add-event').onclick = () => openEditor();
byId('close-editor').onclick = () => byId('event-dialog').close();
byId('report-select').onchange = () => run(reports);
for (const button of document.querySelectorAll('nav button')) button.onclick = () => run(() => panel(button.dataset.panel));
api('session').then(enter).catch(() => {});
