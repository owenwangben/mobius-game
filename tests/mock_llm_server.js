// Tiny mock LLM endpoint for tests (no real model, no network). Node only.
//   node tests/mock_llm_server.js   -> http://127.0.0.1:8765
// Path: /<format>/<scenario>/...   format = anthropic | openai
// Scenarios: ok, fenced, badfact, garbage, err500, slow, badintent
// The last request (path, headers, body) is written to build/mock_last_request.json.
const http = require("http");
const fs = require("fs");
const path = require("path");

let rateLimitSeen = false;
const OUT = path.join(__dirname, "..", "build", "mock_last_request.json");

function reply(format, text) {
  if (format === "anthropic") return { content: [{ type: "text", text }] };
  return { choices: [{ message: { role: "assistant", content: text } }] };
}

function modelAnswer(scenario, payload) {
  const claims = payload.allowed_claims || [];
  if (scenario === "garbage") return "I am sorry, as a language model I cannot help with that.";
  if (scenario === "badfact") return JSON.stringify({ text: "I know everything.", cited_facts: ["F_NOT_ALLOWED"], intents: [] });
  if (scenario === "badintent") return JSON.stringify({ text: "Do it.", cited_facts: claims.length ? [claims[0].fact_id] : [], intents: [{ type: "operate", target: "alarm" }] });
  let obj;
  if (claims.length) {
    obj = { text: "[mock] " + claims[0].say, cited_facts: [claims[0].fact_id], intents: [] };
  } else if ((payload.player_says || "").includes("備援")) {
    obj = { text: "我去接備援。", cited_facts: [], intents: [{ type: "operate", target: "backup_switch" }] };
  } else if ((payload.player_says || "").toLowerCase().includes("alarm")) {
    obj = { text: "Pulling the alarm.", cited_facts: [], intents: [{ type: "operate", target: "alarm" }] };
  } else {
    obj = { text: "I can read the ledger, check the CCTV, or try the locker.", cited_facts: [], intents: [] };
  }
  const json = JSON.stringify(obj);
  return scenario === "fenced" ? "Sure!\n```json\n" + json + "\n```" : json;
}

http.createServer((req, res) => {
  let data = "";
  req.on("data", (c) => (data += c));
  req.on("end", () => {
    const parts = req.url.split("/").filter(Boolean);
    const format = parts[0];
    const scenario = parts[1] || "ok";
    let body = {};
    try { body = JSON.parse(data); } catch (e) { /* ignore */ }
    fs.mkdirSync(path.dirname(OUT), { recursive: true });
    fs.writeFileSync(OUT, JSON.stringify({ url: req.url, headers: req.headers, body: body }, null, 2));
    if (scenario === "err500") { res.writeHead(500); res.end("boom"); return; }
    if (scenario === "ratelimit_long") { res.writeHead(429, { "retry-after": "30" }); res.end(JSON.stringify({ error: { message: "Rate limit reached" } })); return; }
    if (scenario === "ratelimit1" && !rateLimitSeen) {
      rateLimitSeen = true;
      res.writeHead(429, { "retry-after": "1" });
      res.end(JSON.stringify({ error: { message: "Rate limit reached, retry shortly" } }));
      return;
    }
    let payload = {};
    try {
      const msgs = format === "anthropic" ? body.messages : body.messages.slice(1);
      payload = JSON.parse(msgs[0].content);
    } catch (e) { /* ignore */ }
    const send = () => {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify(reply(format, modelAnswer(scenario, payload))));
    };
    if (scenario === "slow") setTimeout(send, 6000); else send();
  });
}).listen(8765, "127.0.0.1", () => console.log("mock llm on 8765"));
