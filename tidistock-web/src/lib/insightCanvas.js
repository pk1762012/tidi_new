/**
 * HTML5 Canvas Studio renderer for 1-Tap Shareable Kannada / English SEBI-Compliant
 * Insight Cards (1080x1350 Portrait or 1080x1080 Square).
 */

import { SEBI_IDENTITY } from '../data/previewData';
import { PUBLIC_WEB_URL } from './api';

function drawRoundedRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();
}

function wrapText(ctx, text, maxWidth) {
  const words = String(text || '').split(/\s+/);
  const lines = [];
  let current = '';

  for (const word of words) {
    const candidate = current ? `${current} ${word}` : word;
    if (ctx.measureText(candidate).width <= maxWidth) {
      current = candidate;
    } else {
      if (current) lines.push(current);
      current = word;
    }
  }
  if (current) lines.push(current);
  return lines;
}

/**
 * Draw a crisp deterministic QR-style finder & data matrix graphic seeded from the share URL.
 */
function drawDeterministicQrVisual(ctx, x, y, size, seedText) {
  const cells = 15;
  const pad = 10;
  const inner = size - pad * 2;
  const cell = inner / cells;

  drawRoundedRect(ctx, x, y, size, size, 16);
  ctx.fillStyle = '#FFFFFF';
  ctx.fill();

  let hash = 2166136261;
  for (let i = 0; i < seedText.length; i += 1) {
    hash ^= seedText.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }

  const drawFinder = (gx, gy) => {
    ctx.fillStyle = '#0B1221';
    ctx.fillRect(x + pad + gx * cell, y + pad + gy * cell, cell * 4, cell * 4);
    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(x + pad + (gx + 0.7) * cell, y + pad + (gy + 0.7) * cell, cell * 2.6, cell * 2.6);
    ctx.fillStyle = '#059669';
    ctx.fillRect(x + pad + (gx + 1.3) * cell, y + pad + (gy + 1.3) * cell, cell * 1.4, cell * 1.4);
  };

  drawFinder(0, 0);
  drawFinder(cells - 4, 0);
  drawFinder(0, cells - 4);

  ctx.fillStyle = '#0B1221';
  for (let r = 0; r < cells; r += 1) {
    for (let c = 0; c < cells; c += 1) {
      const inTL = r < 5 && c < 5;
      const inTR = r < 5 && c >= cells - 5;
      const inBL = r >= cells - 5 && c < 5;
      if (inTL || inTR || inBL) continue;
      hash ^= (r * 31 + c * 17) & 0xff;
      hash = Math.imul(hash, 16777619);
      if ((hash >>> 0) % 2 === 0) {
        ctx.fillRect(
          x + pad + c * cell + 0.6,
          y + pad + r * cell + 0.6,
          cell - 1.2,
          cell - 1.2,
        );
      }
    }
  }
}

export function buildInsightShareUrl({ card, lang, referralCode = 'TIDIWEB' }) {
  const params = new URLSearchParams({
    utm_source: 'whatsapp_insight_card',
    utm_medium: 'organic_share',
    utm_campaign: card?.utmCampaign || 'tidi_insight_card',
    utm_content: `${card?.id || 'card'}_${lang}`,
    ref: referralCode,
  });
  return `${PUBLIC_WEB_URL}/?${params.toString()}`;
}

