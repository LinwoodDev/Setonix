import assert from "node:assert/strict";
import { once } from "node:events";
import { createServer } from "node:http";
import { test } from "node:test";
import bundled from "../src/data/servers.json" with { type: "json" };
import { loadServers } from "../src/scripts/servers/list.ts";

const healthy = { address: "play.example.test:28006/rooms", secure: true };

async function serve(t, routes) {
  const server = createServer((req, res) => routes[req.url](res));
  const listening = once(server, "listening");
  server.listen(0, "127.0.0.1");
  await listening;
  t.after(() => {
    server.close();
    server.closeAllConnections();
  });
  t.mock.method(console, "warn", () => {});
  return `http://127.0.0.1:${server.address().port}`;
}

function sendList(res, servers) {
  res.setHeader("Content-Type", "application/json");
  res.end(JSON.stringify({ servers }));
}

test("keeps bundled entries and a healthy mirror when another source fails", async (t) => {
  const origin = await serve(t, {
    "/disconnected": (res) => res.destroy(),
    "/unavailable": (res) => res.writeHead(503).end(),
    "/healthy": (res) => sendList(res, [healthy]),
  });

  const entries = await loadServers([
    `${origin}/disconnected`,
    `${origin}/unavailable`,
    ` ${origin}/healthy `,
    " ",
  ]);
  assert.deepEqual(entries, [...bundled, { ...healthy, remote: true }]);
});

test("skips invalid lists and entries without stripping valid metadata", async (t) => {
  const entry = {
    ...healthy,
    name: "Weekly game",
    thumbnail: "/thumbnails/table.webp",
    status: { currentPlayers: 3, maxPlayers: null, hasThumbnail: true },
  };
  const origin = await serve(t, {
    "/invalid-json": (res) => res.end("{"),
    "/null": (res) => res.end("null"),
    "/invalid-shape": (res) => sendList(res, {}),
    "/mixed": (res) =>
      sendList(res, [
        null,
        { address: "https://bad.example.test" },
        { address: "bad.example.test", secure: "false" },
        { ...entry, remote: false },
      ]),
  });

  const entries = await loadServers([
    `${origin}/invalid-json`,
    `${origin}/null`,
    `${origin}/invalid-shape`,
    `${origin}/mixed`,
  ]);
  assert.deepEqual(entries, [...bundled, { ...entry, remote: true }]);
});

test("times out stalled connections and response bodies", { timeout: 4_000 }, async (t) => {
  const requests = new Set();
  const origin = await serve(t, {
    "/no-headers": () => {
      requests.add("headers");
    },
    "/partial-body": (res) => {
      requests.add("body");
      res.write('{"servers":');
    },
    "/healthy": (res) => sendList(res, [healthy]),
  });

  const entries = await loadServers(
    [`${origin}/no-headers`, `${origin}/partial-body`, `${origin}/healthy`],
    750,
  );
  assert.deepEqual(requests, new Set(["headers", "body"]));
  assert.deepEqual(entries, [...bundled, { ...healthy, remote: true }]);
});

test("a failed source can recover on the next request", async (t) => {
  let requests = 0;
  const origin = await serve(t, {
    "/recovering": (res) => sendList(res, ++requests === 1 ? [null] : [healthy]),
  });
  const url = `${origin}/recovering`;

  assert.deepEqual(await loadServers([url]), bundled);
  const expected = [...bundled, { ...healthy, remote: true }];
  assert.deepEqual(await loadServers([url]), expected);
  assert.deepEqual(await loadServers([url]), expected);
  assert.equal(requests, 2);
});
