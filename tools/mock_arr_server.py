#!/usr/bin/env python3
"""Tiny fake Sonarr/Radarr v3 API for the RTarr UI tests and simulator demos.

Usage:  python3 tools/mock_arr_server.py [port]     (default 8787, binds 127.0.0.1)

Point the app at:
  Radarr  http://127.0.0.1:8787/radarr
  Sonarr  http://127.0.0.1:8787/sonarr
Any non-empty API key is accepted. Every request is appended to /tmp/rtarr_mock.log.

Seeded library (GET /movie and GET /series):
  Radarr: Dune: Part Two (downloaded, 4.2 GB), The Holdovers (downloaded, 2.1 GB),
          Spider-Man: Brand New Day (downloaded, 3.4 GB), Jumanji: Open World (not downloaded)
  Sonarr: Severance (S1 9/9, S2 4/10 — partial), The Office US (S1 6/6, S2 22/22),
          Bad Monkey (S1 16/16), The Body (S1 0/8 — not downloaded),
          Harry Potter (S1 2/2 — called "Harry Potter and the Philosopher's Stone" on RT)
Items added via POST are appended to the library with no files downloaded yet.

File details (drill-down screen):
  GET /sonarr/api/v3/episode?seriesId=      episodes with hasFile + episodeFileId
  GET /sonarr/api/v3/episodefile?seriesId=  files with quality, size, codecs, path
  GET /radarr/api/v3/moviefile?movieId=      movie file with the same detail
  Severance S1E1 has episode id 201000 (file id 201001); Dune: Part Two has library id 101.

Queue / schedule:
  GET /queue/details   Radarr: Dune: Part Three downloading; Sonarr: Severance S2E5 downloading,
                       The Office S3E1 queued.
  GET /calendar        Upcoming episodes/releases at today+1..+25 days (relative to the server date).

Lookup behaviour (what the UI tests rely on):
  - Radarr lookups for titles starting with "Dune" return two "Dune" movies (1984 and 2021),
    which forces the match picker.
  - Sonarr lookups for "The Office" return the US (2005, already in the library) and UK (2001) shows.
  - Sonarr lookups for "Severance" return the library show (TVDB 371980) so the detail screen
    shows it as already added with season progress.
  - Sonarr lookups for "Harry Potter ..." return the library show titled "Harry Potter" (TVDB 433637),
    mirroring RT's longer title vs Sonarr's shorter one (no alternateTitles field from Sonarr).
  - Everything else returns one exact-title candidate, so one-tap add succeeds.
"""
import json
import re
import sys
import threading
import urllib.parse
from datetime import date, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787
LOG = "/tmp/rtarr_mock.log"
LOCK = threading.Lock()
GIGABYTE = 1_000_000_000
BS = "\\"


def log(line):
    with open(LOG, "a") as handle:
        handle.write(line + "\n")


def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")


def parse_term(term):
    match = re.match(r"^(.*?)\s+((?:19|20)\d{2})$", term.strip())
    if match:
        return match.group(1).strip(), int(match.group(2))
    return term.strip(), None


def movie_candidate(title, year, tmdb_id, library_id=0):
    return {
        "title": title,
        "originalTitle": title,
        "year": year,
        "tmdbId": tmdb_id,
        "imdbId": "",
        "id": library_id,
        "titleSlug": f"{slug(title)}-{year}",
        "overview": f"Mock overview for {title}.",
        "images": [],
        "qualityProfileId": 0,
        "rootFolderPath": "",
        "monitored": False,
        "minimumAvailability": "released",
        "hasFile": False,
    }


def series_candidate(title, year, tvdb_id, library_id=0):
    return {
        "title": title,
        "year": year,
        "tvdbId": tvdb_id,
        "id": library_id,
        "titleSlug": f"{slug(title)}-{year}",
        "overview": f"Mock overview for {title}.",
        "network": "Mock Network",
        "status": "continuing",
        "seasons": [],
        "images": [],
        "qualityProfileId": 0,
        "rootFolderPath": "",
        "monitored": False,
    }


def movie_path(title, year):
    return f"F:{BS}Movies{BS}{title} ({year})"


def series_path(title, year):
    return f"F:{BS}TVShows{BS}{title} ({year})"


def library_movie(title, year, tmdb_id, library_id, has_file=True, size_bytes=0, monitored=True, status="released"):
    payload = movie_candidate(title, year, tmdb_id, library_id=library_id)
    payload.update({
        "qualityProfileId": 1,
        "rootFolderPath": "/movies",
        "monitored": monitored,
        "status": status,
        "path": movie_path(title, year),
        "hasFile": has_file,
        "movieFileId": library_id if has_file else 0,
        "sizeOnDisk": size_bytes if has_file else 0,
        "isAvailable": has_file,
    })
    return payload


