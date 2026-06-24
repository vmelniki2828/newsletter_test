require('dotenv').config();
const { Telegraf } = require('telegraf');
const express = require('express'); // Добавляем express
const db = require('./db');

const bot = new Telegraf('8789604952:AAG6Yz3OadSwkhX9n600IWQlsRu9_jnM390');
const app = express();
const PORT = 3001;

app.use(express.json()); // Чтобы сервер понимал JSON в запросах

// --- Логика бота ---
bot.start(async (ctx) => {
  const { id, username, first_name } = ctx.from;
  await db.query(
    'INSERT INTO users (telegram_id, username) VALUES ($1, $2) ON CONFLICT (telegram_id) DO NOTHING',
    [id, username || first_name]
  );
  ctx.reply('Привет! Ты в базе данных рассылки.');
});

// --- API для рассылки ---
app.post('/api/broadcast', async (req, res) => {
  const { messageText } = req.body;

  if (!messageText) {
    return res.status(400).send({ error: 'Нет текста сообщения' });
  }

  // Берем всех пользователей из базы
  const { rows } = await db.query('SELECT telegram_id FROM users WHERE is_active = TRUE');

  // Отправляем каждому
  for (const user of rows) {
    try {
      await bot.telegram.sendMessage(user.telegram_id, messageText);
    } catch (err) {
      if (err.code === 403) {
        await db.query('UPDATE users SET is_active = FALSE WHERE telegram_id = $1', [user.telegram_id]);
      }
    }
  }

  res.send({ status: 'Рассылка выполнена' });
});

// Запуск бота и сервера
bot.launch().then(() => console.log('Бот запущен!'));
app.listen(PORT, () => console.log(`API сервер запущен на http://localhost:${PORT}`));