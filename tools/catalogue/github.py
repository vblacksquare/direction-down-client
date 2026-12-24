"""The little of GitHub's REST API the crawler reads, and the downloads of release files.

The token goes to the API's own address and nowhere else, not along a redirect either. Nothing is fetched from an
address a stranger could choose: only https of GitHub, or the addresses the crawler was pointed at (a test)."""

import datetime
import http.client
import json
import time
import urllib.error
import urllib.parse
import urllib.request

HOSTS = ("github.com", "api.github.com", "raw.githubusercontent.com")
HOSTS_UNDER = ".githubusercontent.com"
USER_AGENT = "DirectionDownCatalogue"
MOST_ANSWER = 8 * 1024 * 1024
# A search answers with 100 results a page and never more than 1000 in all.
PER_PAGE = 100
SEARCH_MOST = 1000


class Missing(Exception):
    """404: it is not there."""


class Failed(Exception):
    """It could not be read this time."""


class OutOfRequests(Failed):
    """The budget of requests is used up, or GitHub asks to wait too long."""


class _Redirects(urllib.request.HTTPRedirectHandler):
    def __init__(self, allowed):
        self.allowed = allowed

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not self.allowed(newurl):
            raise Failed("redirected to a foreign address")
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None and _origin(newurl) != _origin(req.full_url):
            new.remove_header("Authorization")
        return new


def _origin(url):
    parts = urllib.parse.urlsplit(url)
    return (parts.scheme, parts.netloc.lower())


