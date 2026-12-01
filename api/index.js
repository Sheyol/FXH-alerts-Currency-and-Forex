const WebSocket = require('ws');
const supabaseService = require('../supabase-service');
const firebaseService = require('../firebase-service');
const telegramBot = require('../telegram-bot');
const { matchesSecret, requireTelegramSecret } = require('../request-auth');

const DERIV_WS_URL = 'wss://api.derivws.com/trading/v1/options/ws/public';
const BINANCE_TICKER_URLS = [
  'https://data-api.binance.vision/api/v3/ticker/price',
  'https://api.binance.com/api/v3/ticker/price',
];

const DEFAULT_FOREX_TARGETS = new Set([
  'frxEURUSD',
  'frxGBPUSD',
  'frxUSDJPY',
  'frxGBPJPY',
  'frxXAUUSD',
  'frxXAGUSD',
  'OTC_NDX',
  'OTC_DJI',
  'OTC_SPC',
  'DX-Y.NYB',
  'NQ=F',
  'ES=F',
  'CL=F',
]);

const DEFAULT_CRYPTO_TARGETS = new Set([
  'BTCUSDT',
  'ETHUSDT',
  'SOLUSDT',
  'BNBUSDT',
  'XRPUSDT',
]);

function isForexWeekendClosed(now = new Date()) {
  const day = now.getUTCDay();
  const hour = now.getUTCHours();
  if (day === 6) return true;
  if (day === 5 && hour >= 21) return true;
  if (day === 0 && hour < 21) return true;
  return false;
}

function isFuturesOrDxySymbol(symbol) {
  const s = (symbol || '').toUpperCase();
  return s.endsWith('=F') || s === 'DX-Y.NYB';
}

function formatDisplayName(symbol) {
  const map = {
    frxXAUUSD: 'XAU/USD (Gold)',
    frxXAGUSD: 'XAG/USD (Silver)',
    'DX-Y.NYB': 'DXY (US Dollar Index)',
    OTC_NDX: 'NAS100 (US Tech 100)',
    OTC_DJI: 'US30 (Wall Street 30)',
    OTC_SPC: 'SPX500 (US 500)',
    OTC_GDAXI: 'GER40 (Germany 40)',
    OTC_FTSE: 'UK100 (FTSE 100)',
    OTC_N225: 'JPN225 (Nikkei 225)',
    'NQ=F': 'NQ (E-Mini Nasdaq 100 Futures)',
    'ES=F': 'ES (E-Mini S&P 500 Futures)',
    'YM=F': 'YM (Mini Dow Futures)',
    'RTY=F': 'RTY (Russell 2000 Futures)',
    'GC=F': 'GC (COMEX Gold Futures)',
    'SI=F': 'SI (COMEX Silver Futures)',
    'CL=F': 'CL (WTI Crude Oil Futures)',
    'BZ=F': 'BZ (Brent Crude Oil Futures)',
    'NG=F': 'NG (Natural Gas Futures)',
    'HG=F': 'HG (Copper Futures)',
    'ZB=F': 'ZB (30Y T-Bond Futures)',
    '6E=F': '6E (Euro FX Futures)',
  };
  if (map[symbol]) return map[symbol];
  if (symbol.startsWith('frx') && symbol.length === 9) {
    return `${symbol.slice(3, 6)}/${symbol.slice(6, 9)}`;
  }
  if (symbol.endsWith('USDT')) {
    return `${symbol.slice(0, -4)}/USDT`;
  }
  return symbol;
}

function categorizeSymbol(symbol) {
  if (symbol.endsWith('=F')) return 'Futures';
  if (symbol.startsWith('OTC_') || symbol === 'DX-Y.NYB') return 'Indices';
  if (symbol.includes('XAU') || symbol.includes('XAG') || symbol.includes('XPT') || symbol.includes('XPD')) {
    return 'Gold & Metals';
  }
  if (symbol.startsWith('frx')) return 'Forex Majors';
  return 'Crypto Majors';
}

