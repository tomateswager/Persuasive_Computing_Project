import React, { useEffect, useMemo, useRef, useState } from 'react';
import QRCode from 'qrcode';
import { api } from '../api.js';
import { abSummary } from '../stats.js';

const APP_URL = 'https://persuasive-computing-project.vercel.app';
const pct = (v, d = 0) => (v == null || !isFinite(v) ? '–' : `${(v * 100).toFixed(d).replace('.', ',')} %`);
const num = (v, d = 1) => (v == null || !isFinite(v) ? '–' : v.toFixed(d).replace('.', ','));
const day = (s) => new Date(s).toLocaleDateString('pt-PT', { day: 'numeric', month: 'short' });
const wk = (s) => new Date(s + 'T12:00:00').toLocaleDateString('pt-PT', { day: 'numeric', month: 'short' });

// Texto que a equipa escreve no próprio poster (fica guardado neste browser)
function Editable({ id, hint, className = '' }) {
  const key = `levada-poster-${id}`;
  const [initial] = useState(() => { try { return localStorage.getItem(key) || ''; } catch { return ''; } });
  return (
    <div className={`pz-edit ${className}`} contentEditable suppressContentEditableWarning data-hint={hint}
      onInput={(e) => { try { localStorage.setItem(key, e.currentTarget.innerText); } catch { /* */ } }}>{initial}</div>
  );
}

function WeeklyChart({ weeks }) {
  if (!weeks.length) return <p className="pz-empty">Ainda sem pausas registadas.</p>;
  const W = 560, H = 210, pad = { l: 34, r: 8, t: 14, b: 34 };
  const max = Math.max(1, ...weeks.map((w) => w.behaviours));
  const step = Math.pow(10, Math.floor(Math.log10(max)));
  const nice = Math.ceil(max / step) * step;
  const bw = (W - pad.l - pad.r) / weeks.length;
  const y = (v) => pad.t + (H - pad.t - pad.b) * (1 - v / nice);
  const ticks = [0, nice / 2, nice];
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="pz-chart" role="img" aria-label="Pausas concluídas por semana">
      {ticks.map((t) => (
        <g key={t}><line x1={pad.l} x2={W - pad.r} y1={y(t)} y2={y(t)} stroke="#E4DFD3" />
          <text x={pad.l - 6} y={y(t) + 4} textAnchor="end" fontSize="11" fill="#4B5A50">{Math.round(t)}</text></g>
      ))}
      {weeks.map((w, i) => {
        const x = pad.l + i * bw + bw * 0.18, bwid = bw * 0.64;
        return (
          <g key={w.week}>
            <rect x={x} y={y(w.behaviours)} width={bwid} height={Math.max(0, y(0) - y(w.behaviours))} rx="4" fill="#2E6A44" />
            <text x={x + bwid / 2} y={y(w.behaviours) - 5} textAnchor="middle" fontSize="12" fontWeight="700" fill="#17241C">{w.behaviours}</text>
            <text x={x + bwid / 2} y={H - 18} textAnchor="middle" fontSize="11" fill="#4B5A50">{wk(w.week)}</text>
            <text x={x + bwid / 2} y={H - 5} textAnchor="middle" fontSize="10.5" fill="#1F5F86">{w.active_users} ativos</text>
          </g>
        );
      })}
    </svg>
  );
}

function Funnel({ f }) {
  const steps = [
    ['Concluíram o registo', f.onboarded], ['Viram um aviso de pausa', f.saw_prompt], ['Começaram uma pausa', f.started_break],
    ['Concluíram ≥ 1 pausa', f.completed], ['Voltaram noutra semana', f.two_plus_weeks],
  ];
  const top = Math.max(1, f.onboarded);
  return (
    <div className="pz-funnel">
      {steps.map(([label, n], i) => (
        <div key={label} className="pz-f-row">
          <span className="pz-f-label">{label}</span>
          <span className="pz-f-bar"><span style={{ width: `${Math.max(2, (n / top) * 100)}%`, opacity: 1 - i * 0.12 }} /></span>
          <span className="pz-f-n">{n}{i > 0 && steps[i - 1][1] > 0 ? <small> · {pct(n / steps[i - 1][1])}</small> : null}</span>
        </div>
      ))}
    </div>
  );
}

