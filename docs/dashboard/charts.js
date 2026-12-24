window.RA = {
  groupLabel: { 'Nonmetro, remote': 'Remote rural', 'Nonmetro, metro-adjacent': 'Metro-adjacent rural', 'Metro': 'Metro' },
  groupColor: { 'Nonmetro, remote': 'var(--ra-c0)', 'Nonmetro, metro-adjacent': 'var(--ra-c1)', 'Metro': 'var(--ra-c2)' },
  states: 'all',
  desert: 'care_desert_counties',
  short: (v) => { const n = +v; return n >= 1e6 ? d3.format('.3~s')(n).replace('G', 'B') : n >= 1e4 ? d3.format('.3~s')(n) : d3.format(',')(n); },
  int: d3.format(','),
  dollars: d3.format('$,.0f'),
  pct: (v) => (+v).toFixed(1) + '%',
  // Horizontal bar chart: rows [{key, label, value, color, valueText, tip: [[k, v], ...]}]
  hbar(el, rows, opt) {
    el.replaceChildren();
    if (!rows.length) { el.textContent = '—'; return; }
    const bar = opt.bar || 22, gap = opt.gap || 12, row = bar + gap;
    const W = Math.max(260, el.clientWidth || 400);
    const svg = d3.select(el).append('svg').attr('role', 'img').attr('aria-label', el.getAttribute('aria-label') || '');
    const labs = svg.append('g');
    const t = labs.selectAll('text').data(rows).join('text').attr('class', 'ra-lab').text((d) => d.label);
    let lw = 0; t.each(function () { lw = Math.max(lw, this.getComputedTextLength()); });
    lw = Math.min(lw + 10, W * 0.56);
    const vals = svg.append('g');
    const vt = vals.selectAll('text').data(rows).join('text').attr('class', 'ra-val').text((d) => d.valueText);
    let vw = 0; vt.each(function () { vw = Math.max(vw, this.getComputedTextLength()); });
    const plotW = Math.max(60, W - lw - vw - 10);
    const max = opt.max || d3.max(rows, (d) => d.value) || 1;
    const x = d3.scaleLinear().domain([0, max]).range([0, plotW]);
    const H = rows.length * row;
    svg.attr('viewBox', `0 0 ${W} ${H}`).attr('height', H);
    t.attr('x', 0).attr('y', (d, i) => i * row + bar / 2).attr('dy', '0.35em');
    svg.append('line').attr('x1', lw).attr('x2', lw).attr('y1', 0).attr('y2', H - gap).style('stroke', 'var(--chart-axis)');
    const rad = 4;
    svg.append('g').selectAll('path').data(rows).join('path')
      .attr('d', (d, i) => { const w = Math.max(1, x(d.value)), y = i * row, r = Math.min(rad, w, bar / 2);
        return `M${lw},${y}h${w - r}a${r},${r} 0 0 1 ${r},${r}v${bar - 2 * r}a${r},${r} 0 0 1 -${r},${r}h-${w - r}z`; })
      .style('fill', (d) => d.color || 'var(--ra-c0)');
    vt.attr('x', (d) => lw + x(d.value) + 6).attr('y', (d, i) => i * row + bar / 2).attr('dy', '0.35em');
    vals.raise();
    const tip = d3.select(el).append('div').attr('class', 'ra-tip').style('display', 'none');
    const show = (ev, d, i) => {
      tip.node().replaceChildren();
      tip.append('div').style('font-weight', 600).text(d.label);
      (d.tip || []).forEach(([k, v]) => { const r = tip.append('div'); r.append('span').attr('class', 'k').text(k + ': '); r.append('span').text(v); });
      tip.style('display', 'block');
      const tw = tip.node().offsetWidth, scale = el.clientWidth / W;
      let left = (lw + x(d.value) + 8) * scale; if (left + tw > el.clientWidth) left = Math.max(0, el.clientWidth - tw);
      tip.style('left', left + 'px').style('top', ((i + 1) * row) * scale + 'px');
    };
    svg.append('g').selectAll('rect').data(rows).join('rect')
      .attr('x', 0).attr('width', W).attr('y', (d, i) => i * row - gap / 2).attr('height', row)
      .style('fill', 'transparent').style('cursor', 'pointer')
      .on('pointerenter pointerdown', (ev, d) => show(ev, d, rows.indexOf(d)))
      .on('pointerleave', (ev) => { if (ev.pointerType === 'mouse') tip.style('display', 'none'); });
  },
  status(el, ...ids) {
    const ss = ids.map((id) => dash.data(id));
    if (ss.some((s) => s.status === 'error')) { el.replaceChildren(); el.textContent = 'This chart could not load its data.'; return null; }
    if (ss.some((s) => s.status !== 'ok')) { el.replaceChildren(); el.textContent = '—'; return null; }
    return ss.map((s) => s.data);
  },
};

