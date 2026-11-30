// Converts a provider event into the one game shape every bug design draws from.
// `state` is exactly the Live Activity ContentState the iOS app decodes, so keep
// its keys in sync with ios/Shared/ScoreBugAttributes.swift.
import { LEAGUES } from './leagues.js';

const CLOCK_SPORTS = new Set(['basketball', 'football', 'hockey']);

function luminance(hex) {
  const n = parseInt(hex, 16);
  const ch = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * ch[0] + 0.7152 * ch[1] + 0.0722 * ch[2];
}

function darken(hex, factor) {
  const n = parseInt(hex, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255]
    .map((v) => Math.round(v * factor).toString(16).padStart(2, '0'))
    .join('');
}

/** A team color that white text stays readable on. */
export function teamColor(primary, alternate) {
  const valid = (c) => typeof c === 'string' && /^[0-9a-f]{6}$/i.test(c);
  const candidates = [primary, alternate].filter(valid);
  if (candidates.length === 0) return '#3A4454';
  const ok = candidates.find((c) => luminance(c) < 0.35);
  if (ok) return `#${ok.toUpperCase()}`;
  let c = candidates[0];
  while (luminance(c) >= 0.35) c = darken(c, 0.8);
  return `#${c.toUpperCase()}`;
}

/** "5:02 - 4th" -> "4TH", "Top 7th" -> "TOP 7TH", "Final/OT" -> "FINAL/OT". */
export function periodLabel(status, shortDetail) {
  if (status === 'pre') return '';
  const detail = String(shortDetail ?? '').trim();
  const dash = detail.match(/^[\d:.]+\s+-\s+(.+)$/);
  return (dash ? dash[1] : detail).toUpperCase().replace(/^END OF /, 'END ');
}

function team(leagueKey, competitor) {
  const t = competitor.team ?? {};
  const abbr = (t.abbreviation || t.shortDisplayName || t.displayName || '?').toUpperCase().slice(0, 5);
  const record = competitor.records?.[0]?.summary;
  return {
    id: `${leagueKey}-${t.id}`,
    abbr,
    name: t.location || t.shortDisplayName || t.displayName || abbr,
    color: teamColor(t.color, t.alternateColor),
    record: typeof record === 'string' ? record.slice(0, 12) : null,
  };
}

const clip = (text, max) => {
  const s = String(text ?? '').replace(/\s+/g, ' ').trim();
  return s.length > max ? `${s.slice(0, max - 1)}…` : s;
};
const count = (v) => (Number.isInteger(v) && v >= 0 && v <= 9 ? v : null);
const stat = (competitor, name) => {
  const v = Number(competitor.statistics?.find((s) => s.name === name)?.displayValue);
  return Number.isFinite(v) ? v : null;
};
const lineScore = (competitor) => {
  const line = (competitor.linescores ?? []).map((l) => Number(l.value)).filter(Number.isFinite);
  return line.length ? line.slice(0, 20) : null;
};

