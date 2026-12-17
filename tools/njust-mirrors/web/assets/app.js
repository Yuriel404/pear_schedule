(() => {
  'use strict';

  const state = {
    sources: [],
    sourceId: null,
    index: null,
    q: '',
    group: '',
    sort: 'date_desc',
    limit: 20,
    items: [],
    total: 0,
    hasMore: false,
    loading: false,
    error: null,
    retry: null,
    itemsSeq: 0,
    detailSeq: 0,
  };

  const els = {};

  const pad2 = (n) => String(n).padStart(2, '0');

  function fmtDateTime(raw) {
    if (!raw) return '—';
    const d = new Date(raw);
    if (Number.isNaN(d.getTime())) return String(raw);
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }

  function fmtDuration(ms) {
    if (ms === null || ms === undefined || Number.isNaN(Number(ms))) return '—';
    const n = Number(ms);
    return n < 1000 ? `${Math.round(n)} ms` : `${(n / 1000).toFixed(1)} s`;
  }

  function safeHttpUrl(raw) {
    try {
      const u = new URL(String(raw), window.location.origin);
      return u.protocol === 'http:' || u.protocol === 'https:' ? u.href : null;
    } catch (_) {
      return null;
    }
  }

  const CLIENT_ALLOWED_TAGS = new Set([
    'p', 'br', 'div', 'span', 'strong', 'b', 'em', 'i', 'u', 's', 'del',
    'sub', 'sup', 'mark', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
    'ul', 'ol', 'li', 'blockquote', 'pre', 'code', 'hr',
    'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td', 'caption',
    'colgroup', 'col', 'a', 'img', 'figure', 'figcaption', 'section',
    'article',
  ]);
  const CLIENT_DROP_SELECTOR =
    'script,style,iframe,object,embed,form,input,button,textarea,select,link,meta,noscript,base,template';

  /**
   * 控制台端的第二道 HTML 清洗：按与后端相同的白名单保留标签/属性，
   * 未知标签只保留文字，链接只接受 http/https/mailto/站内相对路径，
   * 图片只接受 http/https。真正的主防线仍是服务端 sanitizeContentHtml。
   */
  function sanitizeClientHtml(html) {
    const template = document.createElement('template');
    template.innerHTML = html;
    template.content.querySelectorAll(CLIENT_DROP_SELECTOR).forEach((el) => el.remove());
    const elements = [...template.content.querySelectorAll('*')].reverse();
    for (const el of elements) {
      const tag = el.tagName.toLowerCase();
      if (!CLIENT_ALLOWED_TAGS.has(tag)) {
        const parent = el.parentNode;
        if (!parent) continue;
        while (el.firstChild) parent.insertBefore(el.firstChild, el);
        parent.removeChild(el);
        continue;
      }
      for (const attr of [...el.attributes]) {
        const name = attr.name.toLowerCase();
        const value = attr.value.trim();
        let keep = name === 'title';
        if (tag === 'a' && name === 'href') keep = true;
        if (tag === 'img' && (name === 'src' || name === 'alt')) keep = true;
        if (
          (tag === 'td' || tag === 'th') &&
          ['colspan', 'rowspan', 'headers', 'scope'].includes(name)
        ) {
          keep = true;
        }
        if ((tag === 'col' || tag === 'colgroup') && name === 'span') keep = true;
        if (tag === 'ol' && name === 'start') keep = true;
        if (!keep) {
          el.removeAttribute(attr.name);
          continue;
        }
        if (name === 'href' && !/^(https?:|mailto:|\/(?!\/)|#)/i.test(value)) {
          el.removeAttribute(attr.name);
        }
        if (name === 'src' && !/^https?:/i.test(value)) {
          el.removeAttribute(attr.name);
        }
      }
      if (tag === 'img' && !el.hasAttribute('src')) {
        el.remove();
        continue;
      }
      if (tag === 'a' && el.hasAttribute('href')) {
        el.setAttribute('target', '_blank');
        el.setAttribute('rel', 'noopener noreferrer');
      }
      if (tag === 'img') {
        el.setAttribute('loading', 'lazy');
        el.setAttribute('referrerpolicy', 'no-referrer');
      }
    }
    return template.content;
  }

  function node(tag, className, text) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (text !== undefined && text !== null) el.textContent = String(text);
    return el;
  }

  function clear(el) {
    while (el.firstChild) el.removeChild(el.firstChild);
  }

  async function getJson(url) {
    let res;
    try {
      res = await fetch(url, { headers: { Accept: 'application/json' }, cache: 'no-store' });
    } catch (_) {
      throw new Error('连不上本机镜像服务，请确认服务已启动');
    }
    let data = null;
    try {
      data = await res.json();
    } catch (_) {
      data = null;
    }
    if (!res.ok) {
      throw new Error((data && data.error) || `请求失败（HTTP ${res.status}）`);
    }
    return data;
  }

  function stateCard(title, description, spinner) {
    const card = node('div', 'state-card');
    if (spinner) card.appendChild(node('span', 'spinner'));
    card.appendChild(node('h3', 'state-title', title));
    if (description) card.appendChild(node('p', 'state-desc', description));
    return card;
  }

  function errorCard(message, retry) {
    const card = stateCard('读取失败', message || '请求没有返回结果');
    if (typeof retry === 'function') {
      const wrap = node('div', 'state-actions');
      const btn = node('button', 'button primary', '重试');
      btn.type = 'button';
      btn.addEventListener('click', retry);
      wrap.appendChild(btn);
      card.appendChild(wrap);
    }
    return card;
  }

  function currentSource() {
    return state.sources.find((source) => source.id === state.sourceId) || null;
  }

  // ---------- 侧栏 ----------

  function renderSources() {
    clear(els.sourceList);
    if (state.sources.length === 0) {
      els.sourceList.appendChild(node('p', 'side-empty', '还没有注册数据源'));
      return;
    }
    for (const source of state.sources) {
      const btn = node('button', 'source-button');
      btn.type = 'button';
      btn.setAttribute('aria-current', source.id === state.sourceId ? 'true' : 'false');

      const row = node('span', 'source-row');
      row.appendChild(node('span', 'source-name', source.name || source.id));
      row.appendChild(
        node('span', 'source-count', source.item_count ? `${source.item_count} 条` : '空'),
      );
      btn.appendChild(row);

      let statusText = '尚未抓取';
      if (source.last_run && source.last_run.status === 'error') statusText = '最近一次失败';
      else if (source.generated_at) statusText = `更新于 ${fmtDateTime(source.generated_at).slice(0, 10)}`;
      btn.appendChild(node('span', 'source-meta-line', statusText));

      btn.addEventListener('click', () => {
        if (source.id !== state.sourceId) selectSource(source.id);
      });
      els.sourceList.appendChild(btn);
    }
  }

  function statusRow(label, value, extraClass) {
    const row = node('div', 'status-row');
    row.appendChild(node('span', 'status-label', label));
    row.appendChild(node('span', `status-value${extraClass ? ` ${extraClass}` : ''}`, value));
    return row;
  }

  function renderStatus() {
    clear(els.statusCard);
    const source = currentSource();
    if (!source) {
      els.statusCard.appendChild(node('p', 'status-empty', '未选择数据源'));
      return;
    }
    const index = state.index;
    const lastRun = index && index.last_run ? index.last_run : null;

    let pillClass = '';
    let pillText = '尚未抓取';
    if (lastRun && lastRun.status === 'ok') {
      pillClass = 'ok';
      pillText = '运行正常';
    } else if (lastRun && lastRun.status === 'error') {
      pillClass = 'error';
      pillText = '上次失败';
    }
    const pill = node('span', `status-pill${pillClass ? ` ${pillClass}` : ''}`);
    pill.appendChild(node('span', 'dot'));
    pill.appendChild(node('span', '', pillText));
    els.statusCard.appendChild(pill);

    if (!index) {
      els.statusCard.appendChild(node('p', 'status-empty', '数据索引读取失败'));
      return;
    }

    els.statusCard.appendChild(
      statusRow('最近检查', lastRun ? fmtDateTime(lastRun.finished_at) : '—'),
    );
    els.statusCard.appendChild(
      statusRow('数据快照', index.generated_at ? fmtDateTime(index.generated_at) : '—'),
    );
    els.statusCard.appendChild(
      statusRow('收录', `${index.item_count ?? 0} 条 · ${index.group_count ?? 0} 个栏目`),
    );
    if (lastRun) {
      els.statusCard.appendChild(statusRow('耗时', fmtDuration(lastRun.duration_ms)));
      if (lastRun.changed !== undefined) {
        els.statusCard.appendChild(
          statusRow('本次变化', lastRun.changed ? '数据有更新' : '与上次一致'),
        );
      }
      if (lastRun.status === 'error' && lastRun.error) {
        els.statusCard.appendChild(node('p', 'status-error', `错误：${lastRun.error}`));
      }
    }
    if (!index.item_count) {
      els.statusCard.appendChild(
        node('p', 'status-empty', '还没有已发布数据，运行一次 crawl 即可生成。'),
      );
    }
  }

  // ---------- 顶栏与筛选 ----------

  function renderHeader() {
    const source = currentSource();
    const index = state.index;
    const name = (index && index.name) || (source && source.name) || '公开信息镜像';
    els.sourceTitle.textContent = name;
    document.title = `${name} · 校园镜像`;

    els.sourceDescription.textContent =
      (index && index.description) ||
      (source && source.description) ||
      '选择左侧数据源开始查询。';

    const home = safeHttpUrl((index && index.homepage) || (source && source.homepage));
    if (home) {
      els.sourceHomepage.href = home;
      els.sourceHomepage.hidden = false;
    } else {
      els.sourceHomepage.hidden = true;
      els.sourceHomepage.removeAttribute('href');
    }

    const last = index && index.last_run;
    els.refreshNote.textContent = last
      ? `最近检查 ${fmtDateTime(last.finished_at)}`
      : '尚未抓取';
  }

  function renderGroupTabs() {
    clear(els.groupTabs);
    if (!state.index) {
      els.groupTabs.hidden = true;
      return;
    }
    const groups = Array.isArray(state.index.groups) ? state.index.groups : [];
    if (groups.length === 0) {
      els.groupTabs.hidden = true;
      return;
    }
    els.groupTabs.hidden = false;
    if (state.group && !groups.some((group) => group.key === state.group)) state.group = '';

    const addChip = (key, label, count, pressed) => {
      const chip = node('button', 'chip');
      chip.type = 'button';
      chip.setAttribute('aria-pressed', pressed ? 'true' : 'false');
      chip.appendChild(node('span', '', label));
      if (count !== undefined && count !== null && count !== '') {
        chip.appendChild(node('span', 'count', String(count)));
      }
      chip.addEventListener('click', () => {
        if (state.group === key) return;
        state.group = key;
        renderGroupTabs();
        loadItems(true);
      });
      els.groupTabs.appendChild(chip);
    };

    addChip('', '全部', state.index.item_count ?? '', state.group === '');
    for (const group of groups) {
      const key = group.key || group.name || '';
      addChip(key, group.name || key || '未分组', group.fetched ?? '', state.group === key);
    }
  }

  function renderResultBar() {
    if (state.loading && state.items.length === 0) {
      els.resultCount.textContent = '正在读取…';
    } else if (state.error && state.items.length === 0) {
      els.resultCount.textContent = '读取失败';
    } else {
      els.resultCount.textContent = `共 ${state.total} 条 · 已显示 ${state.items.length} 条`;
    }
    const filters = [];
    if (state.q) filters.push(`搜索「${state.q}」`);
    if (state.group) {
      const groups = (state.index && state.index.groups) || [];
      const hit = groups.find((group) => group.key === state.group);
      filters.push(`栏目：${hit ? hit.name : state.group}`);
    }
    els.activeFilter.textContent = filters.join(' · ');
  }

  // ---------- 结果列表 ----------

  function renderNotice(item) {
    const btn = node('button', 'notice');
    btn.type = 'button';
    btn.dataset.id = String(item.id);
    btn.title = '查看详情';

    const dateRaw = /^\d{4}-\d{2}-\d{2}$/.test(String(item.date || '')) ? String(item.date) : '';
    const date = node('div', 'notice-date');
    date.appendChild(node('span', 'notice-day', dateRaw ? dateRaw.slice(8, 10) : '—'));
    date.appendChild(
      node('span', 'notice-ym', dateRaw ? dateRaw.slice(0, 7).replace('-', '.') : '日期未知'),
    );

    const body = node('div', 'notice-body');
    const meta = node('div', 'notice-meta');
    const badge = node('span', 'badge');
    badge.dataset.group = item.group_key || 'other';
    badge.textContent = item.group || '未分类';
    meta.appendChild(badge);

    const flags = node('span', 'notice-flags');
    if (item.has_detail) flags.appendChild(node('span', 'flag ok', '已收录详情'));
    if (Number(item.attachments_count) > 0) {
      flags.appendChild(node('span', 'flag', `${item.attachments_count} 个附件`));
    }
    meta.appendChild(flags);
    body.appendChild(meta);
    body.appendChild(node('h3', 'notice-title', item.title || '（无标题）'));
    if (item.summary && String(item.summary).trim()) {
      body.appendChild(node('p', 'notice-summary', String(item.summary).trim()));
    }

    const arrow = node('span', 'notice-arrow', '→');
    arrow.setAttribute('aria-hidden', 'true');

    btn.appendChild(date);
    btn.appendChild(body);
    btn.appendChild(arrow);
    btn.addEventListener('click', () => openDetail(String(item.id)));
    return btn;
  }

  function updateLoadMore() {
    if (state.loading) {
      els.loadMore.hidden = state.items.length === 0;
      els.loadMore.disabled = true;
      els.loadMore.textContent = '加载中…';
    } else {
      els.loadMore.hidden = !state.hasMore;
      els.loadMore.disabled = false;
      els.loadMore.textContent = `加载更多（已显示 ${state.items.length} / ${state.total}）`;
    }
  }

  function renderResults() {
    clear(els.results);

    if (state.loading && state.items.length === 0) {
      els.results.appendChild(
        stateCard('正在读取…', '稍等，正在从本机镜像服务取回已发布的数据。', true),
      );
      updateLoadMore();
      return;
    }
    if (state.error && state.items.length === 0) {
      els.results.appendChild(errorCard(state.error.message || String(state.error), state.retry));
      updateLoadMore();
      return;
    }
    if (state.items.length === 0) {
      const filtered = Boolean(state.q || state.group);
      const title = filtered ? '没有匹配的条目' : '还没有已发布的数据';
      const desc = filtered
        ? '试试更短的关键词，或清除搜索与栏目筛选。'
        : '抓取任务执行后，这里会出现公开通知。可以在终端运行 node bin/mirror.js crawl 抓取一次。';
      const card = stateCard(title, desc);
      if (filtered) {
        const wrap = node('div', 'state-actions');
        const btn = node('button', 'button ghost', '清除筛选');
        btn.type = 'button';
        btn.addEventListener('click', clearFilters);
        wrap.appendChild(btn);
        card.appendChild(wrap);
      }
      els.results.appendChild(card);
      updateLoadMore();
      return;
    }

    for (const item of state.items) els.results.appendChild(renderNotice(item));
    if (state.error) {
      const row = node('div', 'inline-error');
      row.appendChild(node('span', '', `加载更多失败：${state.error.message || state.error}`));
      const btn = node('button', 'button ghost', '重试');
      btn.type = 'button';
      btn.addEventListener('click', state.retry);
      row.appendChild(btn);
      els.results.appendChild(row);
    }
    updateLoadMore();
  }

  // ---------- 详情 ----------

  function renderDetail(item) {
    els.detailTitle.textContent = item.title || '通知详情';
    if (item.group) {
      els.detailBadge.hidden = false;
      els.detailBadge.dataset.group = item.group_key || 'other';
      els.detailBadge.textContent = item.group;
    } else {
      els.detailBadge.hidden = true;
    }
    els.detailDate.textContent = item.date || '';

    clear(els.detailMeta);
    const entries =
      item.meta && typeof item.meta === 'object'
        ? Object.entries(item.meta).filter(([, value]) => String(value || '').trim())
        : [];
    for (const [key, value] of entries) {
      const chip = node('span', 'meta-item');
      chip.appendChild(node('span', '', key));
      chip.appendChild(node('b', '', String(value)));
      els.detailMeta.appendChild(chip);
    }
    els.detailMeta.hidden = entries.length === 0;

    const summary = String(item.summary || '').trim();
    els.detailSummary.hidden = !summary;
    els.detailSummary.textContent = summary;

    clear(els.detailContent);
    const contentText = String(item.content_text || '').trim();
    const contentHtml =
      typeof item.content_html === 'string' ? item.content_html.trim() : '';
    const hasRichHtml =
      Boolean(contentHtml) &&
      (/<(table|img|ul|ol|h[1-6]|blockquote|pre)\b/i.test(contentHtml) ||
        contentHtml.replace(/<[^>]*>/g, '').trim().length > 0);
    if (hasRichHtml) {
      els.detailContent.appendChild(sanitizeClientHtml(contentHtml));
    } else if (contentText) {
      const paragraphs = contentText
        .split(/\n+/)
        .map((line) => line.trim())
        .filter(Boolean);
      for (const paragraph of paragraphs) {
        els.detailContent.appendChild(node('p', '', paragraph));
      }
    } else {
      let note;
      if (!item.has_detail) {
        note = '这条通知尚未抓取详情（外站原文或等待重试）。点击下方「打开原文」查看完整内容。';
      } else if (Array.isArray(item.attachments) && item.attachments.length > 0) {
        note = '本条正文为附件（PDF / 文档），请通过下方附件查看。';
      } else {
        note = '详情已抓取，但正文文本为空。点击下方「打开原文」查看完整内容。';
      }
      els.detailContent.appendChild(node('p', 'detail-empty', note));
    }

    const attachments = Array.isArray(item.attachments)
      ? item.attachments.filter((attachment) => attachment && attachment.url)
      : [];
    clear(els.detailAttachments);
    if (attachments.length > 0) {
      els.detailAttachmentsWrap.hidden = false;
      for (const attachment of attachments) {
        const li = node('li');
        const localFile =
          typeof attachment.file === 'string' &&
          /^[A-Za-z0-9._-]+$/.test(attachment.file)
            ? attachment.file
            : null;
        const safe = safeHttpUrl(attachment.url);
        const targetUrl = localFile
          ? `/api/sources/${encodeURIComponent(state.sourceId)}/files/${encodeURIComponent(localFile)}`
          : safe;
        if (targetUrl) {
          const link = node('a', 'attachment-link');
          link.href = targetUrl;
          link.target = '_blank';
          link.rel = 'noopener noreferrer';
          const name = attachment.name || (safe || targetUrl).split('/').pop() || '附件';
          const match = name.match(/\.([A-Za-z0-9]{1,5})$/);
          link.appendChild(node('span', 'file-ext', (match ? match[1] : 'FILE').toUpperCase()));
          link.appendChild(node('span', 'attachment-name', name));
          li.appendChild(link);
        } else {
          li.appendChild(node('span', 'attachment-name', attachment.name || '附件'));
        }
        els.detailAttachments.appendChild(li);
      }
    } else {
      els.detailAttachmentsWrap.hidden = true;
    }

    const origin = safeHttpUrl(item.url);
    if (origin) {
      els.detailOrigin.hidden = false;
      els.detailOrigin.href = origin;
    } else {
      els.detailOrigin.hidden = true;
      els.detailOrigin.removeAttribute('href');
    }
  }

  function closeDetail() {
    if (els.detailDialog.open) els.detailDialog.close();
  }

  async function openDetail(itemId) {
    const sourceId = state.sourceId;
    if (!sourceId) return;
    const seq = ++state.detailSeq;

    els.detailTitle.textContent = '正在读取详情…';
    els.detailBadge.hidden = true;
    els.detailDate.textContent = '';
    clear(els.detailMeta);
    els.detailMeta.hidden = true;
    els.detailSummary.hidden = true;
    els.detailSummary.textContent = '';
    clear(els.detailContent);
    els.detailContent.appendChild(node('p', 'detail-loading', '正在从本机镜像服务读取…'));
    clear(els.detailAttachments);
    els.detailAttachmentsWrap.hidden = true;
    els.detailOrigin.hidden = true;
    els.detailOrigin.removeAttribute('href');
    els.detailScroll.scrollTop = 0;
    if (!els.detailDialog.open) els.detailDialog.showModal();

    try {
      const data = await getJson(
        `/api/sources/${encodeURIComponent(sourceId)}/items/${encodeURIComponent(itemId)}`,
      );
      if (seq !== state.detailSeq) return;
      renderDetail(data.item);
    } catch (error) {
      if (seq !== state.detailSeq) return;
      els.detailTitle.textContent = '详情读取失败';
      clear(els.detailContent);
      els.detailContent.appendChild(node('p', 'detail-empty', error.message || String(error)));
    }
  }

  // ---------- 数据加载 ----------

  async function loadItems(reset) {
    if (!state.sourceId) return;
    const sourceId = state.sourceId;
    const seq = ++state.itemsSeq;
    const offset = reset ? 0 : state.items.length;
    const params = new URLSearchParams({
      limit: String(state.limit),
      offset: String(offset),
      sort: state.sort,
    });
    if (state.q) params.set('q', state.q);
    if (state.group) params.set('group', state.group);

    state.loading = true;
    state.error = null;
    els.results.setAttribute('aria-busy', 'true');
    if (reset) {
      state.items = [];
      state.total = 0;
      state.hasMore = false;
      state.retry = null;
      renderResults();
      renderResultBar();
    } else {
      updateLoadMore();
    }

    try {
      const data = await getJson(
        `/api/sources/${encodeURIComponent(sourceId)}/items?${params.toString()}`,
      );
      if (seq !== state.itemsSeq || state.sourceId !== sourceId) return;
      const incoming = Array.isArray(data.items) ? data.items : [];
      state.items = reset ? incoming : state.items.concat(incoming);
      state.total = Number(data.total) || 0;
      state.hasMore = Boolean(data.has_more);
      state.loading = false;
      state.error = null;
      state.retry = null;
      renderResultBar();
      renderResults();
      els.results.setAttribute('aria-busy', 'false');
    } catch (error) {
      if (seq !== state.itemsSeq || state.sourceId !== sourceId) return;
      state.loading = false;
      state.error = error;
      state.retry = () => loadItems(state.items.length === 0);
      renderResultBar();
      renderResults();
      els.results.setAttribute('aria-busy', 'false');
    }
  }

  async function refreshSource() {
    if (!state.sourceId) return;
    const sourceId = state.sourceId;
    els.reloadBtn.disabled = true;
    try {
      const index = await getJson(`/api/sources/${encodeURIComponent(sourceId)}`);
      if (state.sourceId !== sourceId) return;
      state.index = index;
      state.error = null;
      state.retry = null;
      renderSources();
      renderHeader();
      renderStatus();
      renderGroupTabs();
    } catch (error) {
      if (state.sourceId !== sourceId) return;
      state.index = null;
      state.items = [];
      state.total = 0;
      state.hasMore = false;
      state.loading = false;
      state.error = error;
      state.retry = () => refreshSource();
      renderHeader();
      renderStatus();
      renderResultBar();
      renderResults();
      els.reloadBtn.disabled = false;
      els.results.setAttribute('aria-busy', 'false');
      return;
    }
    await loadItems(true);
    if (state.sourceId === sourceId) els.reloadBtn.disabled = false;
  }

  async function selectSource(id) {
    state.sourceId = id;
    state.index = null;
    state.items = [];
    state.total = 0;
    state.hasMore = false;
    state.error = null;
    state.retry = null;
    state.q = '';
    state.group = '';
    state.sort = 'date_desc';
    els.searchInput.value = '';
    els.sortSelect.value = 'date_desc';
    window.history.replaceState(null, '', `#source=${encodeURIComponent(id)}`);
    renderSources();
    renderHeader();
    clear(els.results);
    els.resultCount.textContent = '正在读取…';
    els.activeFilter.textContent = '';
    els.groupTabs.hidden = true;
    updateLoadMore();
    await refreshSource();
  }

  function renderLoadFailure(error) {
    state.loading = false;
    state.items = [];
    state.total = 0;
    clear(els.results);
    els.results.setAttribute('aria-busy', 'false');
    const card = stateCard('无法连接镜像服务', '请确认服务已启动：在项目目录运行 node bin/mirror.js serve，然后重试。');
    const wrap = node('div', 'state-actions');
    const btn = node('button', 'button primary', '重试');
    btn.type = 'button';
    btn.addEventListener('click', () => loadSources());
    wrap.appendChild(btn);
    card.appendChild(wrap);
    els.results.appendChild(card);
    if (error && error.message) {
      const detail = node('p', 'state-desc', `详细信息：${error.message}`);
      card.appendChild(detail);
    }
    els.resultCount.textContent = '连接失败';
    els.activeFilter.textContent = '';
    els.groupTabs.hidden = true;
    els.loadMore.hidden = true;
    els.sourceTitle.textContent = '公开信息镜像';
    els.sourceDescription.textContent = '正在连接本机镜像服务…';
    els.refreshNote.textContent = '';
    clear(els.statusCard);
    els.statusCard.appendChild(node('p', 'status-empty', '无法连接服务'));
  }

  async function loadSources() {
    state.error = null;
    state.retry = null;
    els.reloadBtn.disabled = true;
    try {
      const data = await getJson('/api/sources');
      state.sources = Array.isArray(data.sources) ? data.sources : [];
    } catch (error) {
      els.reloadBtn.disabled = false;
      renderLoadFailure(error);
      return;
    }
    els.reloadBtn.disabled = false;

    const hashId = new URLSearchParams(window.location.hash.replace(/^#/, '')).get('source');
    let wanted = null;
    if (state.sourceId && state.sources.some((source) => source.id === state.sourceId)) {
      wanted = state.sourceId;
    } else if (hashId && state.sources.some((source) => source.id === hashId)) {
      wanted = hashId;
    } else if (state.sources.length > 0) {
      wanted = state.sources[0].id;
    }
    renderSources();
    if (!wanted) {
      state.sourceId = null;
      state.index = null;
      state.items = [];
      state.total = 0;
      state.hasMore = false;
      renderHeader();
      renderStatus();
      clear(els.results);
      els.results.appendChild(
        stateCard('还没有注册数据源', '在 sources/ 目录下添加一个 index.js 插件并重启服务。'),
      );
      els.resultCount.textContent = '0 个数据源';
      els.activeFilter.textContent = '';
      els.groupTabs.hidden = true;
      updateLoadMore();
      return;
    }
    if (wanted === state.sourceId) {
      await refreshSource();
      return;
    }
    await selectSource(wanted);
  }

  function clearFilters() {
    state.q = '';
    state.group = '';
    els.searchInput.value = '';
    renderGroupTabs();
    loadItems(true);
  }

  // ---------- 事件与初始化 ----------

  function initEls() {
    const ids = [
      'source-list',
      'status-card',
      'source-title',
      'refresh-note',
      'reload-btn',
      'source-description',
      'source-homepage',
      'search-input',
      'group-tabs',
      'sort-select',
      'result-count',
      'active-filter',
      'results',
      'load-more',
      'detail-dialog',
      'detail-badge',
      'detail-date',
      'detail-close',
      'detail-title',
      'detail-scroll',
      'detail-meta',
      'detail-summary',
      'detail-content',
      'detail-attachments-wrap',
      'detail-attachments',
      'detail-origin',
      'detail-close-foot',
    ];
    const camel = (id) => id.replace(/-([a-z])/g, (_, ch) => ch.toUpperCase());
    for (const id of ids) els[camel(id)] = document.getElementById(id);
  }

  function bindEvents() {
    let searchTimer = null;
    els.searchInput.addEventListener('input', () => {
      window.clearTimeout(searchTimer);
      searchTimer = window.setTimeout(() => {
        const value = els.searchInput.value.trim();
        if (value === state.q) return;
        state.q = value;
        loadItems(true);
      }, 260);
    });
    els.searchInput.addEventListener('keydown', (event) => {
      if (event.key !== 'Enter') return;
      event.preventDefault();
      window.clearTimeout(searchTimer);
      const value = els.searchInput.value.trim();
      if (value !== state.q) {
        state.q = value;
        loadItems(true);
      }
    });
    els.sortSelect.addEventListener('change', () => {
      state.sort = els.sortSelect.value;
      loadItems(true);
    });
    els.loadMore.addEventListener('click', () => {
      if (!state.loading && state.hasMore) loadItems(false);
    });
    els.reloadBtn.addEventListener('click', () => {
      state.q = els.searchInput.value.trim();
      loadSources();
    });

    els.detailClose.addEventListener('click', closeDetail);
    els.detailCloseFoot.addEventListener('click', closeDetail);
    els.detailDialog.addEventListener('click', (event) => {
      if (event.target === els.detailDialog) closeDetail();
    });
    els.detailDialog.addEventListener('close', () => {
      state.detailSeq += 1;
    });
  }

  initEls();
  bindEvents();
  loadSources();
})();