export default function Poster() {
  const [pub, setPub] = useState(null);
  const [ps, setPs] = useState(null);
  const [err, setErr] = useState('');
  const [qr, setQr] = useState('');
  const [seed, setSeed] = useState(false);
  const posterRef = useRef(null);
  const [over, setOver] = useState(0);

  useEffect(() => {
    Promise.all([api.publicStats(), api.posterStats()]).then(([a, b]) => { setPub(a); setPs(b); })
      .catch((e) => setErr(e.message?.includes('get_poster_stats') ? 'Falta correr a migração 003 no Supabase (migration_003_poster.sql).' : e.message));
    api.hasSeed().then(setSeed);
    QRCode.toDataURL(APP_URL, { margin: 0, width: 220, color: { dark: '#17351F', light: '#FFFFFF' } }).then(setQr).catch(() => {});
  }, []);

  const ab = useMemo(() => (ps ? abSummary(ps.ab_users || []) : null), [ps]);

  // A3 = 1587 px de altura. Se o conteúdo for maior, ao imprimir reduz-se tudo para caber numa folha.
  useEffect(() => {
    const el = () => posterRef.current;
    const measure = () => { if (el()) setOver(Math.max(0, el().scrollHeight - 1587)); };
    const fit = () => {
      const e = el(); if (!e) return;
      e.style.transform = '';
      const k = Math.min(1, 1587 / e.scrollHeight);
      e.style.transform = k < 1 ? `scale(${k})` : '';
      e.style.width = k < 1 ? `${1123 / k}px` : '';
      e.style.minHeight = k < 1 ? `${1587 / k}px` : '';
    };
    const unfit = () => { const e = el(); if (e) { e.style.transform = ''; e.style.width = ''; e.style.minHeight = ''; } measure(); };
    measure();
    const ro = new ResizeObserver(measure); if (el()) ro.observe(el());
    window.addEventListener('beforeprint', fit); window.addEventListener('afterprint', unfit);
    return () => { ro.disconnect(); window.removeEventListener('beforeprint', fit); window.removeEventListener('afterprint', unfit); };
  }, [pub, ps]);
  if (err) return <main className="pz-wrap"><p className="error">{err}</p></main>;
  if (!pub || !ps) return <main className="pz-wrap"><p className="muted">A carregar os dados…</p></main>;

  const weeks = pub.weeks || [];
  const activeUserWeeks = weeks.reduce((s, w) => s + w.active_users, 0);
  const perUserWeek = activeUserWeeks ? pub.behaviours / activeUserWeeks : null;
  const conversion = ps.prompts ? pub.behaviours / ps.prompts : null;
  const retention = ps.funnel.completed ? ps.funnel.two_plus_weeks / ps.funnel.completed : null;
  const starts = ps.starts || {};
  const totalStarts = Object.values(starts).reduce((s, v) => s + v, 0);
  const autoShare = totalStarts ? (starts.autostart || 0) / totalStarts : null;
  const modes = ps.modes || {};
  const libShare = pub.behaviours ? (modes.biblioteca || 0) / pub.behaviours : null;
  const ch = ps.checkins || {};
  const chTotal = (ch.Sim || 0) + (ch.Igual || 0) + (ch['Não'] || 0);

  const goals = [
    ['Utilizadores (fora da turma)', '≥ 30', pub.users, pub.users >= 30],
    ['Pausas validadas', '≥ 500', pub.behaviours, pub.behaviours >= 500],
    ['Pausas por utilizador ativo / semana', '≥ 5', num(perUserWeek), perUserWeek != null && perUserWeek >= 5],
    ['Conversão aviso → pausa', '≥ 40 %', pct(conversion), conversion != null && conversion >= 0.4],
    ['Voltaram numa 2.ª semana', '≥ 35 %', pct(retention), retention != null && retention >= 0.35],
  ];

  let verdict = 'Ainda não há utilizadores suficientes nas duas versões para testar a hipótese.';
  if (ab.mw && ab.boot) {
    const dir = ab.boot.diff > 0 ? 'maior' : 'menor';
    verdict = ab.mw.p < 0.05
      ? `A versão B (prova social) teve conversão ${dir} do que a A, e a diferença é estatisticamente significativa (p = ${num(ab.mw.p, 3)}). ${ab.boot.diff > 0 ? 'Rejeitamos H0: os dados apoiam H1.' : 'Rejeitamos H0, mas no sentido contrário a H1.'}`
      : `Não encontrámos diferença estatisticamente significativa (p = ${num(ab.mw.p, 2)}). Com n = ${ab.A.n + ab.B.n}, o resultado é inconclusivo: não prova que a prova social não funcione.`;
  }

  return (
    <main className="pz-wrap">
      <div className="pz-toolbar no-print">
        <span>Results Poster · os números atualizam-se sozinhos. Escreve nas caixas a tracejado e depois <b>Imprimir → Guardar como PDF</b> (A3, margens: nenhuma).</span>
        <button className="btn btn-primary pz-print" onClick={() => window.print()}>Imprimir / PDF</button>
        {over > 0 && <span className="pz-fit">O conteúdo passa {Math.round(over)} px da folha A3: ao imprimir é reduzido {Math.round((1 - 1587 / (1587 + over)) * 100)} % para caber numa página.</span>}
      </div>

      <div className="pz-sheet">
      <article className="pz" ref={posterRef}>
        <header className="pz-head">
          <div>
            <div className="pz-logo">LEVADA</div>
            <p className="pz-sub">Results Poster · 2 minutos de pausa, 100 metros de levada</p>
            <p className="pz-meta">Persuasive Computing · Universidade da Madeira · Demo Day 15 dez 2026</p>
            <p className="pz-team"><b>Grupo GREGS</b> · João Silva 2075520 · Luís Andrade 2131023 · João Freitas 2146823 · João Silva 2187423</p>
          </div>
          <div className="pz-qr">
            {qr && <img src={qr} alt="QR code da app Levada" />}
            <span>persuasive-computing-project.vercel.app</span>
          </div>
        </header>

        <section className="pz-kpis">
          <div><b>{pub.users}</b><span>utilizadores reais</span><small>fora da turma, ≥ 1 pausa</small></div>
          <div><b>{pub.behaviours}</b><span>pausas ativas validadas</span><small>≥ 100 s e ≥ 3 de 4 movimentos</small></div>
          <div><b>{num(perUserWeek)}</b><span>pausas / utilizador ativo / semana</span><small>métrica principal</small></div>
          <div><b>{pct(conversion)}</b><span>dos avisos viraram pausa</span><small>{ps.prompts} avisos mostrados</small></div>
        </section>

        <section className="pz-row">
          <div className="pz-card pz-grow">
            <h2>Pausas por semana</h2>
            <WeeklyChart weeks={weeks} />
          </div>
          <div className="pz-card pz-w40">
            <h2>Funil de utilizadores</h2>
            <Funnel f={ps.funnel} />
          </div>
        </section>

        <section className="pz-card">
          <h2>Experiência A/B · prova social no aviso da pausa</h2>
          <div className="pz-ab">
            <div className="pz-ab-left">
              <p><b>H1:</b> quem vê “Estudantes como tu já fizeram N pausas…” converte mais avisos em pausas do que quem não vê. <b>H0:</b> não há diferença.</p>
              <p className="pz-small">Atribuição aleatória 50/50 por utilizador no servidor. Métrica por utilizador: pausas ÷ avisos. Teste de Mann-Whitney U bilateral; IC 95 % por bootstrap (4000 reamostragens).</p>
              <p className="pz-verdict">{verdict}</p>
            </div>
            <table className="pz-table">
              <thead><tr><th></th><th>A · controlo</th><th>B · prova social</th></tr></thead>
              <tbody>
                <tr><td>Utilizadores</td><td>{ab.A.n}</td><td>{ab.B.n}</td></tr>
                <tr><td>Avisos / pausas</td><td>{ab.A.prompts} / {ab.A.completions}</td><td>{ab.B.prompts} / {ab.B.completions}</td></tr>
                <tr><td>Conversão média</td><td>{pct(ab.A.mean)}</td><td>{pct(ab.B.mean)}</td></tr>
                <tr><td>Conversão mediana</td><td>{pct(ab.A.median)}</td><td>{pct(ab.B.median)}</td></tr>
                <tr><td>Diferença B − A (IC 95 %)</td><td colSpan={2}>{ab.boot ? `${pct(ab.boot.diff, 1)}  [${pct(ab.boot.lo, 1)}; ${pct(ab.boot.hi, 1)}]` : '–'}</td></tr>
                <tr><td>Mann-Whitney</td><td colSpan={2}>{ab.mw ? `U = ${num(ab.mw.U, 1)} · z = ${num(ab.mw.z, 2)} · p = ${num(ab.mw.p, 3)} · r = ${num(ab.mw.r, 2)}` : 'amostra insuficiente'}</td></tr>
              </tbody>
            </table>
          </div>
        </section>

        <section className="pz-row pz-mech">
          <div className="pz-card"><h3>Efeito default (Kahneman)</h3><b>{pct(autoShare)}</b><p>das pausas começaram sozinhas ao fim de 10 s. {ps.skips} avisos recusados com “Agora não” ({pct(ps.prompts ? ps.skips / ps.prompts : null)}).</p></div>
          <div className="pz-card"><h3>Capacidade (Fogg)</h3><b>{pct(libShare)}</b><p>das pausas foram em modo biblioteca. {ps.incomplete} pausas não contaram por terem menos de 3 movimentos.</p></div>
          <div className="pz-card"><h3>Recompensa imediata</h3><b>{chTotal ? pct((ch.Sim || 0) / chTotal) : '–'}</b><p>responderam “Sim” a “Sentes-te melhor?” ({chTotal} respostas: {ch.Sim || 0} sim, {ch.Igual || 0} igual, {ch['Não'] || 0} não).</p></div>
          <div className="pz-card"><h3>Unidade (Cialdini)</h3><b>{ps.teams}</b><p>equipas com utilizadores reais · {ps.highfives} high-fives enviados · {ps.transparency_views} pessoas abriram “Como te tentamos convencer”.</p></div>
        </section>

        <section className="pz-row">
          <div className="pz-card pz-half">
            <h2>Metas vs realidade</h2>
            <table className="pz-table pz-goals">
              <thead><tr><th>Métrica</th><th>Meta</th><th>Real</th><th></th></tr></thead>
              <tbody>{goals.map(([m, g, r, ok]) => <tr key={m}><td>{m}</td><td>{g}</td><td><b>{r}</b></td><td className={ok ? 'pz-ok' : 'pz-ko'}>{ok ? '✓' : '✗'}</td></tr>)}</tbody>
            </table>
            <h3 className="pz-mt">O que falhou e porquê</h3>
            <Editable id="failed" hint="[Escrever: o que não correu como esperado e a vossa explicação. Ex.: recrutamento, dias sem uso, problemas técnicos.]" />
          </div>
          <div className="pz-card pz-half">
            <h2>Resposta ao Red Team</h2>
            <Editable id="redteam" hint="[Escrever: as 2–3 críticas principais da equipa revisora e o que fizemos com cada uma.]" />
            <h3 className="pz-mt">O que mudámos desde o canvas</h3>
            <ul className="pz-list">
              <li>A prova social não mostra números abaixo de 10 pausas, para evitar o efeito contrário (regra fixa, pré-registada).</li>
              <li>Mudar de equipa ou sair sem perder dados; os km ficam na equipa onde foram feitos.</li>
              <li>A liga mostra todos os membros; a exclusão de colegas de PC vale só para os números oficiais.</li>
            </ul>
            <Editable id="changes" hint="[Opcional: outras mudanças]" />
          </div>
        </section>

        <section className="pz-card pz-ethics">
          <h2>Ética e dados</h2>
          <p>ID anónimo e alcunha gerada · sem nomes, emails ou localização · 18+ · “Agora não” com o mesmo destaque que “Começar” · sem rankings individuais nem números inventados · botão para apagar os dados · técnicas explicadas na própria app. Todos os números deste poster vêm diretamente da base de dados, registados pelo servidor com hora; excluem colegas de Persuasive Computing e contas de teste.</p>
        </section>

        <footer className="pz-foot">
          Dados de {ps.first_event ? day(ps.first_event) : '–'} a {ps.last_event ? day(ps.last_event) : '–'} · gerado a {new Date(ps.generated_at).toLocaleString('pt-PT')} · números ao vivo em persuasive-computing-project.vercel.app/#/dados · dados brutos: exportação CSV entregue em anexo{seed ? ' · inclui dados de demonstração gerados' : ''}
        </footer>
      </article>
      </div>
    </main>
  );
}
