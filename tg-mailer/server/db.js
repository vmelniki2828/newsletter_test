// db.js
const { Pool } = require('pg');

const pool = new Pool({
  user: 'admin',
  host: 'localhost',
  database: 'telegram_bot',
  password: 'mysecretpassword', // Пароль из docker-compose.yml
  port: 5432,
});

module.exports = {
  query: (text, params) => pool.query(text, params),
};