/** "Saka 23', 61' · Rice 70' (P)" for one team, from the match's goal events. */
function scorers(details, teamId) {
  const byPlayer = new Map();
  for (const d of details) {
    if (!d.scoringPlay || d.shootout || String(d.team?.id) !== teamId) continue;
    const who = d.athletesInvolved?.[0];
    const name = (who?.shortName || who?.displayName || 'Goal').replace(/^\S\.\s+/, '');
    const tag = d.ownGoal ? ' (OG)' : d.penaltyKick ? ' (P)' : '';
    const key = name + tag;
    byPlayer.set(key, [...(byPlayer.get(key) ?? []), d.clock?.displayValue ?? '']);
  }
  const text = [...byPlayer].map(([key, mins]) => {
    const [name, tag = ''] = key.split(/(?= \()/);
    return `${name} ${mins.filter(Boolean).join(', ')}${tag}`.trim();
  }).join(' · ');
  return text ? clip(text, 70) : null;
}

function situation(sport, comp, home, away) {
  const homeId = String(home.team?.id);
  const awayId = String(away.team?.id);
  const s = comp.situation ?? {};
  const out = {
    situation: null, bases: null, possession: null,
    homeTimeouts: count(s.homeTimeouts), awayTimeouts: count(s.awayTimeouts),
    redZone: null, ballSpot: null, matchup: null,
    homeNote: null, awayNote: null, homeReds: null, awayReds: null,
    lastPlay: s.lastPlay?.text ? clip(s.lastPlay.text, 90) : null,
    homeLine: lineScore(home), awayLine: lineScore(away),
  };
  if (sport === 'baseball' && typeof s.outs === 'number') {
    out.situation = `${s.outs} OUT · ${s.balls ?? 0}-${s.strikes ?? 0}`;
    out.bases = [Boolean(s.onFirst), Boolean(s.onSecond), Boolean(s.onThird)];
    const pitcher = s.pitcher?.athlete?.shortName;
    const batter = s.batter?.athlete?.shortName;
    const parts = [pitcher && `P ${pitcher}`, batter && `AB ${batter}`].filter(Boolean);
    if (parts.length) out.matchup = clip(parts.join(' · '), 48);
  } else if (sport === 'football') {
    const text = s.shortDownDistanceText || s.downDistanceText;
    if (text) out.situation = String(text).toUpperCase();
    if (s.possession != null) {
      if (String(s.possession) === homeId) out.possession = 'home';
      else if (String(s.possession) === awayId) out.possession = 'away';
    }
    if (typeof s.isRedZone === 'boolean') out.redZone = s.isRedZone;
    if (s.possessionText) out.ballSpot = clip(s.possessionText, 10).toUpperCase();
  } else if (sport === 'hockey') {
    // The feed has saves, not shots: a team's shots on goal = its goals + the other goalie's saves.
    const hs = stat(home, 'saves');
    const as = stat(away, 'saves');
    if (hs != null && as != null && comp.status?.type?.state !== 'pre') {
      const homeShots = (parseInt(home.score, 10) || 0) + as;
      const awayShots = (parseInt(away.score, 10) || 0) + hs;
      out.situation = `SOG ${awayShots}-${homeShots}`;
    }
  } else if (sport === 'soccer') {
    const details = Array.isArray(comp.details) ? comp.details : [];
    out.homeNote = scorers(details, homeId);
    out.awayNote = scorers(details, awayId);
    const reds = (id) => details.filter((d) => d.redCard && String(d.team?.id) === id).length;
    out.homeReds = reds(homeId) || null;
    out.awayReds = reds(awayId) || null;
  }
  return out;
}

export function normalizeEvent(leagueKey, ev) {
  const league = LEAGUES[leagueKey];
  const comp = ev?.competitions?.[0];
  const st = comp?.status ?? ev?.status;
  const home = comp?.competitors?.find((c) => c.homeAway === 'home');
  const away = comp?.competitors?.find((c) => c.homeAway === 'away');
  if (!league || !st?.type || !home || !away) return null;

  const status = ['pre', 'in', 'post'].includes(st.type.state) ? st.type.state : 'pre';
  const shortDetail = st.type.shortDetail ?? st.type.detail ?? '';
  const midPeriod = /^[\d:.]+\s+-\s+/.test(shortDetail);
  const hasClock = status === 'in' && CLOCK_SPORTS.has(league.sport) && typeof st.clock === 'number' && midPeriod;
  const startMs = Date.parse(comp.date ?? ev.date);

  const tv = comp.broadcasts?.find((b) => b.market === 'national')?.names?.[0] ?? comp.broadcasts?.[0]?.names?.[0];

  return {
    id: `${leagueKey}-${ev.id}`,
    league: leagueKey,
    leagueName: league.name,
    sport: league.sport,
    startTime: Number.isFinite(startMs) ? Math.floor(startMs / 1000) : 0,
    tv: typeof tv === 'string' ? clip(tv, 16) : null,
    home: team(leagueKey, home),
    away: team(leagueKey, away),
    state: {
      status,
      homeScore: parseInt(home.score, 10) || 0,
      awayScore: parseInt(away.score, 10) || 0,
      periodLabel: periodLabel(status, shortDetail),
      clockSeconds: hasClock ? st.clock : null,
      clockRunning: false, // filled in by the poller, which sees the clock over time
      clockAsOf: 0,
      ...situation(league.sport, comp, home, away),
    },
  };
}

/**
 * Everything a viewer would notice, minus the ticking clock value itself. The last-play
 * text is left out too: it changes on every play and rides along with the next push.
 */
export function pushKey(state) {
  const { clockSeconds, clockAsOf, lastPlay, ...rest } = state;
  return JSON.stringify({ ...rest, hasClock: clockSeconds != null });
}