export function renderInsightCardToCanvas(canvas, {
  card,
  lang = 'kn',
  aspect = 'portrait', // 'portrait' (1080x1350) | 'square' (1080x1080)
  referralCode = 'TIDIWEB',
}) {
  if (!canvas || !card) return '';
  const width = 1080;
  const height = aspect === 'square' ? 1080 : 1350;
  canvas.width = width;
  canvas.height = height;

  const ctx = canvas.getContext('2d');
  if (!ctx) return '';

  const shareUrl = buildInsightShareUrl({ card, lang, referralCode });
  const headline = typeof card.headline === 'string' ? card.headline : card.headline?.[lang] || card.headline?.en || '';
  const body = typeof card.body === 'string' ? card.body : card.body?.[lang] || card.body?.en || '';
  const category = typeof card.category === 'string' ? card.category : card.category?.[lang] || card.category?.en || 'TIDI Insight';
  const metric = typeof card.metricHighlight === 'string' ? card.metricHighlight : card.metricHighlight?.[lang] || card.metricHighlight?.en || '';

  // Background deep navy institutional gradient
  const grad = ctx.createLinearGradient(0, 0, width, height);
  grad.addColorStop(0, '#070D19');
  grad.addColorStop(0.55, '#0F1B33');
  grad.addColorStop(1, '#091426');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, width, height);

  // Subtle geometric accent lines
  ctx.strokeStyle = 'rgba(16, 185, 129, 0.14)';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.arc(width - 80, 140, 260, 0, Math.PI * 2);
  ctx.stroke();

  ctx.strokeStyle = 'rgba(245, 158, 11, 0.12)';
  ctx.beginPath();
  ctx.arc(100, height - 220, 210, 0, Math.PI * 2);
  ctx.stroke();

  // Top gold accent rule
  const topBar = ctx.createLinearGradient(64, 0, width - 64, 0);
  topBar.addColorStop(0, '#10B981');
  topBar.addColorStop(0.5, '#F59E0B');
  topBar.addColorStop(1, '#10B981');
  ctx.fillStyle = topBar;
  ctx.fillRect(64, 54, width - 128, 6);

  // Header brand block
  ctx.fillStyle = '#FFFFFF';
  ctx.font = '800 40px "Plus Jakarta Sans", "Noto Sans Kannada", sans-serif';
  ctx.fillText('TIDI WEALTH', 64, 124);

  ctx.fillStyle = '#94A3B8';
  ctx.font = '500 22px "Plus Jakarta Sans", "Noto Sans Kannada", sans-serif';
  ctx.fillText(`Manoj Kumar · SEBI RA (${SEBI_IDENTITY.sebiRegNo})`, 64, 158);

  // Category pill on right
  ctx.font = '700 22px "Plus Jakarta Sans", "Noto Sans Kannada", sans-serif';
  const catText = category.toUpperCase();
  const catWidth = Math.min(340, ctx.measureText(catText).width + 44);
  drawRoundedRect(ctx, width - 64 - catWidth, 92, catWidth, 48, 24);
  ctx.fillStyle = 'rgba(16, 185, 129, 0.18)';
  ctx.fill();
  ctx.strokeStyle = 'rgba(16, 185, 129, 0.55)';
  ctx.lineWidth = 2;
  ctx.stroke();
  ctx.fillStyle = '#6EE7B7';
  ctx.fillText(catText, width - 64 - catWidth + 22, 124);

  // Main editorial content card
  const cardY = 200;
  const cardH = aspect === 'square' ? 545 : 770;
  drawRoundedRect(ctx, 64, cardY, width - 128, cardH, 32);
  ctx.fillStyle = 'rgba(255, 255, 255, 0.05)';
  ctx.fill();
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.12)';
  ctx.lineWidth = 2;
  ctx.stroke();

  // Metric highlight badge inside card
  let cursorY = cardY + 68;
  if (metric) {
    ctx.font = '700 24px "Plus Jakarta Sans", "Noto Sans Kannada", sans-serif';
    const mw = Math.min(width - 220, ctx.measureText(metric).width + 44);
    drawRoundedRect(ctx, 112, cursorY - 34, mw, 50, 14);
    ctx.fillStyle = 'rgba(245, 158, 11, 0.18)';
    ctx.fill();
    ctx.fillStyle = '#FCD34D';
    ctx.fillText(metric, 134, cursorY);
    cursorY += 68;
  }

  // Headline
  const headlineFontSize = lang === 'kn' ? (aspect === 'square' ? 42 : 48) : (aspect === 'square' ? 46 : 54);
  ctx.font = `800 ${headlineFontSize}px "Noto Sans Kannada", "Plus Jakarta Sans", sans-serif`;
  ctx.fillStyle = '#FFFFFF';
  const headlineLines = wrapText(ctx, headline, width - 224);
  const headlineLeading = headlineFontSize * 1.32;
  for (const line of headlineLines.slice(0, 4)) {
    ctx.fillText(line, 112, cursorY);
    cursorY += headlineLeading;
  }

  // Divider line
  cursorY += 16;
  ctx.fillStyle = 'rgba(16, 185, 129, 0.55)';
  ctx.fillRect(112, cursorY, 120, 5);
  cursorY += 54;

  // Body
  const bodyFontSize = lang === 'kn' ? 28 : 30;
  ctx.font = `400 ${bodyFontSize}px "Noto Sans Kannada", "Plus Jakarta Sans", sans-serif`;
  ctx.fillStyle = '#CBD5E1';
  const bodyLines = wrapText(ctx, body, width - 224);
  const bodyLeading = bodyFontSize * 1.5;
  const maxBodyLines = aspect === 'square' ? 5 : 7;
  for (const line of bodyLines.slice(0, maxBodyLines)) {
    ctx.fillText(line, 112, cursorY);
    cursorY += bodyLeading;
  }

  // Bottom attribution + QR strip
  const qrBlockY = cardY + cardH + 34;
  drawRoundedRect(ctx, 64, qrBlockY, width - 128, 168, 24);
  ctx.fillStyle = 'rgba(15, 23, 42, 0.9)';
  ctx.fill();
  ctx.strokeStyle = 'rgba(148, 163, 184, 0.22)';
  ctx.lineWidth = 1.5;
  ctx.stroke();

  drawDeterministicQrVisual(ctx, 88, qrBlockY + 18, 132, shareUrl);

  ctx.fillStyle = '#F8FAFC';
  ctx.font = '700 26px "Noto Sans Kannada", "Plus Jakarta Sans", sans-serif';
  ctx.fillText(
    lang === 'kn' ? 'ದೈನಂದಿನ ಮಾರ್ನಿಂಗ್ ಪಲ್ಸ್ & ಸ್ಟಾಕ್ ಸ್ಕ್ಯಾನ್‌ಗಾಗಿ ಸ್ಕ್ಯಾನ್ ಮಾಡಿ' : 'Scan for Daily Morning Pulse & Fundamental Scans',
    248,
    qrBlockY + 62,
  );

  ctx.fillStyle = '#34D399';
  ctx.font = '600 22px "JetBrains Mono", monospace';
  const shortUrl = `${PUBLIC_WEB_URL.replace(/^https?:\/\//, '')}/?ref=${referralCode}`;
  ctx.fillText(shortUrl, 248, qrBlockY + 104);

  ctx.fillStyle = '#94A3B8';
  ctx.font = '500 20px "Plus Jakarta Sans", sans-serif';
  ctx.fillText(`Date: ${card.date || 'Today'} · Educational Insight · Code: YTKANNADA`, 248, qrBlockY + 140);

  // Mandatory SEBI RA Disclaimer footer
  const footerY = qrBlockY + 206;
  ctx.fillStyle = '#64748B';
  ctx.font = '500 18px "Plus Jakarta Sans", sans-serif';
  const disc1 = `SEBI Registered Research Analyst (${SEBI_IDENTITY.sebiRegNo}) · Educational purpose only, not an automatic Buy/Sell call.`;
  const disc2 = 'Investments in securities market are subject to market risks. Read all related documents carefully before investing.';
  ctx.fillText(disc1, 64, footerY);
  ctx.fillText(disc2, 64, footerY + 26);

  return shareUrl;
}
