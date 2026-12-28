from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
import os, webbrowser

root = Path(__file__).resolve().parent
os.chdir(root)
url = "http://127.0.0.1:8899"
print("阿隅的账本预览已启动：", url)
webbrowser.open(url)
ThreadingHTTPServer(("127.0.0.1", 8899), SimpleHTTPRequestHandler).serve_forever()
