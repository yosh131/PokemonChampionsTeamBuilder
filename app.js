const DATA_URL = "data/pokemon_pair_complementarity_ui.json";
const PAGE_SIZE = 50;

const state = {
  data: null,
  pokemonById: new Map(),
  view: "global",
  selectedPokemonId: null,
  visibleCount: PAGE_SIZE,
  pokemonQuery: "",
  pairQuery: "",
  weaknessFilter: "all",
};

const elements = {
  pokemonList: document.querySelector("#pokemon-list"),
  pokemonSearch: document.querySelector("#pokemon-search"),
  pairSearch: document.querySelector("#pair-search"),
  weaknessFilter: document.querySelector("#weakness-filter"),
  ranking: document.querySelector("#ranking"),
  loading: document.querySelector("#loading"),
  error: document.querySelector("#error"),
  loadMore: document.querySelector("#load-more"),
  title: document.querySelector("#page-title"),
  description: document.querySelector("#page-description"),
  resultCount: document.querySelector("#result-count"),
  tabs: [...document.querySelectorAll(".tab")],
};

const escapeHtml = (value) => String(value ?? "").replace(/[&<>'"]/g, (char) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", "'": "&#39;", '"': "&quot;",
}[char]));

function pokemonMeta(pokemon, ability) {
  const parts = [pokemon.types.join(" / ")];
  if (ability) parts.push(ability);
  return parts.join(" · ");
}

function typeChips(types) {
  if (!types?.length) return '<span class="type-empty">なし</span>';
  return types.map((type) => `<span class="type-chip type-${escapeHtml(type)}">${escapeHtml(type)}</span>`).join("");
}

function typeGroup(label, types) {
  return `<div class="type-group"><span class="type-group-label">${label}</span><div class="type-list">${typeChips(types)}</div></div>`;
}

function renderPokemonList() {
  const query = state.pokemonQuery.trim().toLocaleLowerCase("ja");
  const pokemon = state.data.pokemon.filter((item) => {
    const haystack = `${item.name} ${item.types.join(" ")}`.toLocaleLowerCase("ja");
    return !query || haystack.includes(query);
  });
  elements.pokemonList.innerHTML = pokemon.map((item) => `
    <button class="pokemon-option ${item.id === state.selectedPokemonId ? "is-selected" : ""}"
      type="button" role="option" aria-selected="${item.id === state.selectedPokemonId}" data-pokemon-id="${item.id}">
      <span class="pokemon-rank">${item.rank}</span>
      <span><span class="pokemon-name">${escapeHtml(item.name)}</span><span class="pokemon-types">${escapeHtml(item.types.join(" / "))}</span></span>
      ${item.mega ? '<span class="mega-label">MEGA</span>' : ""}
    </button>`).join("");
}

function currentPairs() {
  let pairs;
  if (state.view === "pokemon") {
    const indexes = state.data.by_pokemon[state.selectedPokemonId] || [];
    pairs = indexes.map((index) => state.data.pairs[index]);
  } else {
    pairs = state.data.pairs;
  }
  const query = state.pairQuery.trim().toLocaleLowerCase("ja");
  return pairs.filter((pair) => {
    const left = state.pokemonById.get(pair.left);
    const right = state.pokemonById.get(pair.right);
    if (query && !`${left.name} ${right.name}`.toLocaleLowerCase("ja").includes(query)) return false;
    if (state.weaknessFilter !== "all" && pair.shared.length > Number(state.weaknessFilter)) return false;
    return true;
  });
}

