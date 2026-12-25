(function (global) {
  'use strict';

  const LIGHT_PALETTE = {
    canvas: '#FFFFFF',
    titleText: '#0F172A',
    subtitleText: '#475569',
    edgeDefault: '#475569',
    edgeLabelBg: '#FFFFFF',
    edgeLabelBorder: '#CBD5E1',
    edgeLabelText: '#1E293B',
    badgeBg: '#FEF3C7',
    badgeBorder: '#D97706',
    badgeText: '#92400E',
    navBg: 'rgba(255,255,255,0.22)',
    navText: '#FFFFFF',
    boundaryBg: 'rgba(241, 245, 249, 0.72)',
    boundaryBgAlt: 'rgba(226, 232, 240, 0.55)',
    boundaryBorder: '#94A3B8',
    boundaryTitle: '#0F172A',
    boundarySub: '#475569',
    colors: {
      primary:   { fill: '#2563EB', stroke: '#1D4ED8', text: '#FFFFFF', sub: '#DBEAFE', muted: '#EFF6FF' },
      secondary: { fill: '#3B82F6', stroke: '#2563EB', text: '#FFFFFF', sub: '#DBEAFE', muted: '#EFF6FF' },
      muted:     { fill: '#64748B', stroke: '#475569', text: '#FFFFFF', sub: '#E2E8F0', muted: '#F1F5F9' },
      slate:     { fill: '#475569', stroke: '#334155', text: '#FFFFFF', sub: '#CBD5E1', muted: '#F1F5F9' },
      gray:      { fill: '#64748B', stroke: '#475569', text: '#FFFFFF', sub: '#E2E8F0', muted: '#F1F5F9' },
      blue:      { fill: '#1D4ED8', stroke: '#1E40AF', text: '#FFFFFF', sub: '#BFDBFE', muted: '#EFF6FF' },
      sky:       { fill: '#0284C7', stroke: '#0369A1', text: '#FFFFFF', sub: '#BAE6FD', muted: '#F0F9FF' },
      indigo:    { fill: '#4F46E5', stroke: '#4338CA', text: '#FFFFFF', sub: '#C7D2FE', muted: '#EEF2FF' },
      green:     { fill: '#059669', stroke: '#047857', text: '#FFFFFF', sub: '#A7F3D0', muted: '#ECFDF5' },
      amber:     { fill: '#D97706', stroke: '#B45309', text: '#FFFFFF', sub: '#FDE68A', muted: '#FFFBEB' },
      red:       { fill: '#B91C1C', stroke: '#991B1B', text: '#FFFFFF', sub: '#FECACA', muted: '#FEF2F2' },
    }
  };

  const DARK_PALETTE = {
    canvas: '#0D131D',
    titleText: '#F1F5F9',
    subtitleText: '#94A3B8',
    edgeDefault: '#94A3B8',
    edgeLabelBg: '#1E293B',
    edgeLabelBorder: '#475569',
    edgeLabelText: '#E2E8F0',
    badgeBg: '#451A03',
    badgeBorder: '#F59E0B',
    badgeText: '#FDE68A',
    navBg: 'rgba(255,255,255,0.18)',
    navText: '#F8FAFC',
    boundaryBg: 'rgba(30, 41, 59, 0.55)',
    boundaryBgAlt: 'rgba(51, 65, 85, 0.38)',
    boundaryBorder: '#64748B',
    boundaryTitle: '#F1F5F9',
    boundarySub: '#94A3B8',
    colors: {
      primary:   { fill: '#1D4ED8', stroke: '#60A5FA', text: '#F8FAFC', sub: '#BFDBFE', muted: '#1E293B' },
      secondary: { fill: '#2563EB', stroke: '#93C5FD', text: '#F8FAFC', sub: '#DBEAFE', muted: '#1E293B' },
      muted:     { fill: '#334155', stroke: '#64748B', text: '#F8FAFC', sub: '#CBD5E1', muted: '#0F172A' },
      slate:     { fill: '#334155', stroke: '#64748B', text: '#F8FAFC', sub: '#CBD5E1', muted: '#0F172A' },
      gray:      { fill: '#475569', stroke: '#94A3B8', text: '#F8FAFC', sub: '#E2E8F0', muted: '#1E293B' },
      blue:      { fill: '#1E40AF', stroke: '#60A5FA', text: '#F8FAFC', sub: '#BFDBFE', muted: '#172554' },
      sky:       { fill: '#0369A1', stroke: '#38BDF8', text: '#F8FAFC', sub: '#BAE6FD', muted: '#082F49' },
      indigo:    { fill: '#3730A3', stroke: '#818CF8', text: '#F8FAFC', sub: '#C7D2FE', muted: '#1E1B4B' },
      green:     { fill: '#047857', stroke: '#34D399', text: '#F8FAFC', sub: '#A7F3D0', muted: '#064E3B' },
      amber:     { fill: '#B45309', stroke: '#FBBF24', text: '#F8FAFC', sub: '#FDE68A', muted: '#451A03' },
      red:       { fill: '#991B1B', stroke: '#F87171', text: '#F8FAFC', sub: '#FECACA', muted: '#450A0A' },
    }
  };

  function esc(str) {
    return String(str ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function hexToRgb(hex) {
    const clean = hex.replace('#', '');
    if (clean.length === 3) {
      return [
        parseInt(clean[0] + clean[0], 16),
        parseInt(clean[1] + clean[1], 16),
        parseInt(clean[2] + clean[2], 16),
      ];
    }
    return [
      parseInt(clean.slice(0, 2), 16),
      parseInt(clean.slice(2, 4), 16),
      parseInt(clean.slice(4, 6), 16),
    ];
  }

  function isLightColor(hex) {
    const [r, g, b] = hexToRgb(hex);
    const luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luma > 155;
  }

  function shadeColor(hex, factor) {
    const [r, g, b] = hexToRgb(hex);
    const clamp = v => Math.max(0, Math.min(255, Math.round(v)));
    return '#' + [clamp(r * factor), clamp(g * factor), clamp(b * factor)]
      .map(v => v.toString(16).padStart(2, '0')).join('');
  }

  function resolveColor(colorName, palette) {
    if (!colorName) return palette.colors.primary;
    const key = String(colorName).toLowerCase();
    if (palette.colors[key]) return palette.colors[key];
    if (/^#[0-9a-f]{3,6}$/i.test(key)) {
      const light = isLightColor(key);
      return {
        fill: key,
        stroke: shadeColor(key, light ? 0.72 : 1.25),
        text: light ? '#0F172A' : '#FFFFFF',
        sub: light ? '#334155' : 'rgba(255,255,255,0.84)',
        muted: key,
      };
    }
    return palette.colors.primary;
  }

  function resolveEdgeColor(colorName, palette) {
    if (!colorName) return palette.edgeDefault;
    const key = String(colorName).toLowerCase();
    if (key === 'gray' || key === 'grey' || key === 'muted' || key === 'slate') return palette.edgeDefault;
    if (palette.colors[key]) return palette.colors[key].fill;
    if (/^#[0-9a-f]{3,6}$/i.test(key)) return key;
    return palette.edgeDefault;
  }

  function estimateCharWidth(fontSize, bold) {
    return fontSize * (bold ? 0.56 : 0.51);
  }

  function wrapText(text, maxWidth, fontSize, maxLines, bold) {
    const raw = String(text ?? '').replace(/\s+/g, ' ').trim();
    if (!raw) return [];
    const maxChars = Math.max(8, Math.floor(maxWidth / estimateCharWidth(fontSize, bold)));
    const words = raw.split(' ');
    const lines = [];
    let current = '';

    for (const word of words) {
      if (!current) {
        current = word.length > maxChars ? word.slice(0, Math.max(1, maxChars - 1)) + '…' : word;
      } else if (current.length + 1 + word.length <= maxChars) {
        current += ' ' + word;
      } else {
        lines.push(current);
        if (lines.length >= maxLines) {
          const last = lines[maxLines - 1];
          lines[maxLines - 1] = last.length > maxChars - 1
            ? last.slice(0, Math.max(1, maxChars - 1)) + '…'
            : last.replace(/[.,;:\s]+$/, '') + '…';
          return lines;
        }
        current = word.length > maxChars ? word.slice(0, Math.max(1, maxChars - 1)) + '…' : word;
      }
    }
    if (current) lines.push(current);
    return lines.slice(0, maxLines);
  }

  function pointsToPath(points) {
    if (!points || points.length === 0) return '';
    if (points.length === 1) return `M ${points[0][0]} ${points[0][1]}`;
    if (points.length === 2) {
      return `M ${points[0][0]} ${points[0][1]} L ${points[1][0]} ${points[1][1]}`;
    }
    // Graphviz emits cubic Bezier control points: p0, c1, c2, p1, c3, c4, p2...
    let d = `M ${points[0][0].toFixed(1)} ${points[0][1].toFixed(1)}`;
    let i = 1;
    while (i + 2 < points.length) {
      const c1 = points[i], c2 = points[i + 1], p = points[i + 2];
      d += ` C ${c1[0].toFixed(1)} ${c1[1].toFixed(1)}, ${c2[0].toFixed(1)} ${c2[1].toFixed(1)}, ${p[0].toFixed(1)} ${p[1].toFixed(1)}`;
      i += 3;
    }
    while (i < points.length) {
      d += ` L ${points[i][0].toFixed(1)} ${points[i][1].toFixed(1)}`;
      i += 1;
    }
    return d;
  }

  function hasToBeTag(obj) {
    return Array.isArray(obj?.tags) && obj.tags.some(t => String(t).toLowerCase() === 'tobe');
  }

  function renderShape(node, col, dashed, isDark) {
    const x = node.x;
    const y = node.y;
    const w = node.width;
    const h = node.height;
    const dashAttr = dashed ? ' stroke-dasharray="8 5"' : '';
    const strokeW = dashed ? '2' : '1.5';
    const shape = String(node.shape || 'rectangle').toLowerCase();

    if (shape === 'storage' || shape === 'cylinder') {
      const ry = Math.min(18, Math.max(10, h * 0.11));
      const bodyTop = y + ry;
      const bodyBot = y + h - ry;
      const cx = x + w / 2;
      const d = `M ${x} ${bodyTop} A ${w / 2} ${ry} 0 0 1 ${x + w} ${bodyTop} L ${x + w} ${bodyBot} A ${w / 2} ${ry} 0 0 1 ${x} ${bodyBot} Z`;
      const topArc = `M ${x} ${bodyTop} A ${w / 2} ${ry} 0 0 0 ${x + w} ${bodyTop}`;
      const topHighlight = shadeColor(col.fill, isDark ? 1.18 : 1.12);
      return [
        `<path d="${d}" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`,
        `<ellipse cx="${cx}" cy="${bodyTop}" rx="${w / 2}" ry="${ry}" fill="${topHighlight}" opacity="0.55"/>`,
        `<path d="${topArc}" fill="none" stroke="${col.stroke}" stroke-width="1.3"${dashAttr}/>`,
      ].join('');
    }

    if (shape === 'queue') {
      const rx = Math.min(18, Math.max(10, w * 0.06));
      const cy = y + h / 2;
      const d = `M ${x + rx} ${y} L ${x + w - rx} ${y} A ${rx} ${h / 2} 0 0 1 ${x + w - rx} ${y + h} L ${x + rx} ${y + h} A ${rx} ${h / 2} 0 0 1 ${x + rx} ${y} Z`;
      return [
        `<path d="${d}" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`,
        `<ellipse cx="${x + w - rx}" cy="${cy}" rx="${rx}" ry="${h / 2}" fill="none" stroke="${col.stroke}" stroke-width="1.3"${dashAttr}/>`,
      ].join('');
    }

    if (shape === 'browser') {
      const barH = 22;
      const parts = [
        `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="10" ry="10" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`,
        `<path d="M ${x} ${y + barH} L ${x + w} ${y + barH}" stroke="${col.stroke}" stroke-width="1" opacity="0.7"/>`,
        `<circle cx="${x + 14}" cy="${y + barH / 2}" r="3.2" fill="${col.text}" opacity="0.55"/>`,
        `<circle cx="${x + 25}" cy="${y + barH / 2}" r="3.2" fill="${col.text}" opacity="0.45"/>`,
        `<circle cx="${x + 36}" cy="${y + barH / 2}" r="3.2" fill="${col.text}" opacity="0.35"/>`,
      ];
      return parts.join('');
    }

    if (shape === 'mobile') {
      return [
        `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="16" ry="16" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`,
        `<rect x="${x + w / 2 - 22}" y="${y + 7}" width="44" height="4" rx="2" fill="${col.text}" opacity="0.4"/>`,
        `<rect x="${x + w / 2 - 24}" y="${y + h - 9}" width="48" height="3.5" rx="2" fill="${col.text}" opacity="0.4"/>`,
      ].join('');
    }

    if (shape === 'person') {
      const cx = x + w / 2;
      return [
        `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="14" ry="14" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`,
        `<circle cx="${cx}" cy="${y + 24}" r="10" fill="${col.text}" opacity="0.92"/>`,
        `<path d="M ${cx - 17} ${y + 44} C ${cx - 17} ${y + 34}, ${cx + 17} ${y + 34}, ${cx + 17} ${y + 44}" fill="${col.text}" opacity="0.92"/>`,
      ].join('');
    }

    return `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="10" ry="10" fill="${col.fill}" stroke="${col.stroke}" stroke-width="${strokeW}"${dashAttr} filter="url(#lc4-shadow)"/>`;
  }

  function renderCompoundNode(node, palette) {
    const dashed = node.style?.border === 'dashed' || hasToBeTag(node);
    const isDark = palette === DARK_PALETTE;
    const fill = node.level % 2 === 0 ? palette.boundaryBg : palette.boundaryBgAlt;
    let stroke = palette.boundaryBorder;
    let titleColor = palette.boundaryTitle;
    if (node.color && node.color !== 'muted' && node.color !== 'slate' && node.color !== 'gray') {
      const c = resolveColor(node.color, palette);
      stroke = c.stroke;
      titleColor = isDark ? '#F1F5F9' : c.stroke;
    }
    const dashAttr = dashed ? ' stroke-dasharray="8 5"' : ' stroke-dasharray="4 3"';
    const parts = [
      `<g class="lc4-node lc4-compound" data-node-id="${esc(node.id)}" data-model-ref="${esc(node.modelRef || node.id)}" data-title="${esc(node.title)}" data-kind="${esc(node.kind)}" data-tech="${esc(node.technology)}" data-desc="${esc(node.description)}" data-tags="${esc((node.tags || []).join(','))}"${node.navigateTo ? ` data-navigate-to="${esc(node.navigateTo)}"` : ''}>`,
      `<rect x="${node.x}" y="${node.y}" width="${node.width}" height="${node.height}" rx="12" ry="12" fill="${fill}" stroke="${stroke}" stroke-width="1.5"${dashAttr}/>`,
      `<text x="${node.x + 14}" y="${node.y + 22}" font-size="13" font-weight="700" fill="${titleColor}">${esc(node.title)}</text>`,
    ];
    if (node.technology) {
      parts.push(`<text x="${node.x + 14}" y="${node.y + 37}" font-size="10.5" fill="${palette.boundarySub}">[${esc(node.technology)}]</text>`);
    }
    if (node.navigateTo) {
      const bx = node.x + node.width - 28;
      const by = node.y + 8;
      parts.push(`<g class="lc4-nav-badge" data-navigate-to="${esc(node.navigateTo)}" style="cursor:pointer"><rect x="${bx}" y="${by}" width="20" height="20" rx="5" fill="${stroke}" opacity="0.18"/><text x="${bx + 10}" y="${by + 14}" text-anchor="middle" font-size="12" font-weight="700" fill="${titleColor}">↗</text></g>`);
    }
    parts.push('</g>');
    return parts.join('');
  }

  function renderLeafNode(node, palette) {
    const isDark = palette === DARK_PALETTE;
    const col = resolveColor(node.color, palette);
    const dashed = node.style?.border === 'dashed' || hasToBeTag(node);
    const toBe = hasToBeTag(node);
    const shape = String(node.shape || 'rectangle').toLowerCase();
    const opacity = toBe ? ' opacity="0.93"' : '';

    let topPad = 18;
    let botPad = 12;
    if (shape === 'person') topPad = 50;
    else if (shape === 'storage' || shape === 'cylinder') { topPad = Math.min(28, node.height * 0.16) + 12; botPad = 16; }
    else if (shape === 'browser') topPad = 28;
    else if (shape === 'mobile') { topPad = 20; botPad = 18; }

    const innerW = Math.max(80, node.width - 26);
    const titleSize = 13.5;
    const techSize = 10.5;
    const descSize = 11;

    const titleLines = wrapText(node.title, innerW - (node.navigateTo ? 18 : 0), titleSize, 2, true);
    const techLine = node.technology ? `[${node.technology}]` : (node.kind ? `[${node.kind}]` : '');
    const techLines = techLine ? wrapText(techLine, innerW, techSize, 1, false) : [];

    const usedTop = titleLines.length * 16 + (techLines.length ? techLines.length * 14 + 2 : 0);
    const availForDesc = Math.max(0, node.height - topPad - botPad - usedTop - (toBe ? 14 : 6));
    const maxDescLines = Math.max(0, Math.min(4, Math.floor(availForDesc / 14)));
    const descLines = (node.description && maxDescLines > 0)
      ? wrapText(node.description, innerW, descSize, maxDescLines, false)
      : [];

    const totalTextH = usedTop + (descLines.length ? 5 + descLines.length * 14 : 0);
    let curY = node.y + topPad + Math.max(0, (node.height - topPad - botPad - totalTextH) / 2) + 12;
    const cx = node.x + node.width / 2;

    const parts = [
      `<g class="lc4-node lc4-leaf${node.navigateTo ? ' lc4-clickable' : ''}" data-node-id="${esc(node.id)}" data-model-ref="${esc(node.modelRef || node.id)}" data-title="${esc(node.title)}" data-kind="${esc(node.kind)}" data-tech="${esc(node.technology)}" data-desc="${esc(node.description)}" data-tags="${esc((node.tags || []).join(','))}"${node.navigateTo ? ` data-navigate-to="${esc(node.navigateTo)}"` : ''}${opacity}>`,
      renderShape(node, col, dashed, isDark),
    ];

    for (const ln of titleLines) {
      parts.push(`<text x="${cx}" y="${curY.toFixed(1)}" text-anchor="middle" font-size="${titleSize}" font-weight="700" fill="${col.text}">${esc(ln)}</text>`);
      curY += 16;
    }
    if (techLines.length) {
      curY += 1;
      for (const ln of techLines) {
        parts.push(`<text x="${cx}" y="${curY.toFixed(1)}" text-anchor="middle" font-size="${techSize}" font-weight="500" fill="${col.sub}">${esc(ln)}</text>`);
        curY += 14;
      }
    }
    if (descLines.length) {
      curY += 4;
      for (const ln of descLines) {
        parts.push(`<text x="${cx}" y="${curY.toFixed(1)}" text-anchor="middle" font-size="${descSize}" fill="${col.text}" opacity="0.88">${esc(ln)}</text>`);
        curY += 14;
      }
    }

    if (toBe) {
      const pw = 40, ph = 15;
      const px = node.x + 10;
      const py = shape === 'browser' ? node.y + 27 : (shape === 'storage' || shape === 'cylinder' ? node.y + Math.min(20, node.height * 0.14) + 2 : node.y + 8);
      parts.push(`<rect x="${px}" y="${py}" width="${pw}" height="${ph}" rx="4" fill="${palette.badgeBg}" stroke="${palette.badgeBorder}" stroke-width="0.9"/>`);
      parts.push(`<text x="${px + pw / 2}" y="${py + 11}" text-anchor="middle" font-size="9" font-weight="700" fill="${palette.badgeText}">To-Be</text>`);
    }

    if (node.navigateTo) {
      const bx = node.x + node.width - 26;
      const by = shape === 'browser' ? node.y + 26 : (shape === 'storage' || shape === 'cylinder' ? node.y + Math.min(20, node.height * 0.14) + 2 : node.y + 8);
      parts.push(`<rect x="${bx}" y="${by}" width="19" height="19" rx="5" fill="${palette.navBg}"/>`);
      parts.push(`<text x="${bx + 9.5}" y="${by + 13.5}" text-anchor="middle" font-size="11.5" font-weight="700" fill="${col.text}">↗</text>`);
    }

    parts.push('</g>');
    return parts.join('');
  }

  function renderEdge(edge, palette, idx) {
    if (!edge.points || edge.points.length < 2) return '';
    const d = pointsToPath(edge.points);
    const stroke = resolveEdgeColor(edge.color, palette);
    const dashed = edge.line === 'dashed' || hasToBeTag(edge);
    const dotted = edge.line === 'dotted';
    const dashAttr = dotted ? ' stroke-dasharray="2 4"' : (dashed ? ' stroke-dasharray="6 4"' : '');
    const markerId = `lc4-arrow-${idx}`;
    const hasHead = edge.head !== 'none';
    const markerEnd = hasHead ? ` marker-end="url(#${markerId})"` : '';

    const defs = hasHead
      ? `<marker id="${markerId}" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M 0 1 L 9 5 L 0 9 z" fill="${stroke}"/></marker>`
      : '';

    const parts = [
      defs,
      `<g class="lc4-edge" data-edge-id="${esc(edge.id)}" data-source="${esc(edge.source)}" data-target="${esc(edge.target)}" data-label="${esc(edge.label)}" data-tech="${esc(edge.description || edge.technology || '')}">`,
      `<path d="${d}" fill="none" stroke="transparent" stroke-width="14"/>`,
      `<path class="lc4-edge-line" d="${d}" fill="none" stroke="${stroke}" stroke-width="1.6"${dashAttr}${markerEnd}/>`,
    ];

    const labelText = String(edge.label || '').trim();
    const techText = String(edge.description || edge.technology || '').trim();
    if (labelText || techText) {
      let lx, ly;
      if (edge.labelBBox) {
        lx = edge.labelBBox.x + edge.labelBBox.width / 2;
        ly = edge.labelBBox.y + edge.labelBBox.height / 2;
      } else {
        const mid = edge.points[Math.floor(edge.points.length / 2)];
        lx = mid[0];
        ly = mid[1];
      }
      const lLines = labelText ? wrapText(labelText, 190, 10.5, 2, true) : [];
      const tLines = techText ? wrapText(`[${techText}]`, 180, 9.5, 1, false) : [];
      const maxLen = Math.max(
        ...lLines.map(s => s.length * 6.0),
        ...tLines.map(s => s.length * 5.2),
        28
      );
      const pillW = Math.min(208, maxLen + 14);
      const pillH = lLines.length * 13 + tLines.length * 12 + 8;
      const px = lx - pillW / 2;
      const py = ly - pillH / 2;
      parts.push(`<rect x="${px.toFixed(1)}" y="${py.toFixed(1)}" width="${pillW.toFixed(1)}" height="${pillH.toFixed(1)}" rx="5" fill="${palette.edgeLabelBg}" stroke="${palette.edgeLabelBorder}" stroke-width="0.9" opacity="0.95"/>`);
      let ty = py + 13;
      for (const s of lLines) {
        parts.push(`<text x="${lx.toFixed(1)}" y="${ty.toFixed(1)}" text-anchor="middle" font-size="10.2" font-weight="600" fill="${palette.edgeLabelText}">${esc(s)}</text>`);
        ty += 13;
      }
      for (const s of tLines) {
        parts.push(`<text x="${lx.toFixed(1)}" y="${ty.toFixed(1)}" text-anchor="middle" font-size="9.2" fill="${palette.subtitleText}">${esc(s)}</text>`);
        ty += 12;
      }
    }

    parts.push('</g>');
    return parts.join('');
  }

  function renderLikeC4DiagramToSVG(diagram, options) {
    const opts = options || {};
    const theme = opts.theme === 'dark' ? 'dark' : 'light';
    const palette = theme === 'dark' ? DARK_PALETTE : LIGHT_PALETTE;
    const includeHeader = opts.includeHeader !== false;
    const includeBg = opts.includeBackground !== false;

    const bounds = diagram.bounds || { x: 0, y: 0, width: 800, height: 600 };
    const padX = 36;
    const padTop = includeHeader ? 72 : 30;
    const padBot = 36;
    const minW = Math.max(bounds.width + padX * 2, includeHeader ? 460 : 200);
    const totalH = bounds.height + padTop + padBot;
    const ox = padX - bounds.x;
    const oy = padTop - bounds.y;

    const nodes = Array.isArray(diagram.nodes) ? diagram.nodes : [];
    const compounds = nodes
      .filter(n => Array.isArray(n.children) && n.children.length > 0)
      .sort((a, b) => (a.level || 0) - (b.level || 0));
    const leaves = nodes.filter(n => !Array.isArray(n.children) || n.children.length === 0);
    const edges = Array.isArray(diagram.edges) ? diagram.edges : [];

    const out = [
      `<svg xmlns="http://www.w3.org/2000/svg" width="${Math.ceil(minW)}" height="${Math.ceil(totalH)}" viewBox="0 0 ${Math.ceil(minW)} ${Math.ceil(totalH)}" style="font-family: -apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Helvetica Neue', Arial, sans-serif;">`,
      `<defs>`,
      `<filter id="lc4-shadow" x="-8%" y="-8%" width="116%" height="122%"><feDropShadow dx="0" dy="2" stdDeviation="3" flood-color="#0F172A" flood-opacity="${theme === 'dark' ? '0.35' : '0.10'}"/></filter>`,
      `</defs>`,
    ];

    if (includeBg) {
      out.push(`<rect x="0" y="0" width="${Math.ceil(minW)}" height="${Math.ceil(totalH)}" fill="${palette.canvas}"/>`);
    }

    if (includeHeader) {
      out.push(`<text x="${padX}" y="30" font-size="18" font-weight="700" fill="${palette.titleText}">${esc(diagram.title || diagram.id)}</text>`);
      const subtitle = diagram.description || `LikeC4 view: ${diagram.id}`;
      out.push(`<text x="${padX}" y="49" font-size="11.5" fill="${palette.subtitleText}">${esc(subtitle.length > 140 ? subtitle.slice(0, 139) + '…' : subtitle)}</text>`);
      out.push(`<line x1="${padX}" y1="60" x2="${Math.ceil(minW) - padX}" y2="60" stroke="${palette.edgeLabelBorder}" stroke-width="1"/>`);
    }

    out.push(`<g transform="translate(${ox.toFixed(1)}, ${oy.toFixed(1)})">`);
    for (const c of compounds) out.push(renderCompoundNode(c, palette));
    for (let i = 0; i < edges.length; i++) out.push(renderEdge(edges[i], palette, i));
    for (const l of leaves) out.push(renderLeafNode(l, palette));
    out.push(`</g>`);
    out.push(`</svg>`);

    return {
      svg: out.join('\n'),
      width: Math.ceil(minW),
      height: Math.ceil(totalH),
    };
  }

  const api = { renderLikeC4DiagramToSVG };
  global.TopographLikeC4Renderer = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof globalThis !== 'undefined' ? globalThis : window);