def library_series(title, year, tvdb_id, library_id, seasons):
    """seasons: list of (season_number, downloaded, aired, total)."""
    season_list = []
    total_files = total_aired = total_all = 0
    for number, downloaded, aired, total in seasons:
        season_list.append({
            "seasonNumber": number,
            "monitored": True,
            "statistics": {
                "episodeFileCount": downloaded,
                "episodeCount": aired,
                "totalEpisodeCount": total,
                "sizeOnDisk": downloaded * GIGABYTE,
                "percentOfEpisodes": (downloaded / aired * 100) if aired else 0,
            },
        })
        total_files += downloaded
        total_aired += aired
        total_all += total
    payload = series_candidate(title, year, tvdb_id, library_id=library_id)
    payload.update({
        "qualityProfileId": 1,
        "rootFolderPath": "/tv",
        "monitored": True,
        "seasonFolder": True,
        "path": series_path(title, year),
        "seasons": season_list,
        "statistics": {
            "seasonCount": len(seasons),
            "episodeFileCount": total_files,
            "episodeCount": total_aired,
            "totalEpisodeCount": total_all,
            "sizeOnDisk": total_files * GIGABYTE,
            "percentOfEpisodes": (total_files / total_aired * 100) if total_aired else 0,
        },
    })
    return payload


RADARR_LIBRARY = [
    library_movie("Dune: Part Two", 2024, 693134, 101, True, int(4.2 * GIGABYTE)),
    library_movie("The Holdovers", 2023, 840430, 102, True, int(2.1 * GIGABYTE)),
    library_movie("Spider-Man: Brand New Day", 2026, 969681, 103, True, int(3.4 * GIGABYTE)),
    library_movie("Jumanji: Open World", 2026, 999001, 104, False),
]
SONARR_LIBRARY = [
    library_series("Severance", 2022, 371980, 201, [(1, 9, 9, 9), (2, 4, 10, 10)]),
    library_series("The Office", 2005, 73244, 202, [(1, 6, 6, 6), (2, 22, 22, 22)]),
    library_series("Bad Monkey", 2022, 55501, 203, [(1, 16, 16, 16)]),
    library_series("The Body", 2026, 55502, 204, [(1, 0, 8, 8)]),
    library_series("Harry Potter", 2026, 433637, 205, [(1, 2, 2, 2)]),
]
NEXT_RADARR_ID = 105
NEXT_SONARR_ID = 206

SONARR_KNOWN = {
    "severance": ("Severance", 2022, 371980),
    "bad monkey": ("Bad Monkey", 2022, 55501),
}

# MARK: - Episode / episode file fixtures (drill-down screen)

SEVERANCE_TITLES = {
    (1, 1): "Good News About Hell",
    (1, 2): "Half Loop",
    (1, 3): "In Perpetuity",
    (1, 4): "The You You Are",
    (1, 5): "The Grim Barbarity of Optics and Design",
    (1, 6): "Hide and Seek",
    (1, 7): "Defiant Jazz",
    (1, 8): "What's for Dinner?",
    (1, 9): "The We We Are",
    (2, 1): "Hello, Ms. Cobel",
    (2, 2): "Goodbye, Mrs. Selvig",
    (2, 3): "Who Is Alive?",
    (2, 4): "Woe's Hollow",
    (2, 5): "Trojan's Horse",
}