function pairRow(pair, localRank) {
  const left = state.pokemonById.get(pair.left);
  const right = state.pokemonById.get(pair.right);
  const displayRank = state.view === "pokemon" ? localRank : pair.rank;
  const weaknessLabel = pair.shared.length ? `共通弱点 ${pair.shared.length}` : "共通弱点なし";
  return `
    <article class="pair-row" data-pair-id="${pair.id}">
      <div class="pair-rank">${displayRank}</div>
      <div class="pair-names">
        <div class="pokemon-block"><strong>${escapeHtml(left.name)}</strong><span>${escapeHtml(pokemonMeta(left, pair.left_ability))}</span></div>
        <span class="pair-plus">+</span>
        <div class="pokemon-block"><strong>${escapeHtml(right.name)}</strong><span>${escapeHtml(pokemonMeta(right, pair.right_ability))}</span></div>
      </div>
      <div class="score">${Number(pair.score).toFixed(2)}<small>SCORE</small></div>
      <div class="metrics">
        <span class="metric ${pair.shared.length ? "bad" : "good"}">${weaknessLabel}</span>
        <span class="metric good">弱点補完 ${pair.covered.length}</span>
        <span class="metric">安全交代 ${pair.safe_count}/18</span>
        ${pair.immunities.length ? `<span class="metric good">無効 ${pair.immunities.length}</span>` : ""}
      </div>
      <div class="type-groups">
        ${typeGroup("無効", pair.immunities)}
        ${typeGroup("共通弱点", pair.shared)}
        ${typeGroup("安全交代", pair.safe)}
        ${typeGroup("安全交代なし", pair.unsafe)}
      </div>
    </article>`;
}

function renderRanking() {
  const pairs = currentPairs();
  const selected = state.pokemonById.get(state.selectedPokemonId);
  elements.title.textContent = state.view === "global" ? "全ペアランキング" : `${selected.name} の相性ランキング`;
  elements.description.textContent = state.view === "global"
    ? "共通弱点を抑え、互いの弱点を受けられる組み合わせを探します。"
    : `${selected.name}と耐性補完に優れたポケモンを、順位順に表示しています。`;
  elements.resultCount.textContent = pairs.length.toLocaleString("ja-JP");
  const visible = pairs.slice(0, state.visibleCount);
  elements.ranking.innerHTML = `
    <div class="ranking-head"><span>RANK</span><span>PAIR / TYPE / ABILITY</span><span>SCORE</span><span>DEFENSIVE METRICS</span></div>
    ${visible.length ? visible.map((pair, index) => pairRow(pair, index + 1)).join("") : '<div class="empty-state">条件に一致するペアがありません。</div>'}`;
  elements.loadMore.hidden = visible.length >= pairs.length;
}

function setView(view) {
  state.view = view;
  state.visibleCount = PAGE_SIZE;
  elements.tabs.forEach((tab) => tab.classList.toggle("is-active", tab.dataset.view === view));
  renderPokemonList();
  renderRanking();
}

function bindEvents() {
  elements.tabs.forEach((tab) => tab.addEventListener("click", () => setView(tab.dataset.view)));
  elements.pokemonList.addEventListener("click", (event) => {
    const button = event.target.closest("[data-pokemon-id]");
    if (!button) return;
    state.selectedPokemonId = button.dataset.pokemonId;
    setView("pokemon");
  });
  elements.pokemonSearch.addEventListener("input", (event) => { state.pokemonQuery = event.target.value; renderPokemonList(); });
  elements.pairSearch.addEventListener("input", (event) => { state.pairQuery = event.target.value; state.visibleCount = PAGE_SIZE; renderRanking(); });
  elements.weaknessFilter.addEventListener("change", (event) => { state.weaknessFilter = event.target.value; state.visibleCount = PAGE_SIZE; renderRanking(); });
  elements.loadMore.addEventListener("click", () => { state.visibleCount += PAGE_SIZE; renderRanking(); });
}

async function initialize() {
  try {
    const response = await fetch(DATA_URL);
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    state.data = await response.json();
    state.pokemonById = new Map(state.data.pokemon.map((pokemon) => [pokemon.id, pokemon]));
    state.selectedPokemonId = state.data.pokemon[0]?.id ?? null;
    elements.loading.hidden = true;
    elements.ranking.hidden = false;
    renderPokemonList();
    renderRanking();
    bindEvents();
  } catch (error) {
    elements.loading.hidden = true;
    elements.error.hidden = false;
    elements.error.textContent = "データを読み込めませんでした。ローカルHTTPサーバー経由で開いてください。";
    console.error(error);
  }
}

initialize();
