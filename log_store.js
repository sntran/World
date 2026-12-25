// The store of the log of the node: a port program of the VM (BEAM.com,
// "Ports to bindings"). worker.js gives it to the object of the VM as the
// binding LOG_STORE, with the SQLite of the Durable Object, and
// scripts/log-store.mjs runs it on this computer with a file. The other
// side is World.Log.Store. Each event is one line of JSON with its id.
// The arguments:
//
// - open TOKEN: the log with this token (a word that it makes for each
//   open) writes to the store from now. The result is the id of the last
//   event, or 0.
// - check TOKEN: "ok" when the log with this token has the store open,
//   else "other".
// - append TOKEN LENGTH: the lines come on the input, with this length.
//   The result is "ok", or "other" (the store keeps no line) when the log
//   with this token does not have the store open.
// - read AFTER LIMIT: the lines of the events after the id AFTER, at most
//   LIMIT, in the order of their ids.
// - tail COUNT: the id of the event before the last COUNT events, or 0.
//
// An error ends the port with the exit status 1.
//
// The token (plan 0025, D1): the runtime of the edge starts each new VM
// from a memory image of the first VM of its deploy. The log in it has the
// last id of the image, and the store has the events of the VMs after
// that one. The object of the new VM is new too, so no token has its store
// open: the log sees it before its first event, and opens the store again.
import { read } from './order_store.js';

const text = (value) => new Response(value).body;

const count = (value, name) => {
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n < 0) throw new Error(`not a ${name}: ${value}`);
  return n;
};

// The table of the events in the SQLite of a Durable Object
// (ctx.storage.sql): append(rows), after(id, limit), before(count),
// last(). The token of the log that has the store open is only in the
// memory of the object: opener() gives it, open(token) keeps it.
export const sqlTable = (sql) => {
  sql.exec('CREATE TABLE IF NOT EXISTS log (id INTEGER PRIMARY KEY, line TEXT NOT NULL)');
  let token = null;
  return {
    opener: () => token,
    open(t) {
      token = t;
    },
    append(rows) {
      for (const { id, line } of rows) sql.exec('INSERT OR REPLACE INTO log (id, line) VALUES (?, ?)', id, line);
    },
    after(id, limit) {
      return sql.exec('SELECT line FROM log WHERE id > ? ORDER BY id LIMIT ?', id, limit).toArray().map((r) => r.line);
    },
    before(count) {
      return sql.exec('SELECT id FROM log ORDER BY id DESC LIMIT 1 OFFSET ?', count).toArray()[0]?.id ?? 0;
    },
    last() {
      return sql.exec('SELECT MAX(id) AS id FROM log').one().id ?? 0;
    },
  };
};

// table: the table of the events (sqlTable, or a file on this computer).
export const logStore = (table) => ({
  async port(stdin, { argv: [op, ...args] }) {
    if (op === 'open' && args.length === 1) {
      await table.open(args[0]);
      return text(`${await table.last()}\n`);
    }
    if (op === 'check' && args.length === 1) return text((await table.opener()) === args[0] ? 'ok\n' : 'other\n');
    if (op === 'append' && args.length === 2) {
      const lines = new TextDecoder().decode(await read(stdin, count(args[1], 'length'))).split('\n').filter(Boolean);
      if ((await table.opener()) !== args[0]) return text('other\n');
      await table.append(lines.map((line) => ({ id: count(JSON.parse(line).id, 'id'), line })));
      return text('ok\n');
    }
    if (op === 'read' && args.length === 2) {
      return text((await table.after(count(args[0], 'id'), count(args[1], 'limit'))).map((l) => `${l}\n`).join(''));
    }
    if (op === 'tail' && args.length === 1) return text(`${await table.before(count(args[0], 'count'))}\n`);
    throw new Error(`not an operation of the log: ${[op, ...args].join(' ')}`);
  },
});
