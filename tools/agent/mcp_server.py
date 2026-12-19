"""A minimal MCP server (stdio, newline-delimited JSON-RPC 2.0) over tools.py.

It adds no capability of its own: every tool is a function of the registry in
tools.py, the same ones the command line uses. It speaks only on stdin/stdout,
opens no port, and runs no command that is not in the registry.

Use it from Claude Code with the entry in tools/agent/mcp.example.json.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tools  # noqa: E402

PROTOCOL = "2024-11-05"


def schema(params):
    props = {n: {"type": p["type"], "description": p["description"]} for n, p in params.items()}
    return {"type": "object", "properties": props, "required": [n for n, p in params.items() if p["required"]]}


def handle(msg):
    method, mid = msg.get("method"), msg.get("id")
    if method == "initialize":
        ver = (msg.get("params") or {}).get("protocolVersion") or PROTOCOL
        return {"jsonrpc": "2.0", "id": mid, "result": {
            "protocolVersion": ver, "capabilities": {"tools": {}},
            "serverInfo": {"name": "re4-agent", "version": "0.1"}}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": mid, "result": {"tools": [
            {"name": n, "description": d, "inputSchema": schema(p)} for n, (_, d, p) in tools.TOOLS.items()]}}
    if method == "tools/call":
        params = msg.get("params") or {}
        result = tools.call(params.get("name"), params.get("arguments") or {})
        return {"jsonrpc": "2.0", "id": mid, "result": {
            "content": [{"type": "text", "text": json.dumps(result, ensure_ascii=False, indent=1)}],
            "isError": not result.get("ok", False)}}
    if method == "ping":
        return {"jsonrpc": "2.0", "id": mid, "result": {}}
    if mid is None:
        return None             # a notification: no answer
    return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "unknown method " + str(method)}}


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            reply = handle(json.loads(line))
        except Exception as e:
            reply = {"jsonrpc": "2.0", "id": None, "error": {"code": -32603, "message": str(e)}}
        if reply is not None:
            sys.stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
