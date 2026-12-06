"""Assemble the public account-deletion site from the Flutter logo and web files."""
import base64
import hashlib
import json
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
settings = {}
for line in (root / ".env").read_text().splitlines():
    if line.lstrip().startswith("#") or "=" not in line:
        continue
    name, value = line.split("=", 1)
    settings[name.strip()] = value.strip().strip("'\"")

url = settings["SUPABASE_URL"].rstrip("/")
key = settings["SUPABASE_PUBLISHABLE_KEY"]
if not re.fullmatch(r"https://[a-z0-9]+\.supabase\.co", url):
    raise SystemExit("Use the HTTPS Supabase project URL.")
if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", key):
    try:
        payload = key.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        if claims.get("role") != "anon":
            raise ValueError()
    except (IndexError, ValueError):
        raise SystemExit("Only a publishable key or legacy anon key may be bundled.") from None

site = root / "build" / "account-deletion-site"
route = site / "privasi-akun"
route.mkdir(exist_ok=True, parents=True)
source = root / "docs" / "privasi-akun"
html = (source / "index.html").read_text()
config = json.dumps({
    "endpoint": url + "/functions/v1/delete-account",
    "publishableKey": key,
}).replace("<", "\\u003c")
html = html.replace("null /* BUILD_PUBLIC_CONFIG */", f"Promise.resolve({config})", 1)
css = html.split("<style>", 1)[1].split("</style>", 1)[0]
script = html.split("<script>", 1)[1].split("</script>", 1)[0]
logo = base64.b64encode((root / "assets" / "images" / "app_logo.png").read_bytes()).decode()

def csp_hash(content):
    digest = hashlib.sha256(content.encode()).digest()
    return "'sha256-" + base64.b64encode(digest).decode() + "'"

html = html.replace("script-src 'self'", "script-src " + csp_hash(script))
html = html.replace("style-src 'self'", "style-src " + csp_hash(css))
html = html.replace("img-src 'self'", "img-src data:")
html = html.replace("https://mvbntwqjvdvzgcblmqug.supabase.co", url)
html = html.replace('src="logo.png"', f'src="data:image/png;base64,{logo}"')
(route / "index.html").write_text(html)
print(site)