dash.calc('desert_totals', {
  inputs: ['q5'],
  title: 'Care-desert totals',
  description: 'Sums care-desert counties, their population, and their residents 30+ miles from an ER across states, and counts the states.',
  fn: (byState) => [{
    counties: d3.sum(byState, (r) => +r.care_desert_counties),
    people: d3.sum(byState, (r) => +r.county_population),
    far: d3.sum(byState, (r) => +r.people_over_30mi),
    states: byState.length,
  }],
});

function cell(id, pick, fmt) {
  return (el) => {
    const s = dash.data(id);
    if (s.status !== 'ok' || !s.data.length) { el.textContent = '—'; return; }
    const r = pick(s.data);
    el.textContent = r == null ? '—' : fmt(r);
  };
}
const byKey = (k, v) => (rows) => rows.find((r) => r[k] === v);
dash.draw('kpi-far', cell('q2', (d) => d[0].rural_residents_ed_over_30mi, RA.short));
dash.draw('kpi-far-short', cell('q2', (d) => d[0].rural_residents_ed_over_30mi, (v) => RA.int(Math.round(+v / 1e4) * 1e4)));
dash.draw('kpi-far-pct', cell('q2', (d) => d[0].pct_of_rural_pop, RA.pct));
dash.draw('top-state', cell('q3', (d) => d[0].state_name, String));
dash.draw('top-state-pct', cell('q3', (d) => d[0].pct_rural_pop_ed_over_30mi, RA.pct));
dash.draw('kpi-deserts', cell('q6', (d) => (byKey('group_name', 'Care desert')(d) || {}).counties, RA.int));
dash.draw('n-desert', cell('q6', (d) => (byKey('group_name', 'Care desert')(d) || {}).counties, RA.int));
dash.draw('n-other', cell('q6', (d) => (byKey('group_name', 'Other rural')(d) || {}).counties, RA.int));
dash.draw('inc-desert', cell('q6', (d) => (byKey('group_name', 'Care desert')(d) || {}).avg_median_income, RA.dollars));
dash.draw('inc-other', cell('q6', (d) => (byKey('group_name', 'Other rural')(d) || {}).avg_median_income, RA.dollars));
dash.draw('kpi-states', (el) => { const s = dash.data('desert_totals'); el.textContent = s.status === 'ok' && s.data ? String(s.data[0].states) : '—'; });
dash.draw('kpi-people', (el) => { const s = dash.data('desert_totals'); el.textContent = s.status === 'ok' && s.data ? RA.short(s.data[0].people) : '—'; });
dash.draw('kpi-desert-far', (el) => { const s = dash.data('desert_totals'); el.textContent = s.status === 'ok' && s.data ? RA.short(s.data[0].far) : '—'; });
dash.draw('kpi-miles', cell('q1', (d) => (byKey('rurality_group', 'Nonmetro, remote')(d) || {}).pop_weighted_ed_miles, (v) => (+v).toFixed(1)));
dash.draw('kpi-miles-metro', cell('q1', (d) => (byKey('rurality_group', 'Metro')(d) || {}).pop_weighted_ed_miles, (v) => (+v).toFixed(1)));
[['c', 'Care desert'], ['o', 'Other rural']].forEach(([k, g]) => ['pct_uninsured', 'pct_65_plus'].forEach((f) =>
  dash.draw('w-' + k + '-' + f, cell('q11', (d) => (byKey('group_name', g)(d) || {})[f], RA.pct))));
