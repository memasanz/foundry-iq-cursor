#!/usr/bin/env python
"""
Test the Databricks managed UC-Functions MCP server for people_catalog.core.

Endpoint:
    https://<workspace>/api/2.0/mcp/functions/people_catalog/core

Auth: a workspace PAT (DATABRICKS_TOKEN) or an OAuth bearer token. For the eventual
Foundry IQ per-user path, the same endpoint is called with a per-user OAuth token so
Unity Catalog permissions apply to the caller.

Reads DATABRICKS_HOST / DATABRICKS_TOKEN from ../.env. Run:
    python test_mcp.py                       # initialize + tools/list
    python test_mcp.py people_by_region      # + call a tool (no args)
    python test_mcp.py people_metrics p_region=EMEA
"""
import os
import sys
import json
import requests
from dotenv import load_dotenv

HERE = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(HERE, "..", ".env"), override=True)

HOST = (os.getenv("DATABRICKS_HOST") or "").rstrip("/")
TOKEN = os.getenv("DATABRICKS_TOKEN")
MCP_URL = f"{HOST}/api/2.0/mcp/functions/people_catalog/core"


class DbxMcp:
    def __init__(self, url, token):
        self.url = url
        self.token = token
        self.session_id = None
        self._id = 0

    def _headers(self):
        h = {
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        }
        if self.session_id:
            h["Mcp-Session-Id"] = self.session_id
        return h

    @staticmethod
    def _parse(text):
        for line in text.splitlines():
            line = line.strip()
            if line.startswith("data:"):
                return json.loads(line[5:].strip())
        text = text.strip()
        return json.loads(text) if text else None

    def _rpc(self, method, params=None, notify=False):
        self._id += 1
        body = {"jsonrpc": "2.0", "method": method}
        if not notify:
            body["id"] = self._id
        if params is not None:
            body["params"] = params
        r = requests.post(self.url, headers=self._headers(), json=body, timeout=120)
        sid = r.headers.get("Mcp-Session-Id")
        if sid:
            self.session_id = sid
        if r.status_code >= 400:
            raise SystemExit(f"[{method}] HTTP {r.status_code}: {r.text[:600]}")
        if notify or not r.text.strip():
            return None
        return self._parse(r.text)

    def initialize(self):
        res = self._rpc("initialize", {
            "protocolVersion": "2025-06-18",
            "capabilities": {},
            "clientInfo": {"name": "dbx-mcp-test", "version": "1.0"},
        })
        self._rpc("notifications/initialized", notify=True)
        return res["result"]["serverInfo"]

    def list_tools(self):
        return self._rpc("tools/list", {})["result"]["tools"]

    def call(self, name, arguments):
        resp = self._rpc("tools/call", {"name": name, "arguments": arguments})
        if "error" in resp:
            raise SystemExit(f"tools/call error: {json.dumps(resp['error'])[:600]}")
        return resp["result"]

    def resolve(self, short_or_full):
        """Managed server names tools as <catalog>__<schema>__<function>; accept either."""
        names = [t["name"] for t in self.list_tools()]
        if short_or_full in names:
            return short_or_full
        matches = [n for n in names if n.split("__")[-1] == short_or_full]
        return matches[0] if matches else short_or_full


def main():
    if not HOST or not TOKEN:
        raise SystemExit("Set DATABRICKS_HOST and DATABRICKS_TOKEN in ../.env")

    c = DbxMcp(MCP_URL, TOKEN)
    print("endpoint  :", MCP_URL)
    print("serverInfo:", c.initialize())
    tools = c.list_tools()
    print(f"tools ({len(tools)}):")
    for t in tools:
        print(f"  - {t['name']}: {t.get('description','')[:80]}")

    if len(sys.argv) > 1:
        name = c.resolve(sys.argv[1])
        args = {}
        for kv in sys.argv[2:]:
            k, _, v = kv.partition("=")
            args[k] = v
        print(f"\ncall {name}({args}):")
        print(json.dumps(c.call(name, args), indent=2)[:1500])


if __name__ == "__main__":
    main()
