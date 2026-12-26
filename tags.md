---
layout: page
title: Tags
permalink: /tags/
# Tags that were merged, as old:new. Links to the old tag open the new one.
merged_tags:
  - "cicd:ci-cd"
  - "deployments:deployment"
  - "upgrades:upgrade"
---

{% assign all_tags = "" | split: "" %}
{% for post in site.articles %}{% for tag in post.tags %}{% unless all_tags contains tag %}{% assign all_tags = all_tags | push: tag %}{% endunless %}{% endfor %}{% endfor %}
{% assign all_tags = all_tags | sort_natural %}
{% assign tag_counts = "" | split: "" %}
{% assign popular = "" | split: "" %}
{% capture tag_sections %}
{% for tag in all_tags %}
{% assign posts = site.articles | where_exp: "post", "post.tags contains tag" | sort: "date" | reverse %}
{% assign tag_counts = tag_counts | push: posts.size %}
{% if posts.size >= 10 %}{% assign rank = 10000 | minus: posts.size | append: "|" | append: tag | append: "|" | append: posts.size %}{% assign popular = popular | push: rank %}{% endif %}
<section class="tag-posts" id="{{ tag }}">
{% for pair in page.merged_tags %}{% assign merged = pair | split: ":" %}{% if merged[1] == tag %}<span class="tag-alias" id="{{ merged[0] }}"></span>{% endif %}{% endfor %}
<a class="tag-back" href="#all-tags">← All tags</a>
<h2 tabindex="-1">{{ tag }}</h2>
<p class="tag-total">{{ posts.size }} post{% if posts.size != 1 %}s{% endif %}</p>
{% capture tag_series %}{% for s in site.data.series %}{% assign in_series = posts | where: "series", s.key %}{% if in_series.size > 0 %}<li><a href="{{ s.url | relative_url }}">{{ s.title }}</a><span class="tag-post-note">{{ in_series.size }} chapter{% if in_series.size != 1 %}s{% endif %} with this tag</span></li>{% endif %}{% endfor %}{% endcapture %}
{% if tag_series != "" %}<h3>Series</h3>
<ul class="tag-post-list">{{ tag_series }}</ul>{% endif %}
<h3>Posts</h3>
<ul class="tag-post-list">{% for post in posts %}<li><div><a href="{{ post.url | relative_url }}">{{ post.title }}</a>{% if post.series %}{% assign s = site.data.series | where: "key", post.series | first %}<span class="tag-post-note">{{ s.title | default: post.series }}{% if post.part %}, chapter {{ post.part }}{% endif %}</span>{% endif %}</div><time class="tag-post-note" datetime="{{ post.date | date: '%Y-%m-%d' }}">{{ post.date | date: "%b %d, %Y" }}</time></li>{% endfor %}</ul>
</section>
{% endfor %}
{% endcapture %}
{% assign popular = popular | sort %}

<div class="tags-page">
<script>document.documentElement.classList.add('has-js');</script>
<div class="tags-index" id="all-tags">
<p class="tags-intro">Pick a tag to see its posts, or follow a <a href="{{ '/series/' | relative_url }}">series</a> from the start.</p>
<div class="tag-search" hidden>
<label for="tag-filter">Find a tag</label>
<input id="tag-filter" type="search" autocomplete="off" autocapitalize="none" spellcheck="false">
<p class="tag-search-status" role="status"></p>
</div>
<section class="tag-popular-section">
<h2>Popular</h2>
<ul class="tag-popular">{% for item in popular %}{% assign t = item | split: "|" %}<li><a href="#{{ t[1] }}">{{ t[1] }} <span class="tag-count">{{ t[2] }}<span class="visually-hidden"> posts</span></span></a></li>{% endfor %}</ul>
</section>
<section>
<h2>All tags</h2>
{% assign letter = "" %}{% for tag in all_tags %}{% assign first = tag | slice: 0 | upcase %}{% if first != letter %}{% unless forloop.first %}</ul></div>{% endunless %}{% assign letter = first %}<div class="tag-letter"><h3>{{ letter }}</h3><ul>{% endif %}<li data-search="{{ tag }}{% for pair in page.merged_tags %}{% assign merged = pair | split: ':' %}{% if merged[1] == tag %} {{ merged[0] }}{% endif %}{% endfor %}"><a href="#{{ tag }}">{{ tag }}</a><span class="tag-count">{{ tag_counts[forloop.index0] }}<span class="visually-hidden"> post{% if tag_counts[forloop.index0] != 1 %}s{% endif %}</span></span></li>{% if forloop.last %}</ul></div>{% endif %}{% endfor %}
</section>
</div>
{{ tag_sections }}
<script>
(function () {
  var root = document.querySelector('.tags-page');
  var input = document.getElementById('tag-filter');
  var status = root.querySelector('.tag-search-status');
  var popular = root.querySelector('.tag-popular-section');
  var letters = root.querySelectorAll('.tag-letter');
  var pageTitle = document.title;
  var open = null;
  var listScroll = 0;
  var lastLink = null;

  // The section for the tag in the address, including merged tags.
  function sectionFromHash() {
    var id = location.hash.slice(1);
    try { id = decodeURIComponent(id); } catch (e) { return null; }
    var target = id && document.getElementById(id);
    return target ? target.closest('.tag-posts') : null;
  }

  function show(moveFocus) {
    var next = sectionFromHash();
    if (next === open) return;
    if (open) open.classList.remove('is-open');
    if (next) next.classList.add('is-open');
    root.classList.toggle('is-tag', !!next);
    open = next;
    document.title = next ? next.querySelector('h2').textContent + ' | ' + pageTitle : pageTitle;
    if (!moveFocus) return;
    if (next) {
      window.scrollTo(0, 0);
      next.querySelector('h2').focus({ preventScroll: true });
    } else {
      window.scrollTo(0, listScroll);
      (lastLink || input).focus({ preventScroll: true });
    }
  }

  function simplify(text) { return text.toLowerCase().replace(/[^a-z0-9]/g, ''); }

  function filter() {
    var query = simplify(input.value);
    var matches = 0;
    letters.forEach(function (group) {
      var visible = 0;
      group.querySelectorAll('li').forEach(function (item) {
        var hit = item.dataset.search.split(' ').some(function (name) { return simplify(name).indexOf(query) !== -1; });
        item.hidden = !hit;
        if (hit) visible++;
      });
      group.hidden = !visible;
      matches += visible;
    });
    popular.hidden = !!query;
    status.textContent = !query ? '' : matches ? matches + (matches === 1 ? ' tag matches' : ' tags match') : 'No tag matches. Try a shorter word.';
  }

  // Enter opens the exact match, or the only one left.
  input.addEventListener('keydown', function (event) {
    if (event.key !== 'Enter' || !simplify(input.value)) return;
    var items = Array.prototype.slice.call(root.querySelectorAll('.tag-letter li:not([hidden])'));
    var exact = items.filter(function (item) {
      return item.dataset.search.split(' ').some(function (name) { return simplify(name) === simplify(input.value); });
    });
    var choice = exact[0] || (items.length === 1 && items[0]);
    if (choice) choice.querySelector('a').click();
  });
  input.addEventListener('input', filter);

  root.querySelector('.tags-index').addEventListener('click', function (event) {
    var link = event.target.closest('a[href^="#"]');
    if (link) { lastLink = link; listScroll = window.scrollY; }
  });
  window.addEventListener('hashchange', function () { show(true); });

  root.querySelector('.tag-search').hidden = false;
  filter();
  show(false);
})();
</script>
</div>
