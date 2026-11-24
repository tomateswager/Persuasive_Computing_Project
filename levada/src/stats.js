// Estatística para o teste A/B (pré-registado): conversão por utilizador = pausas / avisos.
// Mann-Whitney U (bilateral, aproximação normal com correção de empates e de continuidade)
// e intervalo de confiança a 95 % por bootstrap para a diferença de médias (B − A).

function erf(x) {
  // Abramowitz & Stegun 7.1.26
  const s = Math.sign(x); x = Math.abs(x);
  const t = 1 / (1 + 0.3275911 * x);
  const y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * Math.exp(-x * x);
  return s * y;
}
const normCdf = (z) => 0.5 * (1 + erf(z / Math.SQRT2));

export function mannWhitney(a, b) {
  const n1 = a.length, n2 = b.length, N = n1 + n2;
  if (n1 < 2 || n2 < 2) return null;
  const all = [...a.map((v) => ({ v, g: 0 })), ...b.map((v) => ({ v, g: 1 }))].sort((x, y) => x.v - y.v);
  let i = 0, tieSum = 0;
  while (i < N) {
    let j = i;
    while (j + 1 < N && all[j + 1].v === all[i].v) j++;
    const rank = (i + j) / 2 + 1, t = j - i + 1;
    for (let k = i; k <= j; k++) all[k].r = rank;
    if (t > 1) tieSum += t ** 3 - t;
    i = j + 1;
  }
  const r1 = all.filter((x) => x.g === 0).reduce((s, x) => s + x.r, 0);
  const u1 = r1 - (n1 * (n1 + 1)) / 2;
  const u2 = n1 * n2 - u1;
  const mu = (n1 * n2) / 2;
  const sigma = Math.sqrt((n1 * n2 / 12) * ((N + 1) - tieSum / (N * (N - 1))));
  if (!sigma) return { U: Math.min(u1, u2), z: 0, p: 1, r: 0 };
  const z = (u2 - mu - Math.sign(u2 - mu) * 0.5) / sigma; // positivo => B tende a ser maior
  const p = Math.min(1, 2 * (1 - normCdf(Math.abs(z))));
  return { U: Math.min(u1, u2), z, p, r: Math.abs(z) / Math.sqrt(N) };
}

function rng(seed) {
  return () => { seed |= 0; seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const mean = (x) => x.reduce((s, v) => s + v, 0) / x.length;

export function bootstrapDiff(a, b, reps = 4000, seed = 20261208) {
  if (a.length < 2 || b.length < 2) return null;
  const r = rng(seed), d = [];
  for (let k = 0; k < reps; k++) {
    let sa = 0, sb = 0;
    for (let i = 0; i < a.length; i++) sa += a[Math.floor(r() * a.length)];
    for (let i = 0; i < b.length; i++) sb += b[Math.floor(r() * b.length)];
    d.push(sb / b.length - sa / a.length);
  }
  d.sort((x, y) => x - y);
  return { diff: mean(b) - mean(a), lo: d[Math.floor(0.025 * reps)], hi: d[Math.floor(0.975 * reps)] };
}

export function abSummary(rows) {
  const conv = (v) => rows.filter((r) => r.v === v).map((r) => Math.min(1, r.c / r.p));
  const a = conv('A'), b = conv('B');
  const g = (x, v) => ({
    n: x.length,
    prompts: rows.filter((r) => r.v === v).reduce((s, r) => s + r.p, 0),
    completions: rows.filter((r) => r.v === v).reduce((s, r) => s + r.c, 0),
    mean: x.length ? mean(x) : null,
    median: x.length ? (() => { const s = [...x].sort((p, q) => p - q), m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; })() : null,
  });
  return { A: g(a, 'A'), B: g(b, 'B'), mw: mannWhitney(a, b), boot: bootstrapDiff(a, b) };
}
