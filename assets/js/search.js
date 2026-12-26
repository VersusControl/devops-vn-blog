/* Post search: the top bar panel on every page and the /search/ page.
   The index (/search.json) is fetched the first time a search is opened.
   Everything on screen is built with textContent, never innerHTML, because the
   query can come from the address bar. */
(function () {
  'use strict';

  var script = document.currentScript;
  var urls = {
    index: script.dataset.index,
    search: script.dataset.search,
    topics: script.dataset.topics,
    tags: script.dataset.tags
  };
  var POPULAR = ['kubernetes', 'docker', 'terraform', 'aws', 'security'];
  var PANEL_MAX = 8;
  var PANEL_MAX_SERIES = 3;

  /* ---------- Words ---------- */

  // Names written in more than one way become one word. `also` lists the parts,
  // so "argo" and a half-typed "argo c" still find Argo CD.
  var NAMES = [
    { pattern: 'ci[\\/ -]?cd', word: 'cicd', also: ['ci', 'cd'] },
    { pattern: 'argo[ -]?cd', word: 'argocd', also: ['argo', 'cd'] },
    { pattern: 'node[. -]?js', word: 'nodejs', also: ['node', 'js'] },
    { pattern: 'infrastructure[ -]as[ -]code', word: 'iac', also: ['infrastructure', 'code'] },
    { pattern: 'elastic kubernetes service', word: 'eks', also: ['elastic', 'kubernetes', 'service'] },
    { pattern: 'amazon web services', word: 'aws', also: ['amazon', 'web', 'services'] },
    { pattern: 'k8s', word: 'kubernetes', also: [] }
  ];
  // Extra words a query also accepts.
  var SYNONYMS = {
    iac: ['terraform', 'cdk'],
    tf: ['terraform'],
    k3s: ['kubernetes'],
    devsecops: ['security'],
    postgres: ['postgresql']
  };
  var STOP = ['a', 'an', 'and', 'as', 'by', 'for', 'how', 'in', 'is', 'of', 'on', 'or', 'the', 'to', 'with'];
  var WORDS = new RegExp(NAMES.map(function (name) {
    return '(?<![\\p{L}\\p{N}])(' + name.pattern + ')(?![\\p{L}\\p{N}])';
  }).join('|') + '|[\\p{L}\\p{N}]+', 'gu');

  // Lower case without accents, one character out for each one in, so that
  // positions still fit the original text.
  function fold(text) {
    return text.replace(/[^\x00-\x7f]/g, function (char) {
      if (char === 'đ' || char === 'Đ') return 'd';
      var plain = char.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
      return plain.length === 1 ? plain : char;
    }).toLowerCase();
  }

  function singular(word) {
    if (word.length < 4 || /(ss|us|is)$/.test(word)) return word;
    if (/ies$/.test(word)) return word.slice(0, -3) + 'y';
    if (/(ss|x|ch|sh)es$/.test(word)) return word.slice(0, -2);
    return word.replace(/s$/, '');
  }

  function words(text) {
    var found = [];
    var match;
    var folded = fold(text);
    WORDS.lastIndex = 0;
    while ((match = WORDS.exec(folded))) {
      var name = null;
      for (var i = 0; i < NAMES.length; i++) if (match[i + 1]) name = NAMES[i];
      var word = name ? name.word : match[0];
      found.push({
        word: word,
        base: singular(word),
        also: name ? name.also : [],
        start: match.index,
        end: match.index + match[0].length
      });
    }
    return found;
  }

  function parseQuery(text) {
    var all = words(text.normalize('NFC'));
    var useful = all.filter(function (item) { return STOP.indexOf(item.word) === -1; });
    return (useful.length ? useful : all).map(function (item) {
      return [item.word].concat(SYNONYMS[item.word] || []).map(function (word) {
        return { word: word, base: singular(word) };
      });
    });
  }

  // 1 for the same word, less for the start of a word, 0 for no match.
  // `options` is the typed word and its synonyms.
  function closeness(options, item) {
    var best = 0;
    options.forEach(function (option, index) {
      var value = 0;
      if (item.word === option.word || item.base === option.base) value = 1;
      else if (item.word.indexOf(option.word) === 0) value = 0.7;
      else if (item.also.some(function (part) { return part.indexOf(option.word) === 0; })) value = 0.5;
      best = Math.max(best, index ? value * 0.6 : value);
    });
    return best;
  }

  /* ---------- Index and ranking ---------- */

  var loading = null;
  var index = null;

  function field(text, weight) { return { words: words(text || ''), weight: weight }; }

  function prepare(data) {
    data.series.forEach(function (item) {
      item.title = item.title.normalize('NFC');
      item.fields = [field(item.title, 100), field(item.summary, 10)];
    });
    data.posts.forEach(function (item) {
      item.title = item.title.normalize('NFC');
      item.fields = [
        field(item.title, 100),
        field(item.series, 45),
        field((item.tags || []).join(' , '), 30),
        field(item.headings.join(' , '), 18),
        field(item.subtitle, 10)
      ];
    });
    return data;
  }

  function load() {
    if (!loading) {
      loading = fetch(urls.index).then(function (response) {
        if (!response.ok) throw new Error('Search index: ' + response.status);
        return response.json();
      }).then(function (data) { index = prepare(data); });
      // Let the next try ask for the file again.
      loading.catch(function () { loading = null; });
    }
    return loading;
  }

  // 0 unless every word of the query is somewhere in the item.
  function score(item, query, phrase) {
    var total = 0;
    var inTitle = 0;
    for (var i = 0; i < query.length; i++) {
      var best = 0;
      var sum = 0;
      item.fields.forEach(function (part, position) {
        var match = 0;
        part.words.forEach(function (word) { match = Math.max(match, closeness(query[i], word)); });
        if (match && position === 0) inTitle++;
        best = Math.max(best, match * part.weight);
        sum += match * part.weight;
      });
      if (!best) return 0;
      total += best + sum * 0.1;
    }
    total /= query.length;
    if (inTitle === query.length) {
      total += 40 + 20 * query.length / Math.max(item.fields[0].words.length, query.length);
      var title = fold(item.title);
      if (title === phrase) total += 60;
      else if (query.length > 1 && title.indexOf(phrase) !== -1) total += 30;
    }
    return total;
  }

  function rank(items, query, phrase) {
    return items.map(function (item) { return { item: item, score: score(item, query, phrase) }; })
      .filter(function (result) { return result.score > 0; })
      .sort(function (a, b) {
        return b.score - a.score || (b.item.date || '').localeCompare(a.item.date || '');
      })
      .map(function (result) { return result.item; });
  }

  function search(text) {
    var query = parseQuery(text);
    var phrase = fold(text.normalize('NFC')).trim().replace(/\s+/g, ' ');
    if (!query.length) return { query: query, series: [], posts: [] };
    return { query: query, series: rank(index.series, query, phrase), posts: rank(index.posts, query, phrase) };
  }

  /* ---------- Building results ---------- */

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text) node.textContent = text;
    return node;
  }

  function link(href, text, className) {
    var node = el('a', className, text);
    node.href = href;
    return node;
  }

  function searchUrl(query) { return urls.search + '?q=' + encodeURIComponent(query); }

  function boldMatches(node, title, query) {
    var at = 0;
    words(title).forEach(function (word) {
      if (!query.some(function (options) { return closeness(options, word) > 0; })) return;
      node.append(title.slice(at, word.start), el('strong', '', title.slice(word.start, word.end)));
      at = word.end;
    });
    node.append(title.slice(at));
  }

  function date(value) {
    return new Date(value + 'T00:00:00Z')
      .toLocaleDateString('en-US', { month: 'short', day: '2-digit', year: 'numeric', timeZone: 'UTC' });
  }

  function resultLink(item, query) {
    var isSeries = item.chapters !== undefined;
    var node = link(item.url, '', 'search-result');
    var title = el('span', 'search-result-title');
    boldMatches(title, item.title, query);
    node.append(title);
    var line = isSeries ? item.summary : item.subtitle;
    if (line) node.append(el('span', 'search-result-sub', line));
    var note = isSeries ? item.chapters + (item.chapters === 1 ? ' chapter' : ' chapters')
      : item.series ? item.series + (item.part !== null ? ', chapter ' + item.part : '')
      : date(item.date);
    node.append(el('span', 'search-result-note', note));
    return node;
  }

  function countText(result) {
    var parts = [];
    var s = result.series.length;
    var p = result.posts.length;
    if (s) parts.push(s + ' series');
    if (p) parts.push(p + (p === 1 ? ' post' : ' posts'));
    return parts.join(' and ');
  }

  function browseMessage(text, detail) {
    var box = el('div', 'search-message');
    box.append(el('p', 'search-message-title', text));
    var help = el('p');
    help.append(detail + ' browse ', link(urls.topics, 'all topics'), ' or ', link(urls.tags, 'all tags'), '.');
    box.append(help);
    return box;
  }

  function popularSearches(onPick) {
    var box = el('div', 'search-popular');
    box.append(el('p', 'search-heading', 'Popular searches'));
    var list = el('ul');
    POPULAR.forEach(function (word) {
      var item = el('li');
      var node = link(searchUrl(word), word);
      node.addEventListener('click', function (event) {
        if (event.metaKey || event.ctrlKey || event.shiftKey) return;
        event.preventDefault();
        onPick(word);
      });
      item.append(node);
      list.append(item);
    });
    box.append(list);
    return box;
  }

  // Connects an input, a results area, and a screen reader status line.
  // `draw(result, text)` shows a result that has at least one match.
  function connect(input, results, status, draw, changed) {
    var timer;

    function say(text) {
      clearTimeout(timer);
      timer = setTimeout(function () { status.textContent = text; }, 300);
    }

    function pick(word) {
      input.value = word;
      input.focus();
      update();
    }

    function render() {
      var text = input.value.trim();
      results.replaceChildren();
      if (!text) {
        results.append(popularSearches(pick));
        say('');
        return;
      }
      var result = search(text);
      if (result.series.length + result.posts.length) {
        draw(result, text);
        say(countText(result) + ' found');
      } else {
        results.append(browseMessage('No results for “' + text + '”', 'Try a shorter or different word, or'));
        say('No results');
      }
    }

    function update() {
      if (changed) changed();
      if (index) return render();
      if (!input.value.trim()) render();
      else if (!results.querySelector('.search-loading')) results.replaceChildren(el('p', 'search-loading', 'Loading posts'));
      load().then(render, function () {
        results.replaceChildren(browseMessage('Search could not load', 'Check your connection and try again, or'));
        say('Search could not load');
      });
    }

    input.addEventListener('input', update);
    return update;
  }

  function searchField(type) {
    var input = el('input', 'search-input');
    input.type = type;
    input.name = 'q';
    input.placeholder = 'Search posts and series';
    input.autocomplete = 'off';
    input.spellcheck = false;
    input.maxLength = 100;
    input.setAttribute('autocapitalize', 'none');
    input.setAttribute('enterkeyhint', 'search');
    input.setAttribute('aria-label', 'Search posts and series');
    return input;
  }

  function searchForm(input) {
    var form = el('form', 'search-form');
    form.action = urls.search;
    form.setAttribute('role', 'search');
    form.append(trigger.querySelector('svg').cloneNode(true), input);
    return form;
  }

  function statusLine() {
    var node = el('p', 'visually-hidden');
    node.setAttribute('role', 'status');
    return node;
  }

  /* ---------- Top bar panel ---------- */

  var trigger = document.querySelector('.site-search');
  var openSearch;

  function buildPanel() {
    var dialog = el('dialog', 'search-panel');
    dialog.setAttribute('aria-label', 'Search');
    var input = searchField('text');
    var form = searchForm(input);
    var close = el('button', 'search-close', 'Close');
    close.type = 'button';
    form.append(close);
    var results = el('div', 'search-results');
    var status = statusLine();
    dialog.append(form, results, status);
    document.body.append(dialog);

    var active = -1;
    var returnTo = null;

    input.setAttribute('role', 'combobox');
    input.setAttribute('aria-autocomplete', 'list');
    input.setAttribute('aria-controls', 'search-list');

    function options() { return results.querySelectorAll('[role="option"]'); }

    function setActive(next) {
      var list = options();
      if (list[active]) list[active].setAttribute('aria-selected', 'false');
      active = next;
      if (list[active]) {
        list[active].setAttribute('aria-selected', 'true');
        list[active].scrollIntoView({ block: 'nearest' });
        input.setAttribute('aria-activedescendant', list[active].id);
      } else {
        input.removeAttribute('aria-activedescendant');
      }
    }

    function draw(result, text) {
      var series = result.series.slice(0, PANEL_MAX_SERIES);
      var posts = result.posts.slice(0, PANEL_MAX - series.length);
      if (posts.length + series.length < PANEL_MAX) series = result.series.slice(0, PANEL_MAX - posts.length);
      var list = el('div');
      list.id = 'search-list';
      list.setAttribute('role', 'listbox');
      list.setAttribute('aria-label', 'Search results');
      [['Series', series], ['Posts', posts]].forEach(function (group) {
        if (!group[1].length) return;
        var box = el('div', 'search-group');
        box.setAttribute('role', 'group');
        box.setAttribute('aria-label', group[0]);
        var heading = el('p', 'search-heading', group[0]);
        heading.setAttribute('aria-hidden', 'true');
        box.append(heading);
        group[1].forEach(function (item) { box.append(resultLink(item, result.query)); });
        list.append(box);
      });
      list.append(link(searchUrl(text), 'See all results', 'search-all'));
      list.querySelectorAll('a').forEach(function (node, position) {
        node.id = 'search-option-' + position;
        node.setAttribute('role', 'option');
        node.setAttribute('aria-selected', 'false');
        node.tabIndex = -1;
      });
      results.append(list);
      results.scrollTop = 0;
    }

    var update = connect(input, results, status, draw, function () { setActive(-1); });

    // The list only exists while there are results.
    new MutationObserver(function () {
      input.setAttribute('aria-expanded', String(!!options().length));
    }).observe(results, { childList: true });
    input.setAttribute('aria-expanded', 'false');

    input.addEventListener('keydown', function (event) {
      if (event.isComposing) return;
      var count = options().length;
      if (event.key === 'ArrowDown' && count) setActive(active + 1 >= count ? 0 : active + 1);
      else if (event.key === 'ArrowUp' && count) setActive(active <= 0 ? count - 1 : active - 1);
      else if (event.key === 'Enter' && options()[active]) options()[active].click();
      else return;
      event.preventDefault();
    });
    // Enter without a chosen result opens the full results page.
    form.addEventListener('submit', function (event) {
      if (!input.value.trim()) event.preventDefault();
    });
    close.addEventListener('click', function () { dialog.close(); });
    // The panel has no padding, so a click on the dialog itself is outside it.
    dialog.addEventListener('mousedown', function (event) { if (event.target === dialog) dialog.close(); });
    dialog.addEventListener('close', function () { if (returnTo) returnTo.focus({ preventScroll: true }); });

    return function (from) {
      if (dialog.open) return;
      returnTo = from;
      dialog.showModal();
      input.focus();
      input.select();
      update();
    };
  }

  /* ---------- /search/ page ---------- */

  function buildPage(page) {
    var input = searchField('search');
    var form = searchForm(input);
    var count = el('p', 'search-count');
    var results = el('div', 'search-results');
    var status = statusLine();

    function draw(result, text) {
      count.textContent = countText(result) + ' for “' + text + '”';
      [['Series', result.series], ['Posts', result.posts]].forEach(function (group) {
        if (!group[1].length) return;
        var section = el('section', 'search-group');
        section.append(el('h2', '', group[0]));
        var list = el('ul');
        group[1].forEach(function (item) {
          var row = el('li');
          row.append(resultLink(item, result.query));
          list.append(row);
        });
        section.append(list);
        results.append(section);
      });
    }

    var update = connect(input, results, status, draw, function () {
      count.textContent = '';
      var text = input.value.trim();
      history.replaceState(history.state, '', text ? searchUrl(text) : urls.search);
    });

    form.addEventListener('submit', function (event) { event.preventDefault(); });
    // Arrows move between the input and the result links.
    page.addEventListener('keydown', function (event) {
      var step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
      if (!step || event.isComposing) return;
      var stops = [input].concat(Array.prototype.slice.call(results.querySelectorAll('a')));
      var next = stops[stops.indexOf(document.activeElement) + step];
      if (!next || stops.indexOf(document.activeElement) === -1) return;
      event.preventDefault();
      next.focus();
    });

    page.replaceChildren(form, count, results, status);
    input.value = (new URLSearchParams(location.search).get('q') || '').slice(0, 100);
    if (!input.value) input.focus();
    update();
    return function () {
      window.scrollTo(0, 0);
      input.focus();
      input.select();
    };
  }

  /* ---------- Opening ---------- */

  var page = document.querySelector('.search-page');
  if (page) openSearch = buildPage(page);
  else {
    trigger.setAttribute('role', 'button');
    trigger.setAttribute('aria-haspopup', 'dialog');
  }
  trigger.setAttribute('aria-keyshortcuts', '/ Control+K Meta+K');

  function open(from) {
    if (!openSearch) openSearch = buildPanel();
    openSearch(from);
  }

  trigger.addEventListener('click', function (event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    open(trigger);
  });
  trigger.addEventListener('keydown', function (event) {
    if (event.key !== ' ') return;
    event.preventDefault();
    open(trigger);
  });

  function isTyping(node) {
    return !!node && (node.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(node.tagName));
  }

  document.addEventListener('keydown', function (event) {
    if (event.defaultPrevented || event.isComposing || event.altKey || isTyping(event.target)) return;
    var command = event.metaKey || event.ctrlKey;
    if (command ? event.shiftKey || event.key.toLowerCase() !== 'k' : event.key !== '/') return;
    if (document.querySelector('dialog[open]')) return;
    event.preventDefault();
    var from = document.activeElement;
    open(from && from !== document.body ? from : trigger);
  });
})();