def build_episodes(series_id, series_title, folder, specs, titles):
    """specs: list of (season, downloaded, aired, total). Returns (episodes, files)."""
    episodes = []
    files = []
    next_episode_id = series_id * 1000
    next_file_id = series_id * 1000
    for season, downloaded, aired, total in specs:
        count = max(aired, total)
        for ep in range(1, count + 1):
            title = (titles or {}).get((season, ep)) or f"Episode {ep}"
            has_file = ep <= downloaded
            episode_file_id = 0
            if has_file:
                next_file_id += 1
                episode_file_id = next_file_id
                quality = "WEBDL-1080p" if (ep % 3) != 0 else "WEBRip-1080p"
                size = 1_300_000_000 + (ep * 37_000_000)
                relative = f"Season {season}/{series_title} - S{season:02d}E{ep:02d} - {title} {quality}.mkv"
                files.append({
                    "id": episode_file_id,
                    "seriesId": series_id,
                    "seasonNumber": season,
                    "relativePath": relative,
                    "path": folder + BS + relative.replace("/", BS),
                    "size": size,
                    "dateAdded": f"2026-12-{10 + (ep % 15):02d}T18:30:00Z",
                    "releaseGroup": "NTb",
                    "sceneName": None,
                    "quality": {"quality": {"id": 1, "name": quality}},
                    "mediaInfo": {
                        "videoCodec": "H.264",
                        "audioCodec": "AAC",
                        "audioChannels": 5.1,
                        "audioLanguages": "English",
                        "subtitles": "English",
                        "videoDynamicRangeType": "SDR",
                        "videoBitDepth": 8,
                        "runTime": "48:00",
                    },
                })
            episodes.append({
                "id": next_episode_id,
                "seriesId": series_id,
                "tvdbId": 0,
                "episodeFileId": episode_file_id,
                "seasonNumber": season,
                "episodeNumber": ep,
                "title": title,
                "airDateUtc": f"2026-{(season % 12) + 1:02d}-{min(ep + 5, 28):02d}T02:00:00Z",
                "overview": f"Mock episode overview for {series_title}.",
                "hasFile": has_file,
                "monitored": True,
                "runtime": 48,
            })
            next_episode_id += 1
    return episodes, files


def make_movie_file(file_id, movie_id, title, year, tmdb_id, size, quality, video, audio, channels, dynamic_range, bit_depth):
    relative = f"{title} ({year}) {{tmdb-{tmdb_id}}} [{quality}][{video}]-NTb.mkv"
    return {
        "id": file_id,
        "movieId": movie_id,
        "relativePath": relative,
        "path": movie_path(title, year) + BS + relative,
        "size": size,
        "dateAdded": "2026-12-18T20:15:00Z",
        "releaseGroup": "NTb",
        "edition": None,
        "sceneName": None,
        "quality": {"quality": {"id": 1, "name": quality}},
        "mediaInfo": {
            "videoCodec": video,
            "audioCodec": audio,
            "audioChannels": channels,
            "audioLanguages": "English",
            "subtitles": "English",
            "videoDynamicRangeType": dynamic_range,
            "videoBitDepth": bit_depth,
            "runTime": "148:00",
        },
    }


SONARR_EPISODES = {}
SONARR_EPISODE_FILES = {}
for _series in SONARR_LIBRARY:
    _specs = []
    for _season in _series["seasons"]:
        _stats = _season["statistics"]
        _specs.append((
            _season["seasonNumber"],
            _stats["episodeFileCount"],
            _stats["episodeCount"],
            _stats["totalEpisodeCount"],
        ))
    _titles = SEVERANCE_TITLES if _series["tvdbId"] == 371980 else None
    _eps, _files = build_episodes(_series["id"], _series["title"], _series["path"], _specs, _titles)
    SONARR_EPISODES[_series["id"]] = _eps
    SONARR_EPISODE_FILES[_series["id"]] = _files

RADARR_MOVIE_FILES = {
    101: [make_movie_file(1101, 101, "Dune: Part Two", 2024, 693134, int(4.2 * GIGABYTE), "WEBDL-1080p", "H.264", "EAC3", 5.1, "HDR10", 10)],
    102: [make_movie_file(1102, 102, "The Holdovers", 2023, 840430, int(2.1 * GIGABYTE), "WEBDL-1080p", "H.264", "AAC", 5.1, "SDR", 8)],
    103: [make_movie_file(1103, 103, "Spider-Man: Brand New Day", 2026, 969681, int(3.4 * GIGABYTE), "WEBDL-2160p", "HEVC", "EAC3", 5.1, "HDR10", 10)],
}


# MARK: - Queue & calendar fixtures (relative to the server's "today")