const forexShardProxy = {
  isConnected: true,
  subscribedSymbols: new Set(DEFAULT_FOREX_TARGETS),
  isForexWeekendClosed: () => isForexWeekendClosed(),
  start: () => {},
};

const cryptoShardProxy = {
  isConnected: true,
  targetSymbols: new Set(DEFAULT_CRYPTO_TARGETS),
  start: () => {},
};

telegramBot.forexShard = forexShardProxy;
telegramBot.cryptoShard = cryptoShardProxy;
telegramBot.supabaseService = supabaseService;

let webhookRegisteredForHost = null;

async function ensureTelegramWebhook() {
  const host = process.env.VERCEL_PROJECT_PRODUCTION_URL;
  if (!host) return;
  const baseUrl = `https://${host}`;
  if (webhookRegisteredForHost === baseUrl) return;
  if (await telegramBot._registerWebhook(baseUrl)) webhookRegisteredForHost = baseUrl;
}

async function fetchBinancePrices(symbols) {
  const quotes = new Map();
  if (symbols.length === 0) return quotes;
  const wanted = new Set(symbols.map((s) => s.toUpperCase()));
  wanted.add('PAXGUSDT');

  for (const url of BINANCE_TICKER_URLS) {
    try {
      const res = await fetch(url, { signal: AbortSignal.timeout(5000) });
      if (!res.ok) continue;
      const list = await res.json();
      if (Array.isArray(list)) {
        for (const item of list) {
          const sym = (item.symbol || '').toUpperCase();
          if (wanted.has(sym)) {
            const p = parseFloat(item.price);
            if (!isNaN(p) && p > 0) quotes.set(sym, p);
          }
        }
        break;
      }
    } catch (_) {}
  }
  return quotes;
}

function fetchDerivLatestPrices(symbols, timeoutMs = 4500) {
  return new Promise((resolve) => {
    const quotes = new Map();
    if (symbols.length === 0) return resolve(quotes);

    let settled = false;
    const finish = (ws) => {
      if (settled) return;
      settled = true;
      try {
        ws.close();
      } catch (_) {}
      resolve(quotes);
    };

    try {
      const ws = new WebSocket(DERIV_WS_URL);
      const timer = setTimeout(() => finish(ws), timeoutMs);

      ws.on('open', () => {
        for (const sym of symbols) {
          ws.send(
            JSON.stringify({
              ticks_history: sym,
              adjust_start_time: 1,
              count: 1,
              end: 'latest',
              style: 'ticks',
            })
          );
        }
      });

      ws.on('message', (raw) => {
        try {
          const msg = JSON.parse(raw.toString());
          const sym = msg?.echo_req?.ticks_history;
          if (msg.msg_type === 'history' && sym) {
            const prices = msg?.history?.prices;
            if (Array.isArray(prices) && prices.length > 0) {
              const p = parseFloat(prices[prices.length - 1]);
              if (!isNaN(p) && p > 0) quotes.set(sym, p);
            } else {
              quotes.set(sym, NaN);
            }
          } else if (msg.error && sym) {
            quotes.set(sym, NaN);
          }

          if (quotes.size >= symbols.length) {
            clearTimeout(timer);
            finish(ws);
          }
        } catch (_) {}
      });

      ws.on('error', () => {
        clearTimeout(timer);
        finish(ws);
      });
    } catch (_) {
      resolve(quotes);
    }
  });
}

async function fetchFuturesAndDxyPrices(symbols) {
  const quotes = new Map();
  if (symbols.length === 0) return quotes;

  await Promise.all(
    symbols.map(async (sym) => {
      try {
        const res = await fetch(
          `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(sym)}?interval=1m&range=1d`,
          {
            headers: { 'User-Agent': 'Mozilla/5.0' },
            signal: AbortSignal.timeout(5000),
          }
        );
        if (!res.ok) return;
        const data = await res.json();
        const price = parseFloat(data?.chart?.result?.[0]?.meta?.regularMarketPrice);
        if (!isNaN(price) && price > 0) {
          quotes.set(sym, price);
        }
      } catch (_) {}
    })
  );
  return quotes;
}

