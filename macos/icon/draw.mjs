import { writeFileSync } from 'node:fs'

const sq = (x, y, s, n = 5, N = 180) => {
  const a = s / 2, cx = x + a, cy = y + a
  let d = ''
  for (let i = 0; i < N; i++) {
    const t = (i / N) * 2 * Math.PI, c = Math.cos(t), si = Math.sin(t)
    const px = cx + a * Math.sign(c) * Math.abs(c) ** (2 / n), py = cy + a * Math.sign(si) * Math.abs(si) ** (2 / n)
    d += (i ? 'L' : 'M') + px.toFixed(1) + ' ' + py.toFixed(1)
  }
  return d + 'Z'
}
const SQ = sq(100, 100, 824), SQ32 = sq(3.1, 3.1, 25.8)
const PAL = {
  default: { bg: ['#8f74f8', '#4b2eb7'], fg: ['#ffffff', '#ddd4ff'], ac: ['#ffd877', '#f3a51c'], dk: ['#2b1c68', '#160d40'], gl: '#5b3bd2', sh: '#1a0b52', edge: 0.75, sheen: 0.22, ds: 0.32 },
  dark: { bg: ['#2e2746', '#0f0b1b'], fg: ['#d6c9ff', '#8f74f0'], ac: ['#ffd877', '#e2961a'], dk: ['#0a0714', '#040309'], gl: '#1b1238', sh: '#000000', edge: 0.3, sheen: 0.1, ds: 0.45 },
}
const lg = (id, [a, b]) =>
  `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`
const blk = (P, x, y, w, h, r, f, cast = true) =>
  (cast ? `<rect x="${x}" y="${y + h * 0.16}" width="${w}" height="${h}" rx="${r}" fill="${P.sh}" opacity=".4" filter="url(#bl)"/>` : '') +
  `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="url(#${f})"/><rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="url(#sp)"/><rect x="${x + 2}" y="${y + 2}" width="${w - 4}" height="${h - 4}" rx="${Math.max(r - 2, 0)}" fill="none" stroke="url(#le)" stroke-width="4"/>`

function master(v) {
  const P = PAL[v]
  const defs = `<defs>${lg('bg', P.bg)}${lg('fg', P.fg)}${lg('ac', P.ac)}${lg('dk', P.dk)}
<linearGradient id="sp" x1="0" y1="0" x2="0" y2="1"><stop offset=".55" stop-color="${P.sh}" stop-opacity="0"/><stop offset="1" stop-color="${P.sh}" stop-opacity=".26"/></linearGradient>
<linearGradient id="le" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="${P.edge}"/><stop offset=".4" stop-color="#fff" stop-opacity="0"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="${P.edge * 0.7}"/><stop offset=".45" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff" stop-opacity=".1"/></linearGradient>
<radialGradient id="sn" cx=".5" cy="0" r=".85"><stop offset="0" stop-color="#fff" stop-opacity="${P.sheen}"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<filter id="ds" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000" flood-opacity="${P.ds}"/></filter>
<filter id="bl" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="10"/></filter>
<clipPath id="cp"><path d="${SQ}"/></clipPath></defs>`
  const tile = blk(P, 353, 176, 318, 318, 74, 'fg') +
    `<path d="M484 266L484 404L590 335Z" fill="${P.gl}" stroke="${P.gl}" stroke-width="26" stroke-linejoin="round"/>`
  const blocks = [[392, 522], [476, 522], [560, 522], [434, 606], [518, 606]].map(([x, y]) => blk(P, x, y, 72, 72, 16, 'fg')).join('')
  const tip = `<rect x="316" y="806" width="392" height="28" rx="14" fill="url(#dk)"/><rect x="332" y="806" width="360" height="3" rx="1.5" fill="#fff" opacity=".28"/>` +
    `<ellipse cx="512" cy="806" rx="90" ry="12" fill="${P.ac[0]}" opacity=".75" filter="url(#bl)"/>` + blk(P, 476, 690, 72, 72, 16, 'ac')
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">${defs}<path d="${SQ}" fill="url(#bg)" filter="url(#ds)"/><path d="${SQ}" fill="url(#sn)"/><g clip-path="url(#cp)">${tile}${blocks}${tip}</g><path d="${SQ}" fill="none" stroke="url(#rim)" stroke-width="5"/></svg>\n`
}

function small(v) {
  const P = PAL[v]
  const b = (x, y, f) => `<rect x="${x}" y="${y}" width="2" height="2" rx=".4" fill="url(#${f})"/>`
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="32" height="32"><defs>${lg('bg', P.bg)}${lg('fg', P.fg)}${lg('ac', P.ac)}<filter id="ds" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy=".5" stdDeviation=".5" flood-opacity=".3"/></filter></defs><path d="${SQ32}" fill="url(#bg)" filter="url(#ds)"/><rect x="11" y="5" width="10" height="9" rx="2.2" fill="url(#fg)"/><path d="M14.8 7.3v4.4l3.6-2.2z" fill="${P.gl}"/>${b(11, 16, 'fg')}${b(15, 16, 'fg')}${b(19, 16, 'fg')}${b(13, 20, 'fg')}${b(17, 20, 'fg')}${b(15, 24, 'ac')}</svg>\n`
}

const dir = new URL('.', import.meta.url)
writeFileSync(new URL('AppIcon.svg', dir), master('default'))
writeFileSync(new URL('AppIcon-small.svg', dir), small('default'))
writeFileSync(new URL('../../site/icon.svg', dir), master('default'))
writeFileSync(new URL('../../site/favicon.svg', dir), small('default'))