def queue_details(service):
    if service == "radarr":
        return [{
            "id": 9001,
            "movieId": 301,
            "title": "Dune.Part.Three.2026.1080p.WEB-DL.DDP5.1.H.264-NTb",
            "status": "downloading",
            "trackedDownloadStatus": "ok",
            "trackedDownloadState": "downloading",
            "errorMessage": None,
            "downloadClient": "qBittorrent",
            "indexer": "1337x",
            "protocol": "torrent",
            "size": 6_400_000_000,
            "sizeleft": 2_600_000_000,
            "timeleft": "00:14:20",
            "movie": {"title": "Dune: Part Three", "year": 2026, "tmdbId": 999999, "id": 301},
            "quality": {"quality": {"name": "WEBDL-1080p"}},
        }]
    return [
        {
            "id": 9101,
            "seriesId": 201,
            "episodeId": 201019,
            "title": "Severance.S02E05.1080p.WEB-DL.DDP5.1.H.264-NTb",
            "status": "downloading",
            "trackedDownloadStatus": "ok",
            "trackedDownloadState": "downloading",
            "errorMessage": None,
            "downloadClient": "qBittorrent",
            "indexer": "NZBgeek",
            "protocol": "usenet",
            "size": 3_200_000_000,
            "sizeleft": 1_280_000_000,
            "timeleft": "00:06:45",
            "series": {"title": "Severance", "year": 2022},
            "episode": {"seasonNumber": 2, "episodeNumber": 5, "title": "Trojan's Horse"},
            "quality": {"quality": {"name": "WEBDL-1080p"}},
        },
        {
            "id": 9102,
            "seriesId": 202,
            "episodeId": 202017,
            "title": "The.Office.US.S03E01.1080p.WEB-DL.H.264-NTb",
            "status": "queued",
            "trackedDownloadStatus": "ok",
            "trackedDownloadState": "downloading",
            "errorMessage": None,
            "downloadClient": "qBittorrent",
            "indexer": "1337x",
            "protocol": "torrent",
            "size": 1_100_000_000,
            "sizeleft": 1_100_000_000,
            "timeleft": None,
            "series": {"title": "The Office", "year": 2005},
            "episode": {"seasonNumber": 3, "episodeNumber": 1, "title": "Episode 1"},
            "quality": {"quality": {"name": "WEBDL-1080p"}},
        },
    ]


def sonarr_calendar():
    today = date.today()

    def air(days, hour=12):
        # 12:00 UTC keeps the airing on the intended calendar day in almost every timezone.
        return f"{(today + timedelta(days=days)).isoformat()}T{hour:02d}:00:00Z"

    return [
        {"id": 201019, "seriesId": 201, "seasonNumber": 2, "episodeNumber": 6, "title": "Attila",
         "airDateUtc": air(1), "hasFile": False, "monitored": True,
         "series": {"title": "Severance", "year": 2022}},
        {"id": 201020, "seriesId": 201, "seasonNumber": 2, "episodeNumber": 7, "title": "Chikhai Bardo",
         "airDateUtc": air(8), "hasFile": False, "monitored": True,
         "series": {"title": "Severance", "year": 2022}},
        {"id": 202017, "seriesId": 202, "seasonNumber": 3, "episodeNumber": 1, "title": "Episode 1",
         "airDateUtc": air(3), "hasFile": False, "monitored": True,
         "series": {"title": "The Office", "year": 2005}},
        {"id": 203017, "seriesId": 203, "seasonNumber": 2, "episodeNumber": 1, "title": "Episode 1",
         "airDateUtc": air(14), "hasFile": False, "monitored": True,
         "series": {"title": "Bad Monkey", "year": 2022}},
    ]


