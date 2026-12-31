"""Keeps marks and the release setting in one JSON document.

Every server must see the same data, so in Azure the document is a storage blob.
On your own computer it is a file.
"""
import json
import os
import threading
import urllib.error
import urllib.request
from pathlib import Path

from .data import starting_state


class FileStore:
    def __init__(self, path):
        self.path = Path(path)
        self.lock = threading.Lock()

    def load(self):
        return json.loads(self.path.read_text()) if self.path.exists() else starting_state()

    def update(self, change):
        with self.lock:
            state = self.load()
            change(state)
            draft = self.path.with_suffix(f".{os.getpid()}.tmp")
            draft.write_text(json.dumps(state))
            draft.replace(self.path)  # readers never see a half-written file


class BlobStore:
    """url is a blob address that includes a SAS token, so it is a secret."""

    def __init__(self, url):
        self.url = url

    def _read(self):
        try:
            with urllib.request.urlopen(self.url, timeout=5) as reply:
                return json.load(reply), {"If-Match": reply.headers["ETag"]}
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
            return starting_state(), {"If-None-Match": "*"}

    def load(self):
        return self._read()[0]

    def update(self, change):
        for _ in range(5):
            state, condition = self._read()
            change(state)
            request = urllib.request.Request(
                self.url, json.dumps(state).encode(), method="PUT",
                headers={"x-ms-blob-type": "BlockBlob", "Content-Type": "application/json", **condition})
            try:
                urllib.request.urlopen(request, timeout=5).close()
                return
            except urllib.error.HTTPError as error:
                if error.code not in (409, 412):  # another server saved first, so try again
                    raise
        raise RuntimeError("Could not save: the data kept changing")
