---
layout: page
title: Topics
permalink: /topics/
---

{% capture topic_rows %}{% for topic in site.data.topics %}{% include topic-posts.html topic=topic %}{% if topic_posts.size > 0 %}<li><a href="#{{ topic.slug }}">{{ topic.name }}</a><span class="topic-row-text">{{ topic.description }}</span><span class="topic-row-count">{{ topic_posts.size }} post{% if topic_posts.size != 1 %}s{% endif %}</span></li>{% endif %}{% endfor %}{% endcapture %}
{% capture topic_switch %}{% for topic in site.data.topics %}{% include topic-posts.html topic=topic %}{% if topic_posts.size > 0 %}<li><a href="#{{ topic.slug }}">{{ topic.name }}</a></li>{% endif %}{% endfor %}{% endcapture %}

<div class="tags-page topics-page">
<script>document.documentElement.classList.add('has-js');</script>
<div class="tags-index" id="all-topics">
<p class="tags-intro">Pick a topic to see its series and posts. Looking for something narrower? <a href="{{ '/tags/' | relative_url }}">Browse all tags</a>.</p>
<ul class="topic-rows">{{ topic_rows }}</ul>
</div>
<nav class="topic-switch" aria-label="Topics">
<a class="tag-back" href="#all-topics">← All topics</a>
<ul>{{ topic_switch }}</ul>
</nav>
{% for topic in site.data.topics %}
{% include topic-posts.html topic=topic %}
{% if topic_posts.size > 0 %}
{% assign posts = topic_posts | sort: "date" | reverse %}
{% assign series_count = 0 %}
{% assign chapter_count = 0 %}
{% assign listed = "" | split: "" %}
{% capture series_rows %}{% for s in site.data.series %}{% assign chapters = site.articles | where: "series", s.key %}{% assign tagged = posts | where: "series", s.key %}{% assign twice = tagged.size | times: 2 %}{% if twice > chapters.size %}{% assign series_count = series_count | plus: 1 %}{% assign chapter_count = chapter_count | plus: tagged.size %}{% assign listed = listed | push: s.key %}
<article class="series-row series-row--compact">
<a class="series-row-cover" href="{{ s.url | relative_url }}" tabindex="-1" aria-hidden="true"><img src="{{ s.cover | relative_url }}" alt="" loading="lazy"></a>
<div>
<h4 class="series-row-title"><a href="{{ s.url | relative_url }}">{{ s.title }}</a></h4>
<p class="series-row-summary">{{ s.summary }}</p>
<p class="series-row-meta"><span>{{ s.level }}</span><span>{{ chapters.size }} chapter{% if chapters.size != 1 %}s{% endif %}</span>{% if s.status %}<span class="series-row-status">{{ s.status }}</span>{% endif %}</p>
</div>
</article>{% endif %}{% endfor %}{% endcapture %}
<section class="tag-posts" id="{{ topic.slug }}">
<h2 tabindex="-1">{{ topic.name }}</h2>
<p class="topic-description">{{ topic.description }}</p>
<p class="tag-total">{{ posts.size }} post{% if posts.size != 1 %}s{% endif %}{% if series_count > 0 %}, {% if chapter_count == posts.size %}all{% else %}{{ chapter_count }}{% endif %} in {% if series_count == 1 %}one series{% else %}{{ series_count }} series{% endif %}{% endif %}</p>
{% if series_count > 0 %}
<h3>Series</h3>
<div class="topic-series">{{ series_rows }}</div>
{% endif %}
{% if chapter_count < posts.size %}
<h3>Posts</h3>
<ul class="tag-post-list">{% for post in posts %}{% unless post.series and listed contains post.series %}<li><div class="topic-post"><a href="{{ post.url | relative_url }}">{{ post.title }}</a>{% if post.subtitle %}<span class="tag-post-note topic-post-sub">{{ post.subtitle }}</span>{% endif %}{% if post.series %}{% assign s = site.data.series | where: "key", post.series | first %}<span class="tag-post-note">{{ s.title | default: post.series }}{% if post.part %}, chapter {{ post.part }}{% endif %}</span>{% endif %}</div><time class="tag-post-note" datetime="{{ post.date | date: '%Y-%m-%d' }}">{{ post.date | date: "%b %d, %Y" }}</time></li>{% endunless %}{% endfor %}</ul>
{% endif %}
</section>
{% endif %}
{% endfor %}
<script>
(function () {
  var root = document.querySelector('.topics-page');
  var index = document.getElementById('all-topics');
  var links = root.querySelectorAll('.topic-switch li a');
  var pageTitle = document.title;
  var open = null;
  var listScroll = 0;
  var lastLink = null;

  // An unknown hash, such as an old topic with no posts, shows the overview.
  function sectionFromHash() {
    var target = document.getElementById(location.hash.slice(1));
    return target && target.classList.contains('tag-posts') ? target : null;
  }

  function show(moveFocus) {
    var next = sectionFromHash();
    if (next === open) return;
    if (open) open.classList.remove('is-open');
    if (next) next.classList.add('is-open');
    root.classList.toggle('is-tag', !!next);
    open = next;
    links.forEach(function (link) {
      if (next && link.hash === '#' + next.id) link.setAttribute('aria-current', 'true');
      else link.removeAttribute('aria-current');
    });
    document.title = next ? next.querySelector('h2').textContent + ' | ' + pageTitle : pageTitle;
    if (!moveFocus) return;
    if (next) {
      window.scrollTo(0, 0);
      next.querySelector('h2').focus({ preventScroll: true });
    } else {
      window.scrollTo(0, listScroll);
      (lastLink || index.querySelector('.topic-rows a')).focus({ preventScroll: true });
    }
  }

  index.addEventListener('click', function (event) {
    var link = event.target.closest('a[href^="#"]');
    if (link) { lastLink = link; listScroll = window.scrollY; }
  });
  window.addEventListener('hashchange', function () { show(true); });
  show(false);
})();
</script>
</div>