def radarr_calendar():
    today = date.today()

    def release(days):
        return f"{(today + timedelta(days=days)).isoformat()}T00:00:00Z"

    return [
        {"id": 104, "title": "Jumanji: Open World", "year": 2026, "tmdbId": 999001, "monitored": True, "hasFile": False,
         "status": "released", "inCinemas": release(-3), "digitalRelease": release(4), "physicalRelease": release(18)},
        {"id": 301, "title": "Dune: Part Three", "year": 2026, "tmdbId": 999999, "monitored": True, "hasFile": False,
         "status": "released", "inCinemas": release(-10), "digitalRelease": release(10), "physicalRelease": release(30)},
        {"id": 302, "title": "The Debut", "year": 2026, "tmdbId": 999003, "monitored": True, "hasFile": False,
         "status": "released", "inCinemas": release(-2), "digitalRelease": release(2), "physicalRelease": None},
        {"id": 303, "title": "Avengers: Doomsday", "year": 2026, "tmdbId": 999002, "monitored": True, "hasFile": False,
         "status": "released", "inCinemas": release(-9), "digitalRelease": release(25), "physicalRelease": release(40)},
    ]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _send(self, status, body, content_type="application/json"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _route(self):
        parsed = urllib.parse.urlparse(self.path)
        match = re.match(r"^/(radarr|sonarr)/api/v3/?(.*)$", parsed.path)
        if not match:
            return None, None, parsed
        return match.group(1), match.group(2).rstrip("/"), parsed

    def _authorized(self):
        if not self.headers.get("X-Api-Key"):
            self._send(401, {"message": "Unauthorized"})
            return False
        return True

    def do_GET(self):
        service, path, parsed = self._route()
        if service is None:
            self._send(404, {"message": "Not found"})
            return
        log(f"GET /{service}/{path}?{parsed.query}")
        if not self._authorized():
            return
        query = urllib.parse.parse_qs(parsed.query)

        if path == "system/status":
            self._send(200, {"appName": "Sonarr" if service == "sonarr" else "Radarr",
                             "version": "4.0.15" if service == "sonarr" else "5.2.0"})
        elif path == "qualityprofile":
            self._send(200, [{"id": 1, "name": "HD-1080p"}, {"id": 2, "name": "Ultra-HD"}])
        elif path == "rootfolder":
            self._send(200, [{"id": 1, "path": "/tv" if service == "sonarr" else "/movies", "freeSpace": 1000000000}])
        elif path == "series" and service == "sonarr":
            with LOCK:
                self._send(200, [dict(item) for item in SONARR_LIBRARY])
        elif path == "movie" and service == "radarr":
            with LOCK:
                self._send(200, [dict(item) for item in RADARR_LIBRARY])
        elif path == "episode" and service == "sonarr":
            series_id = int((query.get("seriesId") or ["0"])[0])
            with LOCK:
                self._send(200, [dict(e) for e in SONARR_EPISODES.get(series_id, [])])
        elif path == "episodefile" and service == "sonarr":
            series_id = int((query.get("seriesId") or ["0"])[0])
            with LOCK:
                self._send(200, [dict(f) for f in SONARR_EPISODE_FILES.get(series_id, [])])
        elif path == "moviefile" and service == "radarr":
            movie_id = int((query.get("movieId") or ["0"])[0])
            with LOCK:
                self._send(200, [dict(f) for f in RADARR_MOVIE_FILES.get(movie_id, [])])
        elif path == "queue/details":
            self._send(200, queue_details(service))
        elif path == "calendar":
            self._send(200, sonarr_calendar() if service == "sonarr" else radarr_calendar())
        elif path == "series/lookup" and service == "sonarr":
            term = (query.get("term") or [""])[0]
            title, year = parse_term(term)
            key = title.lower()
            if key.startswith("the office"):
                self._send(200, [series_candidate("The Office", 2005, 73244), series_candidate("The Office", 2001, 78107)])
            elif key.startswith("harry potter"):
                self._send(200, [series_candidate("Harry Potter", 2026, 433637)])
            elif key in SONARR_KNOWN:
                known_title, known_year, tvdb_id = SONARR_KNOWN[key]
                self._send(200, [series_candidate(known_title, known_year, tvdb_id)])
            else:
                self._send(200, [series_candidate(title, year or 2024, 90000 + (len(title) * 7))])
        elif path == "movie/lookup" and service == "radarr":
            term = (query.get("term") or [""])[0]
            title, year = parse_term(term)
            if title.lower().startswith("dune"):
                self._send(200, [movie_candidate("Dune", 1984, 841), movie_candidate("Dune", 2021, 438631)])
            elif title.lower().startswith("avengers"):
                self._send(200, [movie_candidate("Avengers: Doomsday", 2026, 777)])
            else:
                self._send(200, [movie_candidate(title, year or 2026, 5000 + (len(title) * 13))])
        else:
            self._send(404, {"message": f"Unknown path {path}"})

    def do_POST(self):
        global NEXT_RADARR_ID, NEXT_SONARR_ID
        service, path, parsed = self._route()
        if service is None:
            self._send(404, {"message": "Not found"})
            return
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            body = json.loads(raw)
        except Exception:
            body = {}
        log(f"POST /{service}/{path} {json.dumps(body)[:2000]}")
        if not self._authorized():
            return
        if service == "sonarr" and path == "series":
            with LOCK:
                new_id = NEXT_SONARR_ID
                NEXT_SONARR_ID += 1
                created = library_series(body.get("title", "Untitled"), body.get("year") or 2024, body.get("tvdbId") or 0, new_id, [])
                SONARR_LIBRARY.append(created)
                SONARR_EPISODES[new_id] = []
                SONARR_EPISODE_FILES[new_id] = []
            self._send(201, created)
        elif service == "radarr" and path == "movie":
            with LOCK:
                new_id = NEXT_RADARR_ID
                NEXT_RADARR_ID += 1
                created = library_movie(body.get("title", "Untitled"), body.get("year") or 2026, body.get("tmdbId") or 0, new_id, has_file=False)
                RADARR_LIBRARY.append(created)
            self._send(201, created)
        else:
            self._send(404, {"message": f"Unknown path {path}"})


if __name__ == "__main__":
    open(LOG, "w").close()
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    log(f"mock *arr server on 127.0.0.1:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
