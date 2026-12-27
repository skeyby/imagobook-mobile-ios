"""Loopback-only screenshot data. No filesystem routes or request logs."""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

fixtures = Path(__file__).resolve().parents[2] / "Tests/OpenBookCoreTests/Fixtures"
assets, run = map(Path, sys.argv[1:])
copy = {
    "it": ("Islanda", "Il rumore dell’acqua si sentiva già da lontano. Poi il sentiero ha svoltato e ci siamo trovati davanti a questa cascata.\n\n#Islanda #fotografia #viaggi",
           "Tra le rocce, a pelo d’acqua. #dettagli", "Che luce! A che ora sei arrivato alla cascata?"),
    "en": ("Iceland", "We could hear the waterfall long before we saw it. Then the trail turned and there it was.\n\n#Iceland #photography #travel",
           "Between the rocks, right at the water’s edge. #details", "Love that light! What time did you get there?"),
    "fi": ("Islanti", "Kuulimme veden kohinan jo kaukaa. Sitten polku kaartui ja edessämme oli tämä vesiputous.\n\n#Islanti #valokuvaus #matkailu",
           "Kivien välissä, aivan vedenrajassa. #yksityiskohdat", "Upea valo! Mihin aikaan olit putouksella?"),
}


def fixture(name):
    return json.loads((fixtures / (name + ".json")).read_text())


def responses(base, language):
    country, caption, second, question = copy[language]
    person = fixture("person")
    person["personProfile"].update(personName="Alex Rossi", personAvatar=base + "/2.jpg")
    post = fixture("posts-timeline")[0]
    post["postAuthor"].update(personId=person["personId"], personName="Alex Rossi", personAvatar=base + "/2.jpg")
    post["postContent"] = caption
    post["postAttributes"]["postLocation"] = dict(locationName="Skógafoss", locationCountryName=country)
    post["postAttachments"] = [
        dict(mediaId=f"01900000-0000-7000-8000-00000000010{i}", mediaUrl=f"{base}/{i}.jpg",
             mediaPreviewUrl=f"{base}/{i}.jpg", mediaMimeType="image/jpeg")
        for i in (3, 5, 4)
    ]
    post["postAttachments"][0]["mediaExif"] = dict(
        make="Nikon", model="Z8", lensModel="NIKKOR Z 24-70mm f/2.8 S",
        focalLength="50", fNumber="f/2.8", exposureTime="1/250", iso="400")
    comment = fixture("comment")
    comment["commentContent"] = question
    comment["commentAuthor"].update(personName="Giulia", personUsername="giulia", personAvatar=base + "/1.jpg")
    other = dict(post, postId="01900000-0000-7000-8000-000000000005", postContent=second,
                 postAuthor=comment["commentAuthor"], postAttachments=post["postAttachments"][-1:])
    return {"posts": [post, other], "comments": [comment], post["postId"]: post,
            person["personId"]: person, "me": {"myPerson": person}, "instance": fixture("instance-configured")}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urlsplit(self.path).path
        if path in images:
            data, kind = images[path], "image/jpeg"
        else:
            route = path.rsplit("/", 1)[-1]
            data = json.dumps(routes[(run / "language").read_text().strip()].get(route, [])).encode()
            kind = "application/json"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


images = {f"/{i}.jpg": (assets / f"IMG_000{i}.JPG").read_bytes() for i in range(1, 6)}
with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    port = server.server_port
    routes = {lang: responses(f"http://127.0.0.1:{port}", lang) for lang in copy}
    (run / "port").write_text(str(port))
    server.serve_forever()
