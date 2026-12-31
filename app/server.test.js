const test = require("node:test");
const assert = require("node:assert");
const server = require("./server");

test("home page and health check return 200", async () => {
    await new Promise((resolve) => server.listen(0, resolve));
    const base = `http://127.0.0.1:${server.address().port}`;

    const home = await fetch(base);
    assert.strictEqual(home.status, 200);
    assert.match(await home.text(), /Fresh from the Orchard/);

    const health = await fetch(`${base}/healthz`);
    assert.strictEqual(health.status, 200);

    const missing = await fetch(`${base}/health`);
    assert.strictEqual(missing.status, 404);

    server.close();
});