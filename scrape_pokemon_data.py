#!/usr/bin/env python3
"""Build a Pokemon Champions top-200 JSON from Battle Database pages.

Run this only after confirming that automated access to the HTML pages is allowed.
Every downloaded page is cached, so interrupted runs can resume without requesting
the same page again.
"""

from __future__ import annotations

import argparse
import json
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from bs4 import BeautifulSoup, Tag


BASE_URL = "https://champs.pokedb.tokyo"
RANKING_URL = f"{BASE_URL}/pokemon/list?rule=0"
DEFAULT_USER_AGENT = (
    "PokemonChampionsTeamBuilder/0.1 "
    "(one-time research fetch; contact: REPLACE_WITH_YOUR_EMAIL)"
)
STAT_LABELS = {
    "HP": "hp",
    "こうげき": "attack",
    "攻撃": "attack",
    "ぼうぎょ": "defense",
    "防御": "defense",
    "とくこう": "sp_attack",
    "特攻": "sp_attack",
    "とくぼう": "sp_defense",
    "特防": "sp_defense",
    "すばやさ": "speed",
    "素早さ": "speed",
    "素早": "speed",
}
KNOWN_TYPES = (
    "ノーマル", "ほのお", "みず", "でんき", "くさ", "こおり",
    "かくとう", "どく", "じめん", "ひこう", "エスパー", "むし",
    "いわ", "ゴースト", "ドラゴン", "あく", "はがね", "フェアリー",
)


@dataclass(frozen=True)
class RankedPokemon:
    rank: int
    name: str


def normalize_name(value: str) -> str:
    return re.sub(r"[\s　]+", "", value).replace("（", "(").replace("）", ")")