class GitHub:
    def __init__(self, api, web, raw, token="", budget=800, max_wait=600.0, search_pause=2.5, log=print):
        self.api = api.rstrip("/")
        self.web = web.rstrip("/")
        self.raw = raw.rstrip("/")
        self.token = token
        self.budget = budget
        self.used = 0
        self.max_wait = max_wait
        self.waited = 0.0
        self.search_pause = search_pause
        self.log = log
        self._own = {_origin(self.api), _origin(self.web), _origin(self.raw)}
        self._opener = urllib.request.build_opener(_Redirects(self.allowed))
        self._searched = 0.0
        self.truncated = []

    def left(self):
        return max(self.budget - self.used, 0)

    def allowed(self, url):
        parts = urllib.parse.urlsplit(url)
        if _origin(url) in self._own:
            return True
        host = (parts.hostname or "").lower()
        return parts.scheme == "https" and parts.port in (None, 443) and (host in HOSTS or host.endswith(HOSTS_UNDER))

    def _open(self, url, headers, timeout=60):
        if not self.allowed(url):
            raise Failed("a foreign address")
        return self._opener.open(urllib.request.Request(url, headers=headers), timeout=timeout)

    # --- The API ----------------------------------------------------------------

    def get(self, path, params=None):
        """The parsed answer of an API path, waiting out rate limits as long as max_wait allows."""
        url = self.api + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        headers = {"User-Agent": USER_AGENT, "Accept": "application/vnd.github+json",
                   "X-GitHub-Api-Version": "2022-11-28"}
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        tries = 0
        while True:
            if self.used >= self.budget:
                raise OutOfRequests("the run's budget of %d requests is used up" % self.budget)
            self.used += 1
            tries += 1
            try:
                with self._open(url, headers) as answer:
                    body = answer.read(MOST_ANSWER + 1)
                if len(body) > MOST_ANSWER:
                    raise Failed("the answer is too large")
                return json.loads(body.decode("utf-8"))
            except urllib.error.HTTPError as error:
                if error.code == 404:
                    raise Missing(path)
                wait = self._wait_for(error)
                if wait is not None:
                    if self.waited + wait > self.max_wait:
                        # Nothing more can be asked in this run.
                        self.budget = self.used
                        raise OutOfRequests("GitHub asks to wait %d s" % wait)
                    self.log("catalogue: rate limited, waiting %d s" % wait)
                    time.sleep(wait)
                    self.waited += wait
                    continue
                if error.code >= 500 and tries < 3:
                    time.sleep(tries * 2.0)
                    continue
                raise Failed("HTTP %d for %s" % (error.code, path))
            except (OSError, ValueError, http.client.HTTPException) as error:
                if tries < 3:
                    time.sleep(tries * 1.0)
                    continue
                raise Failed("%s for %s" % (type(error).__name__, path))

    @staticmethod
    def _wait_for(error):
        """Seconds GitHub asks to wait, None if the refusal is not a rate limit."""
        if error.code not in (403, 429):
            return None
        after = error.headers.get("Retry-After")
        if after and after.isdigit():
            return int(after) + 1
        if error.headers.get("X-RateLimit-Remaining") == "0":
            reset = error.headers.get("X-RateLimit-Reset", "")
            return max(int(reset) - int(time.time()), 0) + 2 if reset.isdigit() else 60
        return 60 if error.code == 429 else None

    def _search_page(self, query, page):
        pause = self._searched + self.search_pause - time.monotonic()
        if pause > 0:
            time.sleep(pause)
        self._searched = time.monotonic()
        data = self.get("/search/repositories", {"q": query, "per_page": PER_PAGE, "page": page})
        if not isinstance(data, dict) or not isinstance(data.get("items"), list):
            raise Failed("the search answered with something else")
        return data

    def search(self, query, first=datetime.date(2008, 1, 1), last=None):
        """Every repository the query finds. Past 1000 results GitHub gives no more, so the query is then cut in
        halves by the day the repositories were created."""
        # A day more than today: the clocks of the two sides need not agree.
        last = last or datetime.datetime.now(datetime.timezone.utc).date() + datetime.timedelta(days=1)
        dated = "%s created:%s..%s" % (query, first.isoformat(), last.isoformat())
        whole = first == datetime.date(2008, 1, 1)
        data = self._search_page(query if whole else dated, 1)
        total = int(data.get("total_count", 0))
        if total > SEARCH_MOST and first < last:
            middle = first + (last - first) // 2
            return self.search(query, first, middle) + self.search(query, middle + datetime.timedelta(days=1), last)
        if total > SEARCH_MOST:
            self.truncated.append(first.isoformat())
        if data.get("incomplete_results"):
            self.log("catalogue: GitHub says a search's results are incomplete")
        items = list(data["items"])
        page = 1
        while len(items) < min(total, SEARCH_MOST) and data["items"]:
            page += 1
            data = self._search_page(query if whole else dated, page)
            items += data["items"]
        return items

    def repo(self, name):
        owner, _, repo = name.partition("/")
        return self.get("/repos/%s/%s" % (urllib.parse.quote(owner, safe=""), urllib.parse.quote(repo, safe="")))

    def releases(self, name):
        owner, _, repo = name.partition("/")
        data = self.get("/repos/%s/%s/releases" % (urllib.parse.quote(owner, safe=""),
                                                   urllib.parse.quote(repo, safe="")), {"per_page": PER_PAGE})
        if not isinstance(data, list):
            raise Failed("the releases answered with something else")
        return data

    # --- Files ------------------------------------------------------------------

    def download(self, url, out, most, seconds=600.0):
        """Writes what is at `url` into the open file `out`, at most `most` bytes. Returns the size."""
        total = 0
        end = time.monotonic() + seconds
        try:
            with self._open(url, {"User-Agent": USER_AGENT, "Accept": "*/*"}) as answer:
                length = answer.headers.get("Content-Length", "")
                while True:
                    chunk = answer.read(1 << 20)
                    if not chunk:
                        break
                    total += len(chunk)
                    if total > most:
                        raise Failed("larger than it may be")
                    if time.monotonic() > end:
                        raise Failed("too slow")
                    out.write(chunk)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                raise Missing(url)
            raise Failed("HTTP %d" % error.code)
        except (OSError, http.client.HTTPException) as error:
            raise Failed(type(error).__name__)
        if length.isdigit() and total != int(length):
            raise Failed("the download broke off")
        return total

    def release_url(self, name, tag, asset):
        return "%s/%s/releases/download/%s/%s" % (self.web, name, urllib.parse.quote(tag, safe=""),
                                                   urllib.parse.quote(asset, safe=""))

    def raw_url(self, name, tag, path):
        return "%s/%s/%s/%s" % (self.raw, name, urllib.parse.quote(tag, safe=""), urllib.parse.quote(path))