[28, 32].forEach((mi) => dash.draw('cut-' + mi, cell('q10', (d) => (byKey('miles_cutoff', String(mi))(d) || {}).rural_residents_beyond, (v) => RA.int(Math.round(+v / 1e4) * 1e4))));
const dqCell = (name) => cell('dq', (d) => (byKey('check_name', name)(d) || {}).failed_rows, RA.int);
dash.draw('dq-nocoord', dqCell('ERs without coordinates'));

dash.draw('chart-distance', (el) => {
  const d = RA.status(el, 'q1'); if (!d) return;
  RA.hbar(el, d[0].map((r) => ({ label: RA.groupLabel[r.rurality_group] || r.rurality_group, value: +r.pop_weighted_ed_miles,
    color: RA.groupColor[r.rurality_group], valueText: (+r.pop_weighted_ed_miles).toFixed(1) + ' mi',
    tip: [['Counties', RA.int(+r.counties)], ['Population', RA.short(r.population)], ['Uninsured', RA.pct(r.pct_uninsured)], ['Age 65+', RA.pct(r.pct_age_65_plus)]] })), { bar: 28 });
});
dash.draw('chart-dual', (el) => {
  const d = RA.status(el, 'q7'); if (!d) return;
  const order = ['Nonmetro, remote', 'Nonmetro, metro-adjacent', 'Metro'];
  const rows = d[0].slice().sort((a, b) => order.indexOf(a.rurality_group) - order.indexOf(b.rurality_group));
  RA.hbar(el, rows.map((r) => ({ label: RA.groupLabel[r.rurality_group] || r.rurality_group, value: +r.pct_counties_dual_shortage,
    color: RA.groupColor[r.rurality_group], valueText: RA.pct(r.pct_counties_dual_shortage),
    tip: [['Counties with both', RA.pct(r.pct_counties_dual_shortage)]] })), { bar: 28, max: 100 });
});
dash.draw('table-rurality', (tb) => {
  tb.replaceChildren();
  const s = dash.data('q1'); if (s.status !== 'ok') return;
  s.data.forEach((r) => {
    const tr = tb.insertRow();
    [RA.groupLabel[r.rurality_group] || r.rurality_group, RA.int(+r.counties), RA.short(r.population), (+r.pop_weighted_ed_miles).toFixed(1),
      RA.pct(r.pct_pop_in_pc_hpsa), RA.pct(r.pct_uninsured), RA.pct(r.pct_age_65_plus)].forEach((v) => { tr.insertCell().textContent = v; });
    tr.dataset.key = encodeURIComponent(r.rurality_group);
  });
});
dash.calc('state_rank', {
  inputs: ['states'],
  title: 'State ranking, rural residents 30+ miles from an ER',
  description: 'States with rural residents; a blank count or share is shown as 0.',
  fn: (states) => states.filter((r) => +r.rural_population > 0).map((r) => ({
    state_abbr: r.state_abbr,
    state_name: r.state_name,
    rural_population: +r.rural_population,
    rural_pop_ed_over_30mi: r.rural_pop_ed_over_30mi === '' || r.rural_pop_ed_over_30mi == null ? 0 : +r.rural_pop_ed_over_30mi,
    pct_rural_pop_ed_over_30mi: r.pct_rural_pop_ed_over_30mi === '' || r.pct_rural_pop_ed_over_30mi == null ? 0 : +r.pct_rural_pop_ed_over_30mi,
    care_desert_counties: +r.care_desert_counties || 0,
  })),
});
dash.draw('chart-states', (el) => {
  const d = RA.status(el, 'state_rank'); if (!d || !d[0]) return;
  const f = RA.smetric === 'people' ? 'rural_pop_ed_over_30mi' : 'pct_rural_pop_ed_over_30mi';
  let rows = d[0].filter((r) => RA.states === 'all' || (r.state_abbr !== 'AK' && r.state_abbr !== 'HI' && r.state_abbr !== 'PR'))
    .slice().sort((a, b) => b[f] - a[f] || d3.ascending(a.state_name, b.state_name));
  if (!RA.allStates) rows = rows.slice(0, 15);
  RA.hbar(el, rows.map((r) => ({ label: r.state_name, value: r[f], color: 'var(--ra-c0)',
    valueText: f === 'rural_pop_ed_over_30mi' ? RA.short(r[f]) : RA.pct(r[f]),
    tip: [['Rural residents', RA.int(r.rural_population)], ['More than 30 mi from an ER', RA.int(r.rural_pop_ed_over_30mi)], ['Share', RA.pct(r.pct_rural_pop_ed_over_30mi)], ['Care desert counties', RA.int(r.care_desert_counties)]] })), { bar: 20, gap: 10 });
});
dash.draw('map-state', (sel) => {
  const s = dash.data('states');
  const rows = s.status === 'ok' ? s.data.slice().sort((a, b) => d3.ascending(a.state_name, b.state_name)) : [];
  sel.replaceChildren(new Option('Whole country', ''), ...rows.filter((r) => r.state_abbr !== 'PR').map((r) => new Option(r.state_name, r.state_abbr)));
  sel.value = RA.mapState || '';
  sel.onchange = () => { RA.mapState = sel.value || null; dash.draw('map'); };
});
dash.draw('map', (el) => {
  const d = RA.status(el, 'counties', 'shapes', 'borders'); if (!d) return;
  const [cty, shp, brd] = d;
  el.replaceChildren();
  const byF = new Map(cty.map((r) => [r.county_fips, r]));
  const miles = d3.scaleThreshold().domain([10, 20, 30, 50]).range(['#b6d5f8', '#6aabf1', '#257de0', '#1b64be', '#0e3d7e']);
  const fill = (r) => {
    if (!r) return 'var(--border-line)';
    if (RA.mapMetric === 'desert') return r.is_care_desert === 'true' ? 'var(--ra-c1)' : r.is_rural === 'true' ? 'var(--chart-muted)' : 'var(--border-line)';
    return r.nearest_ed_miles === '' || r.nearest_ed_miles == null ? 'var(--border-line)' : miles(+r.nearest_ed_miles);
  };
  const svg = d3.select(el).append('svg').attr('viewBox', '0 0 975 610')
    .attr('role', 'img').attr('aria-label', RA.mapMetric === 'desert' ? 'Map of US counties highlighting rural care deserts' : 'Map of US counties shaded by miles to the nearest emergency room');
  const g = svg.append('g');
  const paths = g.selectAll('path.c').data(shp).join('path').attr('class', 'c').attr('d', (s) => s.d).style('fill', (s) => fill(byF.get(s.fips)));
  (Array.isArray(brd) ? brd : []).forEach((b) => g.append('path').attr('class', b.layer === 'nation' ? 'na' : 'st').attr('d', b.d));
  if (RA.mapState) {
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    paths.each(function (s) { const r = byF.get(s.fips); if (!r || r.state_abbr !== RA.mapState) return;
      const b = this.getBBox(); x0 = Math.min(x0, b.x); y0 = Math.min(y0, b.y); x1 = Math.max(x1, b.x + b.width); y1 = Math.max(y1, b.y + b.height); });
    if (isFinite(x0)) { const pad = Math.max(x1 - x0, y1 - y0) * 0.06; svg.attr('viewBox', `${x0 - pad} ${y0 - pad} ${x1 - x0 + 2 * pad} ${y1 - y0 + 2 * pad}`);
      paths.style('opacity', (s) => { const r = byF.get(s.fips); return r && r.state_abbr === RA.mapState ? 1 : 0.35; }); }
  }
  const tip = d3.select(el).append('div').attr('class', 'ra-tip').style('display', 'none');
  const yn = (v) => (v === 'true' ? 'Yes' : v === 'false' ? 'No' : '—');
  const show = (ev, s) => {
    const r = byF.get(s.fips);
    paths.classed('sel', false); d3.select(ev.currentTarget).classed('sel', true).raise();
    tip.node().replaceChildren();
    if (!r) { tip.append('div').text('No data for this county'); }
    else {
      tip.append('div').style('font-weight', 600).text(`${r.county_name}, ${r.state_abbr}`);
      [['Type', RA.groupLabel[r.rurality_group] || r.rurality_group], ['Population', RA.int(+r.total_population)],
       ['Nearest ER to county center', r.nearest_ed_miles === '' ? '—' : (+r.nearest_ed_miles).toFixed(1) + ' mi'], ['ERs within 30 mi of center', r.ed_hospitals_within_30mi || '0'],
       ['Residents 30+ mi from an ER', r.pop_ed_over_30mi === '' || r.pop_ed_over_30mi == null ? '—' : RA.int(+r.pop_ed_over_30mi)],
       ['Primary care shortage', yn(r.is_pc_hpsa)], ['Mental health shortage', yn(r.is_mh_hpsa)], ['Care desert', yn(r.is_care_desert)],
       ['Uninsured', r.pct_uninsured === '' ? '—' : RA.pct(r.pct_uninsured)], ['Age 65+', r.pct_age_65_plus === '' ? '—' : RA.pct(r.pct_age_65_plus)]]
        .forEach(([k, v]) => { const row = tip.append('div'); row.append('span').attr('class', 'k').text(k + ': '); row.append('span').text(v); });
    }
    tip.style('display', 'block');
    const box = el.getBoundingClientRect(), tw = tip.node().offsetWidth, th = tip.node().offsetHeight;
    let left = ev.clientX - box.left + 12, top = ev.clientY - box.top + 12;
    if (left + tw > box.width) left = Math.max(0, ev.clientX - box.left - tw - 12);
    if (top + th > box.height) top = Math.max(0, ev.clientY - box.top - th - 12);
    tip.style('left', left + 'px').style('top', top + 'px');
  };
  const hide = () => { tip.style('display', 'none'); paths.classed('sel', false); };
  paths.on('pointerdown', (ev, s) => show(ev, s))
    .on('pointerenter', (ev, s) => { if (ev.pointerType === 'mouse') show(ev, s); })
    .on('pointerleave', (ev) => { if (ev.pointerType === 'mouse') hide(); });
  svg.on('pointerdown', (ev) => { if (!ev.target.classList.contains('c')) hide(); });
});

