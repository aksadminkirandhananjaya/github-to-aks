const http = require("node:http");

const TITLE = "Fresh from the Orchard!";
const COMMIT = process.env.COMMIT_SHA || "local";

const server = http.createServer((req, res) => {
    if (req.url === "/healthz") {
        res.writeHead(200, { "Content-Type": "text/plain" });
        return res.end("ok");
    }
    if (req.url !== "/") {
        res.writeHead(404, { "Content-Type": "text/plain" });
        return res.end("not found");
    }
    res.writeHead(200, { "Content-Type": "text/html" });
    res.end(`<h1>${TITLE}</h1><p>Commit: ${COMMIT.slice(0, 7)}</p>`);
});

if (require.main === module) {
    server.listen(8080, () => console.log("Listening on 8080"));
}

module.exports = server;