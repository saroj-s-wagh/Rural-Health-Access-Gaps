// Loads the saved query results and redraws each part of the page when its data arrives.
// Charts are registered by name with dash.draw(name, fn) and fill the element with data-draw="name".
const RESULTS = 'results/';
const SOURCES = {
  q1: RESULTS + 'finding_Q1.csv',
  q2: RESULTS + 'finding_Q2.csv',
  q3: RESULTS + 'finding_Q3.csv',
  q5: RESULTS + 'finding_Q5.csv',
  q6: RESULTS + 'finding_Q6.csv',
  q7: RESULTS + 'finding_Q7.csv',
  q8: RESULTS + 'finding_Q8.csv',
  q10: RESULTS + 'finding_Q10.csv',
  q11: RESULTS + 'finding_Q11.csv',
  dq: RESULTS + 'data_quality_checks.csv',
  states: RESULTS + 'state_summary.csv',
  counties: RESULTS + 'county_access_profile.csv',
  shapes: 'dashboard/county_shapes.json',
  borders: 'dashboard/state_lines.json',
};

window.dash = (() => {
  const loaded = {}, calcs = {}, draws = {};
  let reading = null;
  Object.keys(SOURCES).forEach((id) => { loaded[id] = { status: 'loading', data: [] }; });

  const data = (id) => {
    if (reading) reading.add(id);
    const c = calcs[id];
    if (!c) return loaded[id];
    const inputs = c.inputs.map(data);
    const waiting = inputs.find((s) => s.status !== 'ok');
    return waiting ? { status: waiting.status, data: null } : { status: 'ok', data: c.fn(...inputs.map((s) => s.data)) };
  };
  const run = (name) => {
    const d = draws[name], el = document.querySelector(`[data-draw="${name}"]`);
    if (!d || !el) return;
    reading = d.uses;
    try { d.fn(el); } finally { reading = null; }
  };
  const draw = (name, fn) => { if (fn) draws[name] = { fn, uses: new Set() }; run(name); };
  const calc = (id, spec) => { calcs[id] = spec; };

  Object.entries(SOURCES).forEach(([id, url]) => {
    (url.endsWith('.csv') ? d3.csv(url) : d3.json(url))
      .then((rows) => { loaded[id] = { status: 'ok', data: rows }; })
      .catch((err) => { console.error('Could not load ' + url, err); loaded[id] = { status: 'error', data: [] }; })
      .then(() => Object.keys(draws).filter((n) => draws[n].uses.has(id)).forEach(run));
  });

  // Bar charts are sized to their card, so draw them again when the width changes.
  let width = window.innerWidth, timer;
  window.addEventListener('resize', () => {
    if (window.innerWidth === width) return;
    width = window.innerWidth;
    clearTimeout(timer);
    timer = setTimeout(() => Object.keys(draws).filter((n) => n.startsWith('chart-')).forEach(run), 150);
  });
  // On a touch screen a tooltip stays open until the next tap somewhere else.
  document.addEventListener('pointerdown', (ev) => {
    document.querySelectorAll('.ra-tip').forEach((t) => { if (!t.parentNode.contains(ev.target)) t.style.display = 'none'; });
  });
  return { data, draw, calc };
})();