def read_ranked_list(path: Path) -> list[RankedPokemon]:
    lines = [line.strip() for line in path.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    if len(lines) % 2:
        raise ValueError("入力txtは『順位、名前』の2行1組である必要があります")
    result: list[RankedPokemon] = []
    for index in range(0, len(lines), 2):
        rank = int(lines[index])
        name = lines[index + 1]
        result.append(RankedPokemon(rank, name))
    expected = list(range(1, len(result) + 1))
    if [item.rank for item in result] != expected:
        raise ValueError("順位が1から連続していません")
    return result


class Fetcher:
    def __init__(self, cache_dir: Path, delay: float, user_agent: str) -> None:
        self.cache_dir = cache_dir
        self.delay = delay
        self.user_agent = user_agent
        self.last_request_at: float | None = None
        cache_dir.mkdir(parents=True, exist_ok=True)

    def get(self, url: str, cache_name: str) -> str:
        cache_path = self.cache_dir / cache_name
        if cache_path.exists():
            return cache_path.read_text(encoding="utf-8")

        if self.last_request_at is not None:
            elapsed = time.monotonic() - self.last_request_at
            wait = self.delay + random.uniform(0, 1.5) - elapsed
            if wait > 0:
                time.sleep(wait)

        request = urllib.request.Request(
            url,
            headers={"User-Agent": self.user_agent, "Accept": "text/html"},
        )
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                body = response.read().decode("utf-8")
        except urllib.error.HTTPError as exc:
            if exc.code in {403, 429, 503}:
                raise RuntimeError(f"HTTP {exc.code}: 取得を安全のため停止しました: {url}") from exc
            raise
        finally:
            self.last_request_at = time.monotonic()

        cache_path.write_text(body, encoding="utf-8")
        return body


def ranking_links(html: str) -> dict[str, str]:
    soup = BeautifulSoup(html, "html.parser")
    links: dict[str, str] = {}
    for anchor in soup.select('a[href*="/pokemon/show/"]'):
        text = anchor.get_text(" ", strip=True)
        match = re.match(r"^(\d+)\s+(.+)$", text)
        if not match:
            continue
        href = urllib.parse.urljoin(BASE_URL, str(anchor.get("href")))
        links[normalize_name(match.group(2))] = href
    return links


def section_text(soup: BeautifulSoup, heading_name: str) -> str:
    heading = next(
        (h for h in soup.find_all(["h2", "h3", "h4"]) if h.get_text(" ", strip=True) == heading_name),
        None,
    )
    if heading is None:
        return ""
    chunks: list[str] = []
    for node in heading.next_elements:
        if node is heading:
            continue
        if isinstance(node, Tag) and node.name in {"h2", "h3", "h4"}:
            break
        if isinstance(node, str):
            text = node.strip()
            if text:
                chunks.append(text)
    return " ".join(chunks)


def parse_basis_data(soup: BeautifulSoup) -> dict[str, object]:
    section = soup.select_one("section.pokemon-basis[x-data]")
    if section is None:
        return {}
    expression = str(section.get("x-data") or "")
    match = re.fullmatch(r"pokemonShowBasis\((.*)\)", expression, flags=re.DOTALL)
    if not match:
        return {}
    try:
        root = json.loads(match.group(1))
    except json.JSONDecodeError:
        return {}
    forms = root.get("forms", {})
    if not isinstance(forms, dict):
        return {}
    # The page's primary form has first_view_flag=true.
    for form in forms.values():
        if isinstance(form, dict) and form.get("first_view_flag") is True:
            return form
    return next((value for value in forms.values() if isinstance(value, dict)), {})


def parse_types(soup: BeautifulSoup, basis: dict[str, object]) -> list[str]:
    structured_types = basis.get("types", [])
    if isinstance(structured_types, list):
        names = [
            str(item["name"])
            for item in structured_types
            if isinstance(item, dict) and item.get("name") in KNOWN_TYPES
        ]
        if names:
            return names

    # Type badges normally expose their Japanese names via text or image alt text.
    candidates: list[str] = []
    scope = soup.find("main") or soup
    for node in scope.select("a, span, img"):
        values = [node.get_text(" ", strip=True), str(node.get("alt") or "")]
        for value in values:
            for pokemon_type in KNOWN_TYPES:
                if value == pokemon_type or value == f"{pokemon_type}タイプ":
                    if pokemon_type not in candidates:
                        candidates.append(pokemon_type)
        if len(candidates) == 2:
            break
    return candidates


def parse_base_stats(soup: BeautifulSoup, basis: dict[str, object]) -> dict[str, int]:
    structured_stats = basis.get("stats", {})
    if isinstance(structured_stats, dict):
        result = {
            key: int(value["base"])
            for key, value in structured_stats.items()
            if key in {"hp", "attack", "defense", "sp_attack", "sp_defense", "speed"}
            and isinstance(value, dict)
            and isinstance(value.get("base"), (int, float))
        }
        if len(result) == 6:
            return result

    stats: dict[str, int] = {}
    base_stats = soup.select_one(".pokemon-base-stats")
    text = (base_stats or soup.find("main") or soup).get_text(" ", strip=True)
    for japanese, key in STAT_LABELS.items():
        # Prefer a number immediately following the stat label. Values above 255
        # are actual calculated stats and therefore rejected as base stats.
        match = re.search(rf"{re.escape(japanese)}\s*[:：]?\s*(\d{{1,3}})", text)
        if match and int(match.group(1)) <= 255:
            stats.setdefault(key, int(match.group(1)))
    return stats


def parse_moves(soup: BeautifulSoup, limit: int = 10) -> list[dict[str, object]]:
    text = section_text(soup, "技")
    if not text:
        return []
    stop_words = {"物理", "特殊", "変化", "リストを表示"}
    matches = re.findall(r"([^\s%]+)\s+(\d+(?:\.\d+)?)%", text)
    moves: list[dict[str, object]] = []
    seen: set[str] = set()
    for name, rate_text in matches:
        name = name.strip()
        if name in stop_words or name in seen:
            continue
        seen.add(name)
        moves.append({"name": name, "usage_rate": float(rate_text)})
        if len(moves) == limit:
            break
    return moves


def parse_detail(html: str) -> tuple[list[str], dict[str, int], list[dict[str, object]]]:
    soup = BeautifulSoup(html, "html.parser")
    basis = parse_basis_data(soup)
    return parse_types(soup, basis), parse_base_stats(soup, basis), parse_moves(soup)


def write_json(path: Path, records: Iterable[dict[str, object]]) -> None:
    path.write_text(
        json.dumps(list(records), ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, default=Path("top200_pokemon_list.txt"))
    parser.add_argument("--output", type=Path, default=Path("top200_pokemon_data.json"))
    parser.add_argument("--cache-dir", type=Path, default=Path(".cache/pokedb"))
    parser.add_argument("--delay", type=float, default=10.0)
    parser.add_argument("--season", type=int, default=3)
    parser.add_argument("--rule", choices=(0, 1), type=int, default=0)
    parser.add_argument("--user-agent", default=DEFAULT_USER_AGENT)
    parser.add_argument(
        "--acknowledge-permission",
        action="store_true",
        help="HTML自動取得について運営の許可を確認済みであることを表明します",
    )
    args = parser.parse_args()
    if not args.acknowledge_permission:
        parser.error("実行前に運営の許可を確認し、--acknowledge-permissionを指定してください")
    if "REPLACE_WITH_YOUR_EMAIL" in args.user_agent:
        parser.error("--user-agentで連絡先を含むUser-Agentを指定してください")
    if args.delay < 10:
        parser.error("サーバー負荷を抑えるため--delayは10秒以上にしてください")

    ranked = read_ranked_list(args.input)
    fetcher = Fetcher(args.cache_dir, args.delay, args.user_agent)
    ranking_url = f"{BASE_URL}/pokemon/list?season={args.season}&rule={args.rule}"
    links = ranking_links(fetcher.get(ranking_url, f"ranking-s{args.season}-r{args.rule}.html"))

    records: list[dict[str, object]] = []
    for pokemon in ranked:
        detail_url = links.get(normalize_name(pokemon.name))
        if detail_url is None:
            raise RuntimeError(f"ランキングページで一致するポケモンが見つかりません: {pokemon.name}")
        parsed = urllib.parse.urlparse(detail_url)
        slug = parsed.path.rstrip("/").split("/")[-1]
        query = urllib.parse.parse_qs(parsed.query)
        query["season"] = [str(args.season)]
        query["rule"] = [str(args.rule)]
        detail_url = urllib.parse.urlunparse(parsed._replace(query=urllib.parse.urlencode(query, doseq=True)))
        html = fetcher.get(detail_url, f"{slug}-s{args.season}-r{args.rule}.html")
        types, stats, moves = parse_detail(html)
        record: dict[str, object] = {
            "rank": pokemon.rank,
            "name": pokemon.name,
            "types": types,
            "base_stats": stats,
            "moves": moves,
            "season": args.season,
            "rule": "single" if args.rule == 0 else "double",
            "source_url": detail_url,
        }
        records.append(record)
        write_json(args.output, records)
        print(f"[{pokemon.rank:3}/{len(ranked)}] {pokemon.name}", flush=True)

    print(f"完了: {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