async function runServerlessPriceSweep() {
  await supabaseService.syncActiveAlerts();
  const activeSymbols = Array.from(supabaseService.alertsBySymbol.keys());

  const futuresSymbols = activeSymbols.filter((s) => isFuturesOrDxySymbol(s));
  const derivSymbols = activeSymbols.filter(
    (s) => !isFuturesOrDxySymbol(s) && (s.startsWith('frx') || s.startsWith('OTC_'))
  );
  const cryptoSymbols = activeSymbols.filter(
    (s) => !isFuturesOrDxySymbol(s) && !s.startsWith('frx') && !s.startsWith('OTC_')
  );

  for (const s of [...derivSymbols, ...futuresSymbols]) forexShardProxy.subscribedSymbols.add(s);
  for (const s of cryptoSymbols) cryptoShardProxy.targetSymbols.add(s);

  const weekendClosed = isForexWeekendClosed();
  const needBinance =
    cryptoSymbols.length > 0 || (weekendClosed && derivSymbols.includes('frxXAUUSD'));

  const [binanceQuotes, derivQuotes, futuresQuotes] = await Promise.all([
    needBinance ? fetchBinancePrices(cryptoSymbols) : Promise.resolve(new Map()),
    !weekendClosed && derivSymbols.length > 0
      ? fetchDerivLatestPrices(derivSymbols)
      : Promise.resolve(new Map()),
    !weekendClosed && futuresSymbols.length > 0
      ? fetchFuturesAndDxyPrices(futuresSymbols)
      : Promise.resolve(new Map()),
  ]);

  let evaluatedCount = 0;

  for (const sym of cryptoSymbols) {
    const price = binanceQuotes.get(sym.toUpperCase());
    if (price && !isNaN(price)) {
      evaluatedCount++;
      supabaseService.checkTick(sym, price, {
        displayName: formatDisplayName(sym),
        category: categorizeSymbol(sym),
      });
    }
  }

  for (const sym of derivSymbols) {
    let price = derivQuotes.get(sym);
    if ((!price || isNaN(price)) && sym === 'frxXAUUSD') {
      price = binanceQuotes.get('PAXGUSDT');
    }
    if (price && !isNaN(price)) {
      evaluatedCount++;
      supabaseService.checkTick(sym, price, {
        displayName: formatDisplayName(sym),
        category: categorizeSymbol(sym),
      });
    }
  }

  for (const sym of futuresSymbols) {
    const price = futuresQuotes.get(sym);
    if (price && !isNaN(price)) {
      evaluatedCount++;
      supabaseService.checkTick(sym, price, {
        displayName: formatDisplayName(sym),
        category: categorizeSymbol(sym),
      });
    }
  }

  const pendingBeforeFlush = supabaseService.flushQueue.size;
  await supabaseService.flushNow();

  return {
    evaluatedSymbols: evaluatedCount,
    triggeredNow: pendingBeforeFlush,
    forexWeekendClosed: weekendClosed,
  };
}

const allowedOrigins = new Set([
  'https://fxhalerts.com',
  'https://www.fxhalerts.com',
  'https://fxh-alerts-currency-and-forex.vercel.app',
]);
const authorizeTelegram = requireTelegramSecret(telegramBot.webhookSecret);

