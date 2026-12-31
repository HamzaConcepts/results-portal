import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

from app.store import BlobStore


@pytest.fixture
def blob():
    """A stand-in for Azure Blob Storage that honours the same version checks."""
    saved = {"body": None, "version": 0}

    class Handler(BaseHTTPRequestHandler):
        def reply(self, code, body=b""):
            self.send_response(code)
            self.send_header("ETag", f'"{saved["version"]}"')
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            self.reply(404) if saved["body"] is None else self.reply(200, saved["body"])

        def do_PUT(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            if saved["body"] is None:
                allowed = self.headers["If-None-Match"] == "*"
            else:
                allowed = self.headers["If-Match"] == f'"{saved["version"]}"'
            if not allowed or self.headers["x-ms-blob-type"] != "BlockBlob":
                return self.reply(412)
            saved.update(body=body, version=saved["version"] + 1)
            self.reply(201)

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_port}/state?sig=x"
    server.shutdown()


def test_two_servers_share_the_same_data(blob):
    BlobStore(blob).update(lambda state: state.update(override="open"))
    assert BlobStore(blob).load()["override"] == "open"


def test_a_clash_between_servers_loses_nothing(blob):
    first, second = BlobStore(blob), BlobStore(blob)
    first.update(lambda state: state.update(override="open"))
    attempts = []

    def change(state):
        if not attempts:  # the second server saves while the first is still working
            second.update(lambda other: other["marks"]["S1001"].update(CS301=90))
        attempts.append(1)
        state["marks"]["S1002"]["CS301"] = 80

    first.update(change)
    marks = second.load()["marks"]
    assert len(attempts) == 2
    assert (marks["S1001"]["CS301"], marks["S1002"]["CS301"]) == (90, 80)