dash.draw('chart-deserts', (el) => {
  const d = RA.status(el, 'q5'); if (!d) return;
  const m = RA.desert;
  const rows = d[0].slice().sort((a, b) => (+b[m]) - (+a[m]) || d3.ascending(a.state_abbr, b.state_abbr));
  RA.hbar(el, rows.map((r) => ({ label: r.state_abbr, value: +r[m], color: 'var(--ra-c1)',
    valueText: m === 'care_desert_counties' ? RA.int(+r[m]) : RA.short(r[m]),
    tip: [['Care desert counties', RA.int(+r.care_desert_counties)], ['Population', RA.int(+r.county_population)], ['Residents 30+ mi from an ER', RA.int(+r.people_over_30mi)]] })), { bar: 20, gap: 10 });
});
dash.draw('chart-texas', (el) => {
  const d = RA.status(el, 'q8'); if (!d) return;
  RA.hbar(el, d[0].map((r) => ({ label: r.county_name.replace(/ County$/, ''), value: +r.access_gap_score, color: RA.groupColor[r.rurality_group],
    valueText: (+r.access_gap_score).toFixed(1),
    tip: [['Rank in Texas', r.rank_in_state], ['Type', RA.groupLabel[r.rurality_group] || r.rurality_group], ['Population', RA.int(+r.total_population)], ['Tier', r.access_tier]] })), { bar: 20, gap: 10, max: 100 });
});
dash.draw('chart-compare', (el) => {
  const d = RA.status(el, 'q6'); if (!d) return;
  const des = byKey('group_name', 'Care desert')(d[0]), oth = byKey('group_name', 'Other rural')(d[0]);
  if (!des || !oth) { el.textContent = '—'; return; }
  const metrics = [['avg_pct_uninsured', 'Uninsured'], ['avg_pct_65_plus', 'Age 65+'], ['avg_pct_poverty', 'In poverty']];
  const rows = [];
  metrics.forEach(([f, name]) => {
    rows.push({ label: name + ', care desert', value: +des[f], color: 'var(--ra-c1)', valueText: RA.pct(des[f]), tip: [['Care desert', RA.pct(des[f])], ['Other rural', RA.pct(oth[f])], ['Gap', ((+des[f]) - (+oth[f])).toFixed(1) + ' pts']] });
    rows.push({ label: name + ', other rural', value: +oth[f], color: 'var(--chart-muted)', valueText: RA.pct(oth[f]), tip: [['Care desert', RA.pct(des[f])], ['Other rural', RA.pct(oth[f])], ['Gap', ((+des[f]) - (+oth[f])).toFixed(1) + ' pts']] });
  });
  RA.hbar(el, rows, { bar: 20, gap: 8 });
});
dash.draw('table-dq', (tb) => {
  tb.replaceChildren();
  const s = dash.data('dq'); if (s.status !== 'ok') return;
  s.data.forEach((r) => {
    const tr = tb.insertRow();
    tr.insertCell().textContent = r.check_name;
    tr.insertCell().textContent = RA.int(+r.failed_rows);
    tr.insertCell().textContent = RA.int(+r.threshold);
    const c = tr.insertCell(); c.textContent = r.status; c.className = 'ra-status ra-status-' + (r.status || '').replace(/[^A-Z]/g, '');
  });
});

