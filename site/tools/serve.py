"""Serves site/ on this Mac: python3 tools/serve.py [PORT]

Python's own `-m http.server` lets five connections wait and refuses the rest, and the page asks for more
than that at once, so clips went missing.
"""
import functools
import http.server
import pathlib
import sys


class Server(http.server.ThreadingHTTPServer):
    request_queue_size = 128


site = pathlib.Path(__file__).resolve().parent.parent / "site"
port = int(sys.argv[1]) if len(sys.argv) > 1 else 4391
Server(("127.0.0.1", port), functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(site))).serve_forever()