module.exports = async (req, res) => {
  const origin = req.headers.origin;
  res.setHeader('Vary', 'Origin');
  if (allowedOrigins.has(origin)) res.setHeader('Access-Control-Allow-Origin', origin);

  try {
    const parsed = new URL(req.url || '/', 'https://fxhalerts.com');
    const path = parsed.pathname;
    if (req.method === 'OPTIONS' && ['/api/yahoo', '/api/test-push', '/symbols', '/health'].includes(path)) {
      if (!allowedOrigins.has(origin)) return res.status(403).end();
      res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
      return res.status(204).end();
    }

    if (req.method === 'GET' && path === '/api/yahoo') {
      const sym = (parsed.searchParams.get('symbol') || '').trim().toUpperCase();
      const rawInterval = (parsed.searchParams.get('interval') || '1m').trim();
      const rawRange = (parsed.searchParams.get('range') || '1d').trim();

      const allowedIntervals = new Set(['1m', '5m', '15m', '60m', '1d']);
      const allowedRanges = new Set(['1d', '5d', '1mo', '3mo', '6mo']);
      const isValidSymbol = /^[A-Z0-9]{1,5}=F$/.test(sym) || sym === 'DX-Y.NYB';

      if (!isValidSymbol) {
        return res.status(400).json({ error: 'Invalid symbol' });
      }
      const interval = allowedIntervals.has(rawInterval) ? rawInterval : '1m';
      const range = allowedRanges.has(rawRange) ? rawRange : '1d';

      const upstream = await fetch(
        `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(sym)}?interval=${interval}&range=${range}`,
        {
          headers: { 'User-Agent': 'Mozilla/5.0' },
          signal: AbortSignal.timeout(6000),
        }
      );
      if (!upstream.ok) return res.status(502).json({ error: 'Market data unavailable' });
      return res.status(200).json(await upstream.json());
    }

    if (req.method === 'POST' && path === '/api/test-push') {
      const token = (req.body && req.body.token ? String(req.body.token) : '').trim();
      if (!token || token === 'web_unregistered' || token === 'web_session' || token === 'mobile_fallback') {
        return res.status(400).json({ ok: false, error: 'Missing valid FCM push token' });
      }

      await new Promise((r) => setTimeout(r, 4000));
      const sent = await firebaseService.sendHighPriorityAlertPush({
        fcmToken: token,
        alert: {
          id: 'test-push',
          symbol: 'frxXAUUSD',
          target_price: '3700.00',
          alert_type: 'ABOVE',
          alert_note: 'iPhone Lock-Screen Push Verified!',
        },
        currentPrice: '3700.50',
        displayName: 'XAU/USD (Gold)',
        category: 'Gold & Metals',
      });
      return res.status(200).json({ ok: sent });
    }

    if (req.method === 'POST' && path === '/telegram-webhook') {
      return await authorizeTelegram(req, res, async () => {
        await telegramBot.processUpdate(req.body);
        return res.status(200).json({ ok: true });
      });
    }

    if (req.method === 'GET' && path === '/symbols') {
      return res.status(200).json({
        forex_and_metals: Array.from(forexShardProxy.subscribedSymbols),
        crypto: Array.from(cryptoShardProxy.targetSymbols),
      });
    }

    if (req.method === 'GET' && path === '/health') {
      await ensureTelegramWebhook();
      const sweep = await runServerlessPriceSweep();
      return res.status(200).json({
        status: 'ok',
        mode: 'vercel-serverless',
        ...sweep,
        ...supabaseService.getStats(),
        timestamp: new Date().toISOString(),
      });
    }

    if (req.method === 'POST' && path === '/api/sweep') {
      const secret = process.env.SWEEP_SECRET;
      if (!secret || !matchesSecret('Bearer ' + secret, req.headers.authorization)) {
        return res.status(401).json({ error: 'Unauthorized' });
      }
      await ensureTelegramWebhook();
      return res.status(200).json(await runServerlessPriceSweep());
    }

    return res.status(404).json({ error: 'Not found' });
  } catch (err) {
    console.error('[Vercel Watcher] Request failed:', err.name);
    return res.status(500).json({ error: 'Internal server error' });
  }
};
