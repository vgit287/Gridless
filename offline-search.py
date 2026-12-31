#!/usr/bin/env python3
"""Search the offline Kiwix library and optionally ask the local Magnitude model.

Examples:
  offline-search.py search "treat a burn"
  offline-search.py search "insulin" --book wikipedia_en_medicine_maxi_2026-10
  offline-search.py article wikipedia_en_medicine_maxi_2026-10 "Burn"
  offline-search.py ask "How do I treat a minor burn?"
  offline-search.py books

Uses localhost by default. Start the library first with start-offline-library.sh.
"""
import argparse, html, json, os, re, sys, urllib.error, urllib.parse, urllib.request
from html.parser import HTMLParser

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from offline_config import offline_base

BASE = offline_base()
MAGNITUDE = os.environ.get("MAGNITUDE_URL", "http://127.0.0.1:10100/inference/v1")


def port():
    p = os.environ.get("KIWIX_PORT")
    if p:
        return int(p)
    pf = os.path.join(BASE, "logs", "kiwix-serve.port")
    if os.path.exists(pf):
        return int(open(pf).read().strip())
    return 8088


def base_url():
    return f"http://127.0.0.1:{port()}"


def get(path, timeout=60):
    url = path if path.startswith("http") else base_url() + path
    req = urllib.request.Request(url, headers={"User-Agent": "offline-search/1"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read(), r.geturl(), r.headers.get_content_type()


class TextExtractor(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []
        self.skip = 0
        self.links = []
        self._href = None

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style", "noscript"):
            self.skip += 1
        if tag == "a":
            self._href = dict(attrs).get("href")
        if tag in ("p", "br", "div", "li", "h1", "h2", "h3", "h4", "tr", "section"):
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in ("script", "style", "noscript") and self.skip:
            self.skip -= 1
        if tag == "a":
            self._href = None

    def handle_data(self, data):
        if self.skip:
            return
        self.parts.append(data)

    def text(self):
        t = html.unescape("".join(self.parts))
        t = re.sub(r"[ \t]+", " ", t)
        t = re.sub(r"\n{3,}", "\n\n", t)
        return t.strip()


def html_to_text(raw):
    p = TextExtractor()
    p.feed(raw.decode("utf-8", "replace"))
    return p.text()


def list_books():
    raw, _, _ = get("/catalog/v2/entries?count=200")
    text = raw.decode("utf-8", "replace")
    names = re.findall(r"<name>([^<]+)</name>", text)
    titles = re.findall(r"<title>([^<]+)</title>", text)
    # entries contain title then name; just return unique content links
    links = re.findall(r'href="/content/([^"/]+)', text)
    if not links:
        links = re.findall(r"/content/([A-Za-z0-9_.-]+)", text)
    seen = []
    for n in links:
        if n not in seen:
            seen.append(n)
    return seen


class ResultParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.results = []
        self._in_a = False
        self._href = None
        self._buf = []
        self._in_cite = False
        self._cite = []

    def handle_starttag(self, tag, attrs):
        d = dict(attrs)
        if tag == "a" and d.get("href", "").startswith("/content/"):
            self._in_a = True
            self._href = d.get("href")
            self._buf = []
        if tag == "cite":
            self._in_cite = True
            self._cite = []

    def handle_endtag(self, tag):
        if tag == "a" and self._in_a:
            title = html.unescape("".join(self._buf)).strip()
            self.results.append({"title": title, "href": self._href, "snippet": ""})
            self._in_a = False
        if tag == "cite" and self._in_cite:
            if self.results:
                self.results[-1]["snippet"] = html.unescape("".join(self._cite)).strip()
            self._in_cite = False

    def handle_data(self, data):
        if self._in_a:
            self._buf.append(data)
        if self._in_cite:
            self._cite.append(data)


def search(query, book=None, limit=8):
    q = {"pattern": query, "pageLength": str(limit)}
    if book:
        q["books.name"] = book
    raw, _, ctype = get("/search?" + urllib.parse.urlencode(q))
    body = raw.decode("utf-8", "replace")
    p = ResultParser()
    p.feed(body)
    out = []
    for r in p.results:
        if r["href"] and r not in out:
            out.append(r)
    return out[:limit]


def suggest(query, book=None, limit=8):
    q = {"term": query, "count": str(limit)}
    if book:
        q["content"] = book
    raw, _, _ = get("/suggest?" + urllib.parse.urlencode(q))
    try:
        data = json.loads(raw.decode("utf-8", "replace"))
    except json.JSONDecodeError:
        return []
    out = []
    for item in data:
        if isinstance(item, dict) and item.get("value"):
            out.append(item)
    return out


def article_text(href, max_chars=6000):
    if href.startswith("http"):
        path = href
    elif href.startswith("/"):
        path = href
    else:
        path = "/" + href
    raw, final, ctype = get(path)
    if "html" not in (ctype or "html"):
        return ""
    text = html_to_text(raw)
    return text[:max_chars]


def content_text(content):
    if content is None:
        return ""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts = []
        for part in content:
            if isinstance(part, str):
                parts.append(part)
            elif isinstance(part, dict) and part.get("type") in ("text", "output_text"):
                parts.append(part.get("text") or "")
        return "".join(parts)
    raise ValueError("Unsupported response content from the local LLM")


def read_completion(response):
    """Read a complete JSON response or an OpenAI-compatible SSE stream."""
    raw = response.read().decode("utf-8", "replace").strip()
    if not raw:
        raise ValueError("The local LLM returned an empty response")
    if raw.startswith("data:") or raw.startswith(":") or raw.startswith("event:"):
        parts = []
        finish = None
        done = False
        event = []

        def consume(lines):
            nonlocal finish, done
            if not lines:
                return
            data_text = "\n".join(lines)
            if data_text.strip() == "[DONE]":
                done = True
                return
            chunk = json.loads(data_text)
            if chunk.get("error"):
                raise ValueError(f"Local LLM error: {chunk['error']}")
            for choice in chunk.get("choices") or []:
                if choice.get("index", 0) != 0:
                    continue
                delta = choice.get("delta") or choice.get("message") or {}
                parts.append(content_text(delta.get("content")))
                if choice.get("finish_reason"):
                    finish = choice["finish_reason"]

        for line in raw.splitlines():
            if not line:
                consume(event)
                event = []
            elif line.startswith("data:"):
                value = line[5:]
                event.append(value[1:] if value.startswith(" ") else value)
        consume(event)
        if not done and finish is None:
            finish = "interrupted"
        return "".join(parts), finish

    data = json.loads(raw)
    if data.get("error"):
        raise ValueError(f"Local LLM error: {data['error']}")
    choices = data.get("choices") or []
    if not choices:
        raise ValueError("The local LLM returned no answer")
    choice = choices[0]
    message = choice.get("message") or {}
    return content_text(message.get("content")), choice.get("finish_reason")


def request_completion(payload):
    req = urllib.request.Request(
        MAGNITUDE.rstrip("/") + "/chat/completions",
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=600) as r:
        return read_completion(r)


def ask_magnitude(question, passages, model=None, max_tokens=None):
    context = "\n\n".join(
        f"[{i+1}] {p['title']}\n{p['text']}" for i, p in enumerate(passages)
    )
    prompt = (
        "Answer the question using only the offline library extracts below. "
        "If they do not contain the answer, say so. Cite the extract numbers you used.\n\n"
        f"Question: {question}\n\nExtracts:\n{context}"
    )
    if max_tokens is None:
        max_tokens = int(os.environ.get("MAGNITUDE_MAX_TOKENS", "2048"))
    if max_tokens < 1:
        raise SystemExit("The maximum token count must be a positive integer")
    payload = {
        "model": model or os.environ.get("MAGNITUDE_MODEL", "mistral"),
        "messages": [
            {"role": "system", "content": "You answer from the supplied offline sources only."},
            {"role": "user", "content": prompt},
        ],
        "temperature": 0.2,
        "max_tokens": max_tokens,
        "stream": False,
    }
    effort = os.environ.get("MAGNITUDE_REASONING_EFFORT", "").strip()
    if effort:
        payload["reasoning_effort"] = effort

    # Discover model id if the default is rejected.
    try:
        answer, finish = request_completion(payload)
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", "replace")
        if e.code not in (400, 404):
            raise SystemExit(f"Magnitude error {e.code}: {body[:400]}")
        models = list_models()
        if not models or models[0] == payload["model"]:
            raise SystemExit(f"Magnitude error {e.code}: {body[:400]}")
        payload["model"] = models[0]
        try:
            answer, finish = request_completion(payload)
        except urllib.error.HTTPError as retry_error:
            retry_body = retry_error.read().decode("utf-8", "replace")
            raise SystemExit(f"Magnitude error {retry_error.code}: {retry_body[:400]}")

    # Reasoning models share the token budget between reasoning and the answer.
    continuations = 0
    while finish == "length" and continuations < 2:
        continuations += 1
        retry = dict(payload)
        if answer.strip():
            retry["messages"] = list(payload["messages"]) + [
                {"role": "assistant", "content": answer},
                {"role": "user", "content": "Continue your previous answer exactly where it stopped. Do not repeat earlier text."},
            ]
        else:
            retry["max_tokens"] = max_tokens * (2 ** continuations)
        try:
            more, finish = request_completion(retry)
        except (urllib.error.URLError, ValueError, OSError) as e:
            print(f"Warning: could not continue the answer: {e}", file=sys.stderr)
            break
        answer += more

    if not answer.strip():
        raise SystemExit(
            f"The local LLM returned no answer text (finish reason: {finish or 'unknown'}). "
            "Try increasing --max-tokens or reducing --limit or --chars."
        )
    if finish in ("length", "interrupted", "content_filter"):
        print(
            f"Warning: the local LLM answer may be incomplete (finish reason: {finish}). "
            "Try increasing --max-tokens or reducing --limit or --chars.",
            file=sys.stderr,
        )
    return answer


def list_models():
    try:
        with urllib.request.urlopen(MAGNITUDE.rstrip("/") + "/models", timeout=20) as r:
            data = json.loads(r.read().decode())
        return [m["id"] for m in data.get("data", []) if "id" in m]
    except Exception:
        return []


def cmd_books(_args):
    for b in list_books():
        print(b)


def cmd_search(args):
    results = search(args.query, args.book, args.limit)
    if not results:
        print("No full-text results.")
        sug = suggest(args.query, args.book, args.limit)
        if sug:
            print("Suggestions:")
            for s in sug:
                print("-", s.get("value"), s.get("path", ""))
        return
    for i, r in enumerate(results, 1):
        print(f"{i}. {r['title']}")
        print(f"   {r['href']}")
        if r.get("snippet"):
            print(f"   {r['snippet'][:300]}")


def cmd_article(args):
    href = args.path
    if not href.startswith("/"):
        href = "/content/" + args.book + "/" + urllib.parse.quote(args.path)
    print(article_text(href, args.chars))


def cmd_ask(args):
    results = search(args.query, args.book, args.limit)
    passages = []
    for r in results[: args.limit]:
        try:
            text = article_text(r["href"], args.chars)
        except Exception as e:
            text = f"(could not fetch article: {e})"
        passages.append({"title": r["title"], "href": r["href"], "text": text})
    if not passages:
        print("No matching articles in the offline library.")
        return
    if args.sources_only:
        for p in passages:
            print("##", p["title"])
            print(p["href"])
            print(p["text"][:1500])
            print()
        return
    try:
        answer = ask_magnitude(args.query, passages, args.model, args.max_tokens)
    except urllib.error.URLError as e:
        raise SystemExit(f"Could not get an answer from the local LLM at {MAGNITUDE}: {e}")
    except ValueError as e:
        raise SystemExit(f"Could not read the answer from the local LLM at {MAGNITUDE}: {e}")
    print(answer)
    print("\nSources:")
    for p in passages:
        print("-", p["title"], p["href"])


def main():
    ap = argparse.ArgumentParser(description="Search the offline Kiwix library")
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("books")
    b.set_defaults(func=cmd_books)
    s = sub.add_parser("search")
    s.add_argument("query")
    s.add_argument("--book")
    s.add_argument("--limit", type=int, default=8)
    s.set_defaults(func=cmd_search)
    a = sub.add_parser("article")
    a.add_argument("book")
    a.add_argument("path")
    a.add_argument("--chars", type=int, default=6000)
    a.set_defaults(func=cmd_article)
    k = sub.add_parser("ask")
    k.add_argument("query")
    k.add_argument("--book")
    k.add_argument("--limit", type=int, default=4)
    k.add_argument("--chars", type=int, default=3500)
    k.add_argument("--model")
    k.add_argument("--max-tokens", type=int, default=None,
                   help="token budget per LLM request (default: MAGNITUDE_MAX_TOKENS or 2048)")
    k.add_argument("--sources-only", action="store_true")
    k.set_defaults(func=cmd_ask)
    args = ap.parse_args()
    try:
        args.func(args)
    except urllib.error.URLError as e:
        raise SystemExit(f"Could not reach the offline library at {base_url()}: {e}. Start it with start-offline-library.sh")


if __name__ == "__main__":
    main()
