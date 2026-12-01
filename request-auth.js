const { timingSafeEqual } = require('node:crypto');

function matchesSecret(expected, provided) {
  if (!expected || typeof provided !== 'string') return false;
  const left = Buffer.from(expected);
  const right = Buffer.from(provided);
  return left.length === right.length && timingSafeEqual(left, right);
}

function requireTelegramSecret(secret) {
  return (req, res, next) => {
    if (!matchesSecret(secret, req.headers['x-telegram-bot-api-secret-token'])) {
      return res.status(401).json({ error: 'Unauthorized' });
    }
    return next();
  };
}

module.exports = { matchesSecret, requireTelegramSecret };
