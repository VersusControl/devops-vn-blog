---
layout: page
title: "Series"
permalink: /series/
---

Every series on the site, in the order we suggest learning them.

{% assign groups = site.data.series | group_by: "group" %}
<nav class="series-overview" aria-label="All series">
{% for g in groups %}
  <div class="series-overview-group">
    <a class="series-overview-name" href="#{{ g.name | slugify }}">{{ g.name }}</a>
    <ul class="series-overview-list">
      {% for s in g.items %}<li><a href="{{ s.url | relative_url }}">{{ s.title }}</a></li>{% endfor %}
    </ul>
  </div>
{% endfor %}
</nav>

{% for g in groups %}
<section class="series-group" id="{{ g.name | slugify }}">
  <h2>{{ g.name }}</h2>
  {% for s in g.items %}
  {% assign posts = site.articles | where: "series", s.key | sort: "part" %}
  {% assign first = posts | first %}
  <article class="series-row">
    <a class="series-row-cover" href="{{ s.url | relative_url }}" tabindex="-1" aria-hidden="true"><img src="{{ s.cover | relative_url }}" alt="" loading="lazy"></a>
    <div>
      <h3 class="series-row-title"><a href="{{ s.url | relative_url }}">{{ s.title }}</a></h3>
      <p class="series-row-summary">{{ s.summary }}</p>
      <p class="series-row-meta"><span>{{ s.level }}</span><span>{{ posts.size }} chapter{% if posts.size != 1 %}s{% endif %}</span>{% if s.status %}<span class="series-row-status">{{ s.status }}</span>{% endif %}</p>
      <div class="series-row-actions">
        {% if first %}<a class="series-row-start" href="{{ first.url | relative_url }}">Start reading<span class="visually-hidden"> {{ s.title }}</span></a>{% endif %}
        <a class="series-row-all" href="{{ s.url | relative_url }}">All chapters<span class="visually-hidden"> of {{ s.title }}</span></a>
      </div>
    </div>
  </article>
  {% endfor %}
</section>
{% endfor %}
