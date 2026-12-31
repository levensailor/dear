"""Render store layouts from the site's demo captures using local Chrome."""
import pathlib
import subprocess
import tempfile

here = pathlib.Path(__file__).resolve().parent
assets = here.parents[1] / "site/src/assets/screenshots"
chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

for platform, width, height, title in [
    ("iphone", 1320, 2868, "Keep your favorites<br>one tap away"),
    ("mac", 2560, 1600, "Write in Markdown with your library in view"),
]:
    phone = platform == "iphone"
    for mode in ["light", "dark"]:
        source = assets / f"{platform}-{mode}.png"
        target = here / source.name
        bg, ink = ("#fff2e7", "#271d32") if mode == "light" else ("#151426", "#f5eeff")
        with tempfile.TemporaryDirectory() as tmp:
            page = pathlib.Path(tmp) / "index.html"
            page.write_text(f"""<!doctype html><meta charset="utf-8">
<style>
body {{margin:0; background:{bg}; color:{ink}; text-align:center;
font:700 {110 if phone else 82}px/1.05 -apple-system, sans-serif;
letter-spacing:-3px; padding-top:{93 if phone else 52}px}}
img {{display:block; margin:{74 if phone else 50}px auto 0;
height:{2400 if phone else 1350}px; filter:drop-shadow(0 18px 25px #13092430)}}
</style>{title}<img src="{source.as_uri()}">""")
            subprocess.run([chrome, "--headless", "--disable-background-networking",
                            f"--user-data-dir={tmp}/profile", "--force-device-scale-factor=1",
                            f"--window-size={width},{height}", f"--screenshot={target}",
                            page.as_uri()], check=True)
