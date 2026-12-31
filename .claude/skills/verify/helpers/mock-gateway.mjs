#!/usr/bin/env node
// Local OpenAI-compatible /v1/models endpoint for kit config verification.
// Usage: node .claude/skills/verify/helpers/mock-gateway.mjs [--pid-file FILE]
// Prints {"url":"http://127.0.0.1:<port>/v1"} on stdout once listening.
// Env: MOCK_MODEL_ID (default example/model-a), MOCK_API_KEY (default placeholder),
//      MOCK_GATEWAY_LOG (JSONL request log path).
import http from 'node:http';
import fs from 'node:fs';

const args = process.argv.slice(2);
let pidFile = '';
for (let i = 0; i < args.length; i += 1) {
  if (args[i] === '--pid-file' && args[i + 1]) {
    pidFile = args[i + 1];
    i += 1;
  }
}

const modelId = process.env.MOCK_MODEL_ID || 'example/model-a';
const apiKey = process.env.MOCK_API_KEY || 'placeholder';
const logFile = process.env.MOCK_GATEWAY_LOG || '';
const expectedAuth = `Bearer ${apiKey}`;

function logRequest(entry) {
  if (!logFile) return;
  try {
    fs.appendFileSync(logFile, `${JSON.stringify(entry)}\n`);
  } catch {
    // request logging is best effort
  }
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  const auth = req.headers.authorization || '';
  const authMatches = auth === expectedAuth;
  if (req.method === 'GET' && url.pathname === '/v1/models') {
    if (!authMatches) {
      logRequest({ method: req.method, path: url.pathname, authMatches, status: 401 });
      res.writeHead(401, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: { message: 'unauthorized' } }));
      return;
    }
    logRequest({ method: req.method, path: url.pathname, authMatches, status: 200 });
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(
      JSON.stringify({
        object: 'list',
        data: [
          {
            id: modelId,
            object: 'model',
            context_length: 1048576,
            max_completion_tokens: 393216,
            supports_reasoning: true,
          },
        ],
      }),
    );
    return;
  }
  logRequest({ method: req.method, path: url.pathname, authMatches, status: 404 });
  res.writeHead(404, { 'content-type': 'application/json' });
  res.end(JSON.stringify({ error: { message: 'not found' } }));
});

server.listen(0, '127.0.0.1', () => {
  const { port } = server.address();
  if (pidFile) {
    try {
      fs.writeFileSync(pidFile, `${process.pid}\n`);
    } catch {
      // best effort
    }
  }
  process.stdout.write(`${JSON.stringify({ url: `http://127.0.0.1:${port}/v1`, pid: process.pid })}\n`);
});

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 500).unref();
  });
}
