"""Local mock of the EntradeX endpoints for exercising the CLI's HTTP path.

Run:  python3 tests/mock_server.py 8765
Then: ENTRADEX_BASE_URL_OVERRIDE=http://127.0.0.1:8765 ENTRADEX_HOME=/tmp/edx \
      ENTRADEX_USERNAME=demo ENTRADEX_PASSWORD=demo ./zig-out/bin/entradex login
"""
import base64
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse


def b64(d):
    return base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")


TOKEN = f"{b64({'alg': 'none'})}.{b64({'sub': 'demo', 'exp': int(time.time()) + 8 * 3600})}.sig"
LOG = []


class Handler(BaseHTTPRequestHandler):
    def _send(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = json.loads(self.rfile.read(length) or b"{}")
        LOG.append(("POST", self.path, self.headers.get("Content-Type")))
        if self.path == "/auth-service/login":
            if body.get("username") == "demo" and body.get("password") == "demo":
                return self._send(200, {"token": TOKEN})
            return self._send(401, {"message": "invalid credentials"})
        self._send(405, {"message": "only login may POST"})

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        auth = self.headers.get("Authorization", "")
        LOG.append(("GET", self.path, auth[:7]))
        if u.path == "/__log":
            return self._send(200, LOG)
        if auth != f"Bearer {TOKEN}":
            return self._send(401, {"message": "unauthorized"})
        if u.path == "/order-service/accounts":
            return self._send(200, {"accounts": [{"id": "0001000001", "accountTypeName": "Thường"}]})
        if u.path == "/deal-service/deals":
            return self._send(200, {"deals": [{"symbol": "DSE", "accountNo": q["accountNo"][0], "breakEvenPrice": 16448}]})
        if u.path.startswith("/order-service/account-balances/"):
            return self._send(200, {"totalCash": 11626377, "account": u.path.rsplit("/", 1)[1]})
        if u.path == "/asset-service/customer-asset-history":
            return self._send(200, {"echo": {k: v[0] for k, v in q.items()}})
        if u.path == "/user-service/api/me":
            return self._send(200, {"name": "Demo", "custodyCode": "064C000000"})
        if u.path.startswith("/trade-analytics/fee-statistics/"):
            return self._send(200, {"custodyCode": u.path.rsplit("/", 1)[1], "totalFeeAmount": 1234567})
        if u.path in (
            "/trade-analytics-api/api/v1/trade-analytics/efficiency-statistics-stock",
            "/deal-service/system-config",
            "/derivative-core/deals",
            "/derivative-report-service/report",
        ):
            return self._send(200, {"path": u.path, "echo": {k: v[0] for k, v in q.items()}})
        return self._send(404, {"message": "not found", "path": u.path})


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    HTTPServer(("127.0.0.1", port), Handler).serve_forever()