document.querySelectorAll('[data-ra-states]').forEach((b) => b.addEventListener('click', () => {
  RA.states = b.getAttribute('data-ra-states');
  document.querySelectorAll('[data-ra-states]').forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
  dash.draw('chart-states');
}));
document.querySelectorAll('[data-ra-smetric]').forEach((b) => b.addEventListener('click', () => {
  RA.smetric = b.getAttribute('data-ra-smetric');
  document.querySelectorAll('[data-ra-smetric]').forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
  dash.draw('chart-states');
}));
document.querySelectorAll('[data-ra-more]').forEach((b) => b.addEventListener('click', () => {
  RA.allStates = !RA.allStates;
  b.setAttribute('aria-expanded', String(RA.allStates));
  b.querySelectorAll('[data-ra-more-label]').forEach((s) => { s.hidden = (s.getAttribute('data-ra-more-label') === 'more') !== RA.allStates; });
  dash.draw('chart-states');
}));
document.querySelectorAll('[data-ra-map]').forEach((b) => b.addEventListener('click', () => {
  RA.mapMetric = b.getAttribute('data-ra-map');
  document.querySelectorAll('[data-ra-map]').forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
  document.querySelectorAll('[data-ra-legend]').forEach((l) => { l.hidden = l.getAttribute('data-ra-legend') !== RA.mapMetric; });
  dash.draw('map');
}));
document.querySelectorAll('[data-ra-desert]').forEach((b) => b.addEventListener('click', () => {
  RA.desert = b.getAttribute('data-ra-desert');
  document.querySelectorAll('[data-ra-desert]').forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
  dash.draw('chart-deserts');
}));
