"""Serves site/ on this Mac: python3 tools/serve.py [PORT]

Python's own `-m http.server` lets five connections wait and refuses the rest, and the page asks for more
than that at once, so clips went missing. A page is asked for without its .html, as on Cloudflare.
"""
import functools
import http.server
import pathlib
import sys
import urllib.parse

site = pathlib.Path(__file__).resolve().parent.parent / "site"


class Server(http.server.ThreadingHTTPServer):
    request_queue_size = 128


class Handler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        name = urllib.parse.unquote(path.partition("?")[0]).strip("/")
        page = (site / (name + ".html")).resolve()
        return str(page) if name and page.is_file() and site in page.parents else super().translate_path(path)


port = int(sys.argv[1]) if len(sys.argv) > 1 else 4391
Server(("127.0.0.1", port), functools.partial(Handler, directory=str(site))).serve_forever()
