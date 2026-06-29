#!/bin/bash
set -e

mkdir -p server/middleware server/models server/routes server/services
mkdir -p src/api src/context src/components/Layout src/pages

cat > docker-compose.yml << 'EOF'
version: '3.8'
services:
  mongodb:
    image: mongo:7
    restart: always
    ports:
      - "27017:27017"
    volumes:
      - mongo_data:/data/db
    environment:
      MONGO_INITDB_DATABASE: sms_broadcast

volumes:
  mongo_data:
EOF

cat > server/.env.example << 'EOF'
MONGODB_URI=mongodb://localhost:27017/sms_broadcast
JWT_SECRET=your_super_secret_jwt_key_here
PORT=5000

# Twilio — получи на twilio.com/console
TWILIO_ACCOUNT_SID=your_account_sid
TWILIO_AUTH_TOKEN=your_auth_token
TWILIO_PHONE_NUMBER=+1234567890
EOF

printf 'node_modules/\n.env\n' > server/.gitignore

cat > server/package.json << 'EOF'
{
  "name": "server",
  "version": "1.0.0",
  "main": "index.js",
  "scripts": {
    "start": "node index.js",
    "dev": "node --watch index.js"
  },
  "dependencies": {
    "bcryptjs": "^3.0.3",
    "cors": "^2.8.6",
    "dotenv": "^17.4.2",
    "express": "^5.2.1",
    "jsonwebtoken": "^9.0.3",
    "mongoose": "^9.7.3",
    "twilio": "^6.0.2"
  }
}
EOF

cat > server/index.js << 'EOF'
require('dotenv').config();
const express = require('express');
const mongoose = require('mongoose');
const cors = require('cors');

const app = express();
app.use(cors());
app.use(express.json());

app.use('/api/auth', require('./routes/auth'));
app.use('/api/contacts', require('./routes/contacts'));
app.use('/api/campaigns', require('./routes/campaigns'));

app.get('/api/health', (_, res) => res.json({ status: 'ok' }));

const PORT = process.env.PORT || 5000;
const MONGO_URI = process.env.MONGODB_URI || 'mongodb://localhost:27017/sms_broadcast';

mongoose.connect(MONGO_URI)
  .then(() => {
    console.log('MongoDB connected');
    app.listen(PORT, () => console.log(`Server running on port ${PORT}`));
  })
  .catch(err => {
    console.error('MongoDB connection error:', err.message);
    process.exit(1);
  });
EOF

cat > server/middleware/auth.js << 'EOF'
const jwt = require('jsonwebtoken');

module.exports = (req, res, next) => {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    return res.status(401).json({ message: 'Нет токена авторизации' });
  }
  try {
    const token = header.split(' ')[1];
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    req.userId = decoded.id;
    next();
  } catch {
    res.status(401).json({ message: 'Токен недействителен' });
  }
};
EOF

cat > server/models/User.js << 'EOF'
const mongoose = require('mongoose');
const bcrypt = require('bcryptjs');

const userSchema = new mongoose.Schema({
  name: { type: String, required: true, trim: true },
  email: { type: String, required: true, unique: true, lowercase: true },
  password: { type: String, required: true, minlength: 6 },
}, { timestamps: true });

userSchema.pre('save', async function (next) {
  if (!this.isModified('password')) return next();
  this.password = await bcrypt.hash(this.password, 10);
  next();
});

userSchema.methods.comparePassword = function (plain) {
  return bcrypt.compare(plain, this.password);
};

module.exports = mongoose.model('User', userSchema);
EOF

cat > server/models/Contact.js << 'EOF'
const mongoose = require('mongoose');

const contactSchema = new mongoose.Schema({
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  name: { type: String, required: true, trim: true },
  phone: { type: String, required: true, trim: true },
  group: { type: String, default: 'Без группы' },
}, { timestamps: true });

module.exports = mongoose.model('Contact', contactSchema);
EOF

cat > server/models/Campaign.js << 'EOF'
const mongoose = require('mongoose');

const recipientSchema = new mongoose.Schema({
  contactId: { type: mongoose.Schema.Types.ObjectId, ref: 'Contact' },
  name: String,
  phone: String,
  status: { type: String, enum: ['pending', 'sent', 'failed'], default: 'pending' },
  sentAt: Date,
}, { _id: false });

const campaignSchema = new mongoose.Schema({
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  title: { type: String, required: true },
  message: { type: String, required: true },
  recipients: [recipientSchema],
  status: { type: String, enum: ['draft', 'sending', 'done'], default: 'draft' },
  sentAt: Date,
}, { timestamps: true });

module.exports = mongoose.model('Campaign', campaignSchema);
EOF

cat > server/routes/auth.js << 'EOF'
const router = require('express').Router();
const jwt = require('jsonwebtoken');
const User = require('../models/User');
const authMiddleware = require('../middleware/auth');

const signToken = id => jwt.sign({ id }, process.env.JWT_SECRET, { expiresIn: '7d' });

router.post('/register', async (req, res) => {
  try {
    const { name, email, password } = req.body;
    if (!name || !email || !password) return res.status(400).json({ message: 'Все поля обязательны' });
    const exists = await User.findOne({ email });
    if (exists) return res.status(409).json({ message: 'Email уже используется' });
    const user = await User.create({ name, email, password });
    res.status(201).json({ token: signToken(user._id), user: { id: user._id, name: user.name, email: user.email } });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/login', async (req, res) => {
  try {
    const { email, password } = req.body;
    const user = await User.findOne({ email });
    if (!user || !(await user.comparePassword(password))) {
      return res.status(401).json({ message: 'Неверный email или пароль' });
    }
    res.json({ token: signToken(user._id), user: { id: user._id, name: user.name, email: user.email } });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.get('/me', authMiddleware, async (req, res) => {
  try {
    const user = await User.findById(req.userId).select('-password');
    res.json(user);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

module.exports = router;
EOF

cat > server/routes/contacts.js << 'EOF'
const router = require('express').Router();
const Contact = require('../models/Contact');
const auth = require('../middleware/auth');

router.use(auth);

router.get('/', async (req, res) => {
  try {
    const contacts = await Contact.find({ owner: req.userId }).sort({ createdAt: -1 });
    res.json(contacts);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/', async (req, res) => {
  try {
    const { name, phone, group } = req.body;
    if (!name || !phone) return res.status(400).json({ message: 'Имя и телефон обязательны' });
    const contact = await Contact.create({ owner: req.userId, name, phone, group });
    res.status(201).json(contact);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.put('/:id', async (req, res) => {
  try {
    const contact = await Contact.findOneAndUpdate(
      { _id: req.params.id, owner: req.userId }, req.body, { new: true }
    );
    if (!contact) return res.status(404).json({ message: 'Контакт не найден' });
    res.json(contact);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.delete('/:id', async (req, res) => {
  try {
    const contact = await Contact.findOneAndDelete({ _id: req.params.id, owner: req.userId });
    if (!contact) return res.status(404).json({ message: 'Контакт не найден' });
    res.json({ message: 'Удалено' });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

module.exports = router;
EOF

cat > server/routes/campaigns.js << 'EOF'
const router = require('express').Router();
const Campaign = require('../models/Campaign');
const Contact = require('../models/Contact');
const auth = require('../middleware/auth');
const { sendSms } = require('../services/smsService');

router.use(auth);

router.get('/', async (req, res) => {
  try {
    const campaigns = await Campaign.find({ owner: req.userId }).sort({ createdAt: -1 });
    res.json(campaigns);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/', async (req, res) => {
  try {
    const { title, message, contactIds } = req.body;
    if (!title || !message || !contactIds?.length) {
      return res.status(400).json({ message: 'Название, сообщение и контакты обязательны' });
    }
    const contacts = await Contact.find({ _id: { $in: contactIds }, owner: req.userId });
    const recipients = contacts.map(c => ({ contactId: c._id, name: c.name, phone: c.phone }));
    const campaign = await Campaign.create({ owner: req.userId, title, message, recipients });
    res.status(201).json(campaign);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/:id/send', async (req, res) => {
  try {
    const campaign = await Campaign.findOne({ _id: req.params.id, owner: req.userId });
    if (!campaign) return res.status(404).json({ message: 'Рассылка не найдена' });
    if (campaign.status === 'done') return res.status(400).json({ message: 'Рассылка уже отправлена' });
    campaign.status = 'sending';
    await campaign.save();
    await Promise.allSettled(
      campaign.recipients.map(async (r, i) => {
        try {
          await sendSms(r.phone, campaign.message);
          campaign.recipients[i].status = 'sent';
          campaign.recipients[i].sentAt = new Date();
        } catch { campaign.recipients[i].status = 'failed'; }
      })
    );
    campaign.status = 'done';
    campaign.sentAt = new Date();
    campaign.markModified('recipients');
    await campaign.save();
    res.json(campaign);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.delete('/:id', async (req, res) => {
  try {
    const campaign = await Campaign.findOneAndDelete({ _id: req.params.id, owner: req.userId });
    if (!campaign) return res.status(404).json({ message: 'Рассылка не найдена' });
    res.json({ message: 'Удалено' });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

module.exports = router;
EOF

cat > server/services/smsService.js << 'EOF'
const twilio = require('twilio');

const USE_MOCK = !process.env.TWILIO_ACCOUNT_SID || process.env.TWILIO_ACCOUNT_SID === 'your_account_sid';

const sendSms = async (phone, message) => {
  if (USE_MOCK) {
    await new Promise(r => setTimeout(r, 200));
    if (Math.random() < 0.1) throw new Error('SMS delivery failed (mock)');
    console.log(`[SMS MOCK] To: ${phone} | "${message.substring(0, 50)}"`);
    return { sid: `MOCK_${Date.now()}`, status: 'sent' };
  }
  const client = twilio(process.env.TWILIO_ACCOUNT_SID, process.env.TWILIO_AUTH_TOKEN);
  const result = await client.messages.create({
    body: message, from: process.env.TWILIO_PHONE_NUMBER, to: phone,
  });
  console.log(`[SMS TWILIO] To: ${phone} | SID: ${result.sid} | Status: ${result.status}`);
  return { sid: result.sid, status: result.status };
};

module.exports = { sendSms };
EOF

cat > src/api/axios.js << 'EOF'
import axios from 'axios';

const api = axios.create({ baseURL: 'http://localhost:5000/api' });

api.interceptors.request.use(config => {
  const token = localStorage.getItem('token');
  if (token) config.headers.Authorization = `Bearer ${token}`;
  return config;
});

api.interceptors.response.use(
  res => res,
  err => {
    if (err.response?.status === 401) {
      localStorage.removeItem('token');
      window.location.href = '/login';
    }
    return Promise.reject(err);
  }
);

export default api;
EOF

cat > src/context/AuthContext.jsx << 'EOF'
import { createContext, useContext, useState, useEffect } from 'react';
import api from '../api/axios';

const AuthContext = createContext(null);

export const AuthProvider = ({ children }) => {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const token = localStorage.getItem('token');
    if (!token) { setLoading(false); return; }
    api.get('/auth/me')
      .then(res => setUser(res.data))
      .catch(() => localStorage.removeItem('token'))
      .finally(() => setLoading(false));
  }, []);

  const login = async (email, password) => {
    const { data } = await api.post('/auth/login', { email, password });
    localStorage.setItem('token', data.token);
    setUser(data.user);
  };

  const register = async (name, email, password) => {
    const { data } = await api.post('/auth/register', { name, email, password });
    localStorage.setItem('token', data.token);
    setUser(data.user);
  };

  const logout = () => { localStorage.removeItem('token'); setUser(null); };

  return (
    <AuthContext.Provider value={{ user, loading, login, register, logout }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => useContext(AuthContext);
EOF

cat > src/index.js << 'EOF'
import React from 'react';
import ReactDOM from 'react-dom/client';
import { App } from 'components/App';
import './index.css';

ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
EOF

cat > src/index.css << 'EOF'
@import-normalize;

*, *::before, *::after { box-sizing: border-box; }

body {
  margin: 0;
  font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Oxygen, Ubuntu, sans-serif;
  -webkit-font-smoothing: antialiased;
  background: #f4f5f9;
}

a { color: inherit; }
h1, h2, h3, p { margin: 0; }
::-webkit-scrollbar { width: 6px; }
::-webkit-scrollbar-track { background: #f0f0f5; }
::-webkit-scrollbar-thumb { background: #d0d0e0; border-radius: 3px; }
EOF

cat > src/components/App.jsx << 'EOF'
import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { Toaster } from 'react-hot-toast';
import { AuthProvider, useAuth } from '../context/AuthContext';
import { MainLayout } from './Layout/MainLayout';
import { LoginPage } from '../pages/LoginPage';
import { RegisterPage } from '../pages/RegisterPage';
import { CampaignsPage } from '../pages/CampaignsPage';
import { ContactsPage } from '../pages/ContactsPage';
import { NewCampaignPage } from '../pages/NewCampaignPage';

const PrivateRoute = ({ children }) => {
  const { user, loading } = useAuth();
  if (loading) return <div style={{ display:'flex',alignItems:'center',justifyContent:'center',height:'100vh',fontSize:18,color:'#888' }}>Загрузка...</div>;
  return user ? children : <Navigate to="/login" replace />;
};

const PublicRoute = ({ children }) => {
  const { user, loading } = useAuth();
  if (loading) return null;
  return user ? <Navigate to="/" replace /> : children;
};

export const App = () => (
  <BrowserRouter>
    <AuthProvider>
      <Toaster position="top-right" toastOptions={{ duration: 3000 }} />
      <Routes>
        <Route path="/login" element={<PublicRoute><LoginPage /></PublicRoute>} />
        <Route path="/register" element={<PublicRoute><RegisterPage /></PublicRoute>} />
        <Route element={<PrivateRoute><MainLayout /></PrivateRoute>}>
          <Route path="/" element={<CampaignsPage />} />
          <Route path="/contacts" element={<ContactsPage />} />
          <Route path="/campaigns/new" element={<NewCampaignPage />} />
        </Route>
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </AuthProvider>
  </BrowserRouter>
);
EOF

cat > src/components/Layout/MainLayout.jsx << 'EOF'
import { Outlet } from 'react-router-dom';
import { Sidebar } from './Sidebar';
import styles from './MainLayout.module.css';

export const MainLayout = () => (
  <div className={styles.layout}>
    <Sidebar />
    <main className={styles.main}><Outlet /></main>
  </div>
);
EOF

cat > src/components/Layout/MainLayout.module.css << 'EOF'
.layout { display: flex; min-height: 100vh; background: #f4f5f9; }
.main { flex: 1; margin-left: 240px; padding: 32px; min-height: 100vh; }
EOF

cat > src/components/Layout/Sidebar.jsx << 'EOF'
import { NavLink } from 'react-router-dom';
import { useAuth } from '../../context/AuthContext';
import styles from './Sidebar.module.css';
import { FiUsers, FiSend, FiList, FiLogOut } from 'react-icons/fi';

export const Sidebar = () => {
  const { user, logout } = useAuth();
  return (
    <aside className={styles.sidebar}>
      <div className={styles.brand}>
        <span className={styles.brandIcon}>📱</span>
        <span className={styles.brandName}>SMS Broadcast</span>
      </div>
      <nav className={styles.nav}>
        <NavLink to="/" end className={({ isActive }) => `${styles.link} ${isActive ? styles.active : ''}`}>
          <FiList /> <span>Рассылки</span>
        </NavLink>
        <NavLink to="/contacts" className={({ isActive }) => `${styles.link} ${isActive ? styles.active : ''}`}>
          <FiUsers /> <span>Контакты</span>
        </NavLink>
        <NavLink to="/campaigns/new" className={({ isActive }) => `${styles.link} ${isActive ? styles.active : ''}`}>
          <FiSend /> <span>Новая рассылка</span>
        </NavLink>
      </nav>
      <div className={styles.userBlock}>
        <div className={styles.avatar}>{user?.name?.[0]?.toUpperCase()}</div>
        <div className={styles.userInfo}>
          <p className={styles.userName}>{user?.name}</p>
          <p className={styles.userEmail}>{user?.email}</p>
        </div>
        <button onClick={logout} className={styles.logout} title="Выйти"><FiLogOut /></button>
      </div>
    </aside>
  );
};
EOF

cat > src/components/Layout/Sidebar.module.css << 'EOF'
.sidebar { width:240px;min-height:100vh;background:#1a1a2e;display:flex;flex-direction:column;padding:0;position:fixed;left:0;top:0;bottom:0; }
.brand { display:flex;align-items:center;gap:10px;padding:24px 20px;border-bottom:1px solid rgba(255,255,255,0.08); }
.brandIcon { font-size:24px; }
.brandName { font-size:16px;font-weight:700;color:#fff; }
.nav { flex:1;padding:16px 12px;display:flex;flex-direction:column;gap:4px; }
.link { display:flex;align-items:center;gap:10px;padding:11px 14px;border-radius:10px;color:rgba(255,255,255,0.6);text-decoration:none;font-size:14px;font-weight:500;transition:all 0.2s; }
.link:hover { background:rgba(255,255,255,0.08);color:#fff; }
.link.active { background:linear-gradient(135deg,#667eea,#764ba2);color:#fff; }
.link svg { font-size:18px;flex-shrink:0; }
.userBlock { display:flex;align-items:center;gap:10px;padding:16px;border-top:1px solid rgba(255,255,255,0.08); }
.avatar { width:36px;height:36px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:14px;flex-shrink:0; }
.userInfo { flex:1;min-width:0; }
.userName { font-size:13px;font-weight:600;color:#fff;margin:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis; }
.userEmail { font-size:11px;color:rgba(255,255,255,0.4);margin:2px 0 0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis; }
.logout { background:none;border:none;cursor:pointer;color:rgba(255,255,255,0.4);font-size:18px;padding:4px;border-radius:6px;transition:color 0.2s; }
.logout:hover { color:#fff; }
EOF

cat > src/pages/AuthPage.module.css << 'EOF'
.wrapper { min-height:100vh;display:flex;align-items:center;justify-content:center;background:linear-gradient(135deg,#667eea 0%,#764ba2 100%);padding:20px; }
.card { background:#fff;border-radius:16px;padding:40px;width:100%;max-width:420px;box-shadow:0 20px 60px rgba(0,0,0,0.15); }
.logo { display:flex;align-items:center;gap:10px;margin-bottom:24px;justify-content:center; }
.logoIcon { font-size:32px; }
.logoText { font-size:22px;font-weight:700;color:#667eea;margin:0; }
.title { font-size:20px;font-weight:600;color:#1a1a2e;margin:0 0 24px;text-align:center; }
.form { display:flex;flex-direction:column;gap:16px; }
.field { display:flex;flex-direction:column;gap:6px; }
.field label { font-size:14px;font-weight:500;color:#555; }
.field input { padding:12px 14px;border:2px solid #e8e8f0;border-radius:10px;font-size:15px;outline:none;transition:border-color 0.2s; }
.field input:focus { border-color:#667eea; }
.btn { margin-top:8px;padding:13px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:10px;font-size:16px;font-weight:600;cursor:pointer;transition:opacity 0.2s; }
.btn:disabled { opacity:0.7;cursor:not-allowed; }
.btn:hover:not(:disabled) { opacity:0.9; }
.link { text-align:center;margin-top:20px;font-size:14px;color:#666; }
.link a { color:#667eea;font-weight:500;text-decoration:none; }
.link a:hover { text-decoration:underline; }
EOF

cat > src/pages/LoginPage.jsx << 'EOF'
import { useState } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { useAuth } from '../context/AuthContext';
import toast from 'react-hot-toast';
import styles from './AuthPage.module.css';

export const LoginPage = () => {
  const { login } = useAuth();
  const navigate = useNavigate();
  const [form, setForm] = useState({ email: '', password: '' });
  const [loading, setLoading] = useState(false);
  const handleChange = e => setForm(p => ({ ...p, [e.target.name]: e.target.value }));
  const handleSubmit = async e => {
    e.preventDefault(); setLoading(true);
    try { await login(form.email, form.password); navigate('/'); }
    catch (err) { toast.error(err.response?.data?.message || 'Ошибка входа'); }
    finally { setLoading(false); }
  };
  return (
    <div className={styles.wrapper}><div className={styles.card}>
      <div className={styles.logo}><span className={styles.logoIcon}>📱</span><h1 className={styles.logoText}>SMS Broadcast</h1></div>
      <h2 className={styles.title}>Войти в аккаунт</h2>
      <form onSubmit={handleSubmit} className={styles.form}>
        <div className={styles.field}><label>Email</label><input name="email" type="email" value={form.email} onChange={handleChange} required placeholder="your@email.com" /></div>
        <div className={styles.field}><label>Пароль</label><input name="password" type="password" value={form.password} onChange={handleChange} required placeholder="••••••••" /></div>
        <button type="submit" className={styles.btn} disabled={loading}>{loading ? 'Вход...' : 'Войти'}</button>
      </form>
      <p className={styles.link}>Нет аккаунта? <Link to="/register">Зарегистрироваться</Link></p>
    </div></div>
  );
};
EOF

cat > src/pages/RegisterPage.jsx << 'EOF'
import { useState } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { useAuth } from '../context/AuthContext';
import toast from 'react-hot-toast';
import styles from './AuthPage.module.css';

export const RegisterPage = () => {
  const { register } = useAuth();
  const navigate = useNavigate();
  const [form, setForm] = useState({ name: '', email: '', password: '' });
  const [loading, setLoading] = useState(false);
  const handleChange = e => setForm(p => ({ ...p, [e.target.name]: e.target.value }));
  const handleSubmit = async e => {
    e.preventDefault(); setLoading(true);
    try { await register(form.name, form.email, form.password); navigate('/'); }
    catch (err) { toast.error(err.response?.data?.message || 'Ошибка регистрации'); }
    finally { setLoading(false); }
  };
  return (
    <div className={styles.wrapper}><div className={styles.card}>
      <div className={styles.logo}><span className={styles.logoIcon}>📱</span><h1 className={styles.logoText}>SMS Broadcast</h1></div>
      <h2 className={styles.title}>Создать аккаунт</h2>
      <form onSubmit={handleSubmit} className={styles.form}>
        <div className={styles.field}><label>Имя</label><input name="name" value={form.name} onChange={handleChange} required placeholder="Ваше имя" /></div>
        <div className={styles.field}><label>Email</label><input name="email" type="email" value={form.email} onChange={handleChange} required placeholder="your@email.com" /></div>
        <div className={styles.field}><label>Пароль</label><input name="password" type="password" value={form.password} onChange={handleChange} required minLength={6} placeholder="Минимум 6 символов" /></div>
        <button type="submit" className={styles.btn} disabled={loading}>{loading ? 'Создание...' : 'Зарегистрироваться'}</button>
      </form>
      <p className={styles.link}>Уже есть аккаунт? <Link to="/login">Войти</Link></p>
    </div></div>
  );
};
EOF

echo "✅ Все файлы созданы!"

cat > src/pages/CampaignsPage.jsx << 'EOF'
import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import api from '../api/axios';
import toast from 'react-hot-toast';
import styles from './CampaignsPage.module.css';
import { FiPlus, FiSend, FiTrash2, FiClock, FiCheckCircle, FiLoader } from 'react-icons/fi';

const statusLabel = { draft: 'Черновик', sending: 'Отправка...', done: 'Отправлено' };
const statusIcon = { draft: <FiClock />, sending: <FiLoader />, done: <FiCheckCircle /> };
const statusClass = { draft: 'draft', sending: 'sending', done: 'done' };

export const CampaignsPage = () => {
  const [campaigns, setCampaigns] = useState([]);
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(null);
  const navigate = useNavigate();

  const load = async () => {
    try { const { data } = await api.get('/campaigns'); setCampaigns(data); }
    catch { toast.error('Не удалось загрузить рассылки'); }
    finally { setLoading(false); }
  };
  useEffect(() => { load(); }, []);

  const handleSend = async (id) => {
    if (!window.confirm('Начать рассылку?')) return;
    setSending(id);
    try {
      const { data } = await api.post(`/campaigns/${id}/send`);
      setCampaigns(p => p.map(c => c._id === id ? data : c));
      const sent = data.recipients.filter(r => r.status === 'sent').length;
      const failed = data.recipients.filter(r => r.status === 'failed').length;
      toast.success(`Отправлено: ${sent}, Ошибок: ${failed}`);
    } catch (err) { toast.error(err.response?.data?.message || 'Ошибка отправки'); }
    finally { setSending(null); }
  };

  const handleDelete = async id => {
    if (!window.confirm('Удалить рассылку?')) return;
    try { await api.delete(`/campaigns/${id}`); setCampaigns(p => p.filter(c => c._id !== id)); toast.success('Удалено'); }
    catch { toast.error('Ошибка удаления'); }
  };

  const stats = {
    total: campaigns.length,
    done: campaigns.filter(c => c.status === 'done').length,
    sent: campaigns.reduce((s, c) => s + c.recipients.filter(r => r.status === 'sent').length, 0),
  };

  return (
    <div>
      <div className={styles.header}>
        <div><h1 className={styles.title}>Рассылки</h1><p className={styles.subtitle}>Управление SMS-кампаниями</p></div>
        <button className={styles.addBtn} onClick={() => navigate('/campaigns/new')}><FiPlus /> Новая рассылка</button>
      </div>
      <div className={styles.statsRow}>
        <div className={styles.statCard}><p className={styles.statNum}>{stats.total}</p><p className={styles.statLabel}>Всего кампаний</p></div>
        <div className={styles.statCard}><p className={styles.statNum}>{stats.done}</p><p className={styles.statLabel}>Завершено</p></div>
        <div className={styles.statCard}><p className={styles.statNum}>{stats.sent}</p><p className={styles.statLabel}>SMS отправлено</p></div>
      </div>
      {loading ? <div className={styles.empty}>Загрузка...</div>
      : campaigns.length === 0 ? <div className={styles.empty}>Рассылок пока нет. Создайте первую!</div>
      : <div className={styles.list}>{campaigns.map(c => {
          const sentCount = c.recipients.filter(r => r.status === 'sent').length;
          const failedCount = c.recipients.filter(r => r.status === 'failed').length;
          return (
            <div key={c._id} className={styles.card}>
              <div className={styles.cardTop}>
                <div><h3 className={styles.cardTitle}>{c.title}</h3><p className={styles.cardMsg}>{c.message}</p></div>
                <span className={`${styles.badge} ${styles[statusClass[c.status]]}`}>{statusIcon[c.status]} {statusLabel[c.status]}</span>
              </div>
              <div className={styles.cardMeta}>
                <span>{c.recipients.length} получателей</span>
                {c.status === 'done' && <><span className={styles.success}>✓ {sentCount} доставлено</span>{failedCount > 0 && <span className={styles.fail}>✗ {failedCount} ошибок</span>}</>}
                {c.sentAt && <span>{new Date(c.sentAt).toLocaleString('ru')}</span>}
              </div>
              <div className={styles.cardActions}>
                {c.status === 'draft' && <button className={styles.sendBtn} onClick={() => handleSend(c._id)} disabled={sending === c._id}><FiSend /> {sending === c._id ? 'Отправка...' : 'Отправить'}</button>}
                <button className={styles.deleteBtn} onClick={() => handleDelete(c._id)}><FiTrash2 /></button>
              </div>
            </div>
          );
        })}</div>}
    </div>
  );
};
EOF

cat > src/pages/CampaignsPage.module.css << 'EOF'
.header { display:flex;align-items:flex-start;justify-content:space-between;margin-bottom:24px; }
.title { font-size:26px;font-weight:700;color:#1a1a2e;margin:0; }
.subtitle { font-size:14px;color:#888;margin:4px 0 0; }
.addBtn { display:flex;align-items:center;gap:6px;padding:10px 20px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:10px;font-size:14px;font-weight:600;cursor:pointer;transition:opacity 0.2s; }
.addBtn:hover { opacity:0.85; }
.statsRow { display:grid;grid-template-columns:repeat(3,1fr);gap:16px;margin-bottom:24px; }
.statCard { background:#fff;border-radius:12px;padding:20px;text-align:center;box-shadow:0 2px 8px rgba(0,0,0,0.06); }
.statNum { font-size:32px;font-weight:700;color:#667eea;margin:0; }
.statLabel { font-size:13px;color:#888;margin:4px 0 0; }
.list { display:flex;flex-direction:column;gap:12px; }
.card { background:#fff;border-radius:12px;padding:20px;box-shadow:0 2px 8px rgba(0,0,0,0.06); }
.cardTop { display:flex;justify-content:space-between;align-items:flex-start;gap:16px;margin-bottom:12px; }
.cardTitle { font-size:16px;font-weight:600;color:#1a1a2e;margin:0 0 6px; }
.cardMsg { font-size:13px;color:#666;margin:0;line-height:1.5; }
.badge { display:flex;align-items:center;gap:5px;padding:5px 12px;border-radius:20px;font-size:12px;font-weight:600;white-space:nowrap;flex-shrink:0; }
.draft { background:#f0f0ff;color:#667eea; }
.sending { background:#fff7e6;color:#d97706; }
.done { background:#e8f8f0;color:#10b981; }
.cardMeta { display:flex;gap:16px;font-size:13px;color:#888;margin-bottom:14px;flex-wrap:wrap; }
.success { color:#10b981; }
.fail { color:#e53e3e; }
.cardActions { display:flex;gap:8px; }
.sendBtn { display:flex;align-items:center;gap:6px;padding:8px 16px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:8px;font-size:13px;font-weight:600;cursor:pointer;transition:opacity 0.2s; }
.sendBtn:disabled { opacity:0.7;cursor:not-allowed; }
.deleteBtn { padding:8px 12px;background:#fff0f0;color:#e53e3e;border:none;border-radius:8px;cursor:pointer;font-size:15px;transition:background 0.2s; }
.deleteBtn:hover { background:#ffe0e0; }
.empty { text-align:center;padding:60px 20px;color:#aaa;font-size:16px; }
EOF

cat > src/pages/ContactsPage.jsx << 'EOF'
import { useState, useEffect } from 'react';
import api from '../api/axios';
import toast from 'react-hot-toast';
import styles from './ContactsPage.module.css';
import { FiPlus, FiTrash2, FiEdit2, FiPhone, FiUser } from 'react-icons/fi';

const emptyForm = { name: '', phone: '', group: '' };

export const ContactsPage = () => {
  const [contacts, setContacts] = useState([]);
  const [loading, setLoading] = useState(true);
  const [showModal, setShowModal] = useState(false);
  const [form, setForm] = useState(emptyForm);
  const [editId, setEditId] = useState(null);
  const [saving, setSaving] = useState(false);
  const [search, setSearch] = useState('');

  const load = async () => {
    try { const { data } = await api.get('/contacts'); setContacts(data); }
    catch { toast.error('Не удалось загрузить контакты'); }
    finally { setLoading(false); }
  };
  useEffect(() => { load(); }, []);

  const openAdd = () => { setForm(emptyForm); setEditId(null); setShowModal(true); };
  const openEdit = c => { setForm({ name: c.name, phone: c.phone, group: c.group || '' }); setEditId(c._id); setShowModal(true); };

  const handleSave = async e => {
    e.preventDefault(); setSaving(true);
    try {
      if (editId) {
        const { data } = await api.put(`/contacts/${editId}`, form);
        setContacts(p => p.map(c => c._id === editId ? data : c));
        toast.success('Контакт обновлён');
      } else {
        const { data } = await api.post('/contacts', form);
        setContacts(p => [data, ...p]);
        toast.success('Контакт добавлен');
      }
      setShowModal(false);
    } catch (err) { toast.error(err.response?.data?.message || 'Ошибка сохранения'); }
    finally { setSaving(false); }
  };

  const handleDelete = async id => {
    if (!window.confirm('Удалить контакт?')) return;
    try { await api.delete(`/contacts/${id}`); setContacts(p => p.filter(c => c._id !== id)); toast.success('Удалено'); }
    catch { toast.error('Ошибка удаления'); }
  };

  const filtered = contacts.filter(c => c.name.toLowerCase().includes(search.toLowerCase()) || c.phone.includes(search));
  const groups = [...new Set(contacts.map(c => c.group).filter(Boolean))];

  return (
    <div>
      <div className={styles.header}>
        <div><h1 className={styles.title}>Контакты</h1><p className={styles.subtitle}>{contacts.length} контактов</p></div>
        <button className={styles.addBtn} onClick={openAdd}><FiPlus /> Добавить</button>
      </div>
      <input className={styles.search} placeholder="Поиск по имени или телефону..." value={search} onChange={e => setSearch(e.target.value)} />
      {loading ? <div className={styles.empty}>Загрузка...</div>
      : filtered.length === 0 ? <div className={styles.empty}>{search ? 'Ничего не найдено' : 'Контактов пока нет. Добавьте первый!'}</div>
      : <div className={styles.grid}>{filtered.map(c => (
          <div key={c._id} className={styles.card}>
            <div className={styles.cardAvatar}>{c.name[0].toUpperCase()}</div>
            <div className={styles.cardInfo}>
              <p className={styles.cardName}><FiUser /> {c.name}</p>
              <p className={styles.cardPhone}><FiPhone /> {c.phone}</p>
              {c.group && <span className={styles.tag}>{c.group}</span>}
            </div>
            <div className={styles.cardActions}>
              <button onClick={() => openEdit(c)} className={styles.iconBtn}><FiEdit2 /></button>
              <button onClick={() => handleDelete(c._id)} className={`${styles.iconBtn} ${styles.danger}`}><FiTrash2 /></button>
            </div>
          </div>
        ))}</div>}
      {showModal && (
        <div className={styles.overlay} onClick={() => setShowModal(false)}>
          <div className={styles.modal} onClick={e => e.stopPropagation()}>
            <h2>{editId ? 'Редактировать' : 'Добавить'} контакт</h2>
            <form onSubmit={handleSave}>
              <div className={styles.field}><label>Имя *</label><input value={form.name} onChange={e => setForm(p => ({ ...p, name: e.target.value }))} required /></div>
              <div className={styles.field}><label>Телефон *</label><input value={form.phone} onChange={e => setForm(p => ({ ...p, phone: e.target.value }))} required placeholder="+7 999 123 4567" /></div>
              <div className={styles.field}>
                <label>Группа</label>
                <input value={form.group} onChange={e => setForm(p => ({ ...p, group: e.target.value }))} placeholder="Например: VIP, Клиенты..." list="groups" />
                <datalist id="groups">{groups.map(g => <option key={g} value={g} />)}</datalist>
              </div>
              <div className={styles.modalBtns}>
                <button type="button" onClick={() => setShowModal(false)} className={styles.cancelBtn}>Отмена</button>
                <button type="submit" className={styles.saveBtn} disabled={saving}>{saving ? 'Сохранение...' : 'Сохранить'}</button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
};
EOF

cat > src/pages/ContactsPage.module.css << 'EOF'
.header { display:flex;align-items:flex-start;justify-content:space-between;margin-bottom:24px; }
.title { font-size:26px;font-weight:700;color:#1a1a2e;margin:0; }
.subtitle { font-size:14px;color:#888;margin:4px 0 0; }
.addBtn { display:flex;align-items:center;gap:6px;padding:10px 20px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:10px;font-size:14px;font-weight:600;cursor:pointer;transition:opacity 0.2s; }
.addBtn:hover { opacity:0.85; }
.search { width:100%;padding:12px 16px;border:2px solid #e8e8f0;border-radius:10px;font-size:14px;outline:none;margin-bottom:20px;box-sizing:border-box;transition:border-color 0.2s; }
.search:focus { border-color:#667eea; }
.grid { display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:12px; }
.card { background:#fff;border-radius:12px;padding:16px;display:flex;align-items:center;gap:14px;box-shadow:0 2px 8px rgba(0,0,0,0.06);transition:box-shadow 0.2s; }
.card:hover { box-shadow:0 4px 16px rgba(0,0,0,0.1); }
.cardAvatar { width:44px;height:44px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;font-weight:700;font-size:18px;display:flex;align-items:center;justify-content:center;flex-shrink:0; }
.cardInfo { flex:1;min-width:0; }
.cardName { display:flex;align-items:center;gap:6px;font-weight:600;color:#1a1a2e;margin:0 0 4px;font-size:14px; }
.cardPhone { display:flex;align-items:center;gap:6px;color:#666;margin:0;font-size:13px; }
.tag { display:inline-block;margin-top:6px;padding:2px 8px;background:#f0f0ff;color:#667eea;border-radius:20px;font-size:11px;font-weight:500; }
.cardActions { display:flex;gap:4px; }
.iconBtn { background:none;border:none;cursor:pointer;padding:6px;border-radius:8px;color:#aaa;font-size:16px;transition:all 0.2s; }
.iconBtn:hover { background:#f0f0ff;color:#667eea; }
.iconBtn.danger:hover { background:#fff0f0;color:#e53e3e; }
.empty { text-align:center;padding:60px 20px;color:#aaa;font-size:16px; }
.overlay { position:fixed;inset:0;background:rgba(0,0,0,0.5);backdrop-filter:blur(4px);display:flex;align-items:center;justify-content:center;z-index:100;padding:20px; }
.modal { background:#fff;border-radius:16px;padding:32px;width:100%;max-width:420px;box-shadow:0 20px 60px rgba(0,0,0,0.2); }
.modal h2 { font-size:20px;font-weight:700;margin:0 0 24px;color:#1a1a2e; }
.field { display:flex;flex-direction:column;gap:6px;margin-bottom:16px; }
.field label { font-size:13px;font-weight:500;color:#555; }
.field input { padding:10px 12px;border:2px solid #e8e8f0;border-radius:8px;font-size:14px;outline:none;transition:border-color 0.2s; }
.field input:focus { border-color:#667eea; }
.modalBtns { display:flex;gap:10px;margin-top:8px; }
.cancelBtn { flex:1;padding:11px;border:2px solid #e8e8f0;background:#fff;border-radius:10px;cursor:pointer;font-size:14px;font-weight:500;color:#555; }
.saveBtn { flex:1;padding:11px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:10px;font-size:14px;font-weight:600;cursor:pointer; }
.saveBtn:disabled { opacity:0.7;cursor:not-allowed; }
EOF

cat > src/pages/NewCampaignPage.jsx << 'EOF'
import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import api from '../api/axios';
import toast from 'react-hot-toast';
import styles from './NewCampaignPage.module.css';
import { FiArrowLeft, FiCheck } from 'react-icons/fi';

export const NewCampaignPage = () => {
  const navigate = useNavigate();
  const [contacts, setContacts] = useState([]);
  const [selected, setSelected] = useState([]);
  const [form, setForm] = useState({ title: '', message: '' });
  const [saving, setSaving] = useState(false);
  const [search, setSearch] = useState('');
  const [group, setGroup] = useState('');

  useEffect(() => { api.get('/contacts').then(r => setContacts(r.data)).catch(() => toast.error('Ошибка загрузки контактов')); }, []);

  const groups = ['', ...new Set(contacts.map(c => c.group).filter(Boolean))];
  const filtered = contacts.filter(c => {
    const matchSearch = c.name.toLowerCase().includes(search.toLowerCase()) || c.phone.includes(search);
    const matchGroup = !group || c.group === group;
    return matchSearch && matchGroup;
  });

  const toggle = id => setSelected(p => p.includes(id) ? p.filter(x => x !== id) : [...p, id]);
  const selectAll = () => setSelected(filtered.map(c => c._id));
  const clearAll = () => setSelected([]);

  const handleSubmit = async e => {
    e.preventDefault();
    if (!selected.length) { toast.error('Выберите хотя бы один контакт'); return; }
    setSaving(true);
    try { await api.post('/campaigns', { ...form, contactIds: selected }); toast.success('Рассылка создана!'); navigate('/'); }
    catch (err) { toast.error(err.response?.data?.message || 'Ошибка создания'); }
    finally { setSaving(false); }
  };

  const msgLen = form.message.length;
  const smsCount = Math.ceil(msgLen / 160) || 1;

  return (
    <div>
      <button className={styles.back} onClick={() => navigate('/')}><FiArrowLeft /> Назад</button>
      <h1 className={styles.title}>Новая рассылка</h1>
      <form onSubmit={handleSubmit} className={styles.grid}>
        <div className={styles.left}>
          <div className={styles.section}>
            <h2 className={styles.sectionTitle}>Параметры рассылки</h2>
            <div className={styles.field}><label>Название кампании *</label><input value={form.title} onChange={e => setForm(p => ({ ...p, title: e.target.value }))} required placeholder="Например: Акция июня" /></div>
            <div className={styles.field}>
              <label>Текст сообщения *</label>
              <textarea value={form.message} onChange={e => setForm(p => ({ ...p, message: e.target.value }))} required rows={5} placeholder="Введите текст SMS..." />
              <div className={styles.msgMeta}><span>{msgLen} символов</span><span>{smsCount} SMS</span></div>
            </div>
          </div>
          <div className={styles.preview}>
            <h3 className={styles.previewTitle}>Предпросмотр SMS</h3>
            <div className={styles.phone}>
              <div className={styles.bubble}>{form.message || <span className={styles.placeholder}>Текст появится здесь...</span>}</div>
            </div>
          </div>
        </div>
        <div className={styles.right}>
          <div className={styles.section}>
            <div className={styles.sectionHeader}>
              <h2 className={styles.sectionTitle}>Получатели</h2>
              <span className={styles.selectedCount}>{selected.length} выбрано</span>
            </div>
            <div className={styles.filters}>
              <input className={styles.searchInput} placeholder="Поиск..." value={search} onChange={e => setSearch(e.target.value)} />
              <select value={group} onChange={e => setGroup(e.target.value)} className={styles.groupSelect}>
                {groups.map(g => <option key={g} value={g}>{g || 'Все группы'}</option>)}
              </select>
            </div>
            <div className={styles.bulkBtns}>
              <button type="button" onClick={selectAll} className={styles.bulkBtn}>Выбрать все</button>
              <button type="button" onClick={clearAll} className={styles.bulkBtn}>Снять всё</button>
            </div>
            <div className={styles.contactList}>
              {contacts.length === 0 ? <p className={styles.noContacts}>Контактов нет. <a href="/contacts">Добавить</a></p>
              : filtered.length === 0 ? <p className={styles.noContacts}>Ничего не найдено</p>
              : filtered.map(c => (
                <label key={c._id} className={`${styles.contactRow} ${selected.includes(c._id) ? styles.checked : ''}`}>
                  <input type="checkbox" checked={selected.includes(c._id)} onChange={() => toggle(c._id)} className={styles.checkbox} />
                  <div className={styles.contactAvatar}>{c.name[0].toUpperCase()}</div>
                  <div className={styles.contactInfo}><p className={styles.contactName}>{c.name}</p><p className={styles.contactPhone}>{c.phone}</p></div>
                  {selected.includes(c._id) && <FiCheck className={styles.checkIcon} />}
                </label>
              ))}
            </div>
          </div>
        </div>
        <div className={styles.footer}>
          <button type="button" onClick={() => navigate('/')} className={styles.cancelBtn}>Отмена</button>
          <button type="submit" className={styles.submitBtn} disabled={saving}>{saving ? 'Создание...' : `Создать рассылку (${selected.length} контактов)`}</button>
        </div>
      </form>
    </div>
  );
};
EOF

cat > src/pages/NewCampaignPage.module.css << 'EOF'
.back { display:inline-flex;align-items:center;gap:6px;background:none;border:none;color:#667eea;font-size:14px;cursor:pointer;padding:0;margin-bottom:16px; }
.back:hover { text-decoration:underline; }
.title { font-size:26px;font-weight:700;color:#1a1a2e;margin:0 0 24px; }
.grid { display:grid;grid-template-columns:1fr 1fr;grid-template-rows:auto auto;gap:20px; }
.left { display:flex;flex-direction:column;gap:20px; }
.section { background:#fff;border-radius:12px;padding:24px;box-shadow:0 2px 8px rgba(0,0,0,0.06); }
.sectionHeader { display:flex;justify-content:space-between;align-items:center;margin-bottom:16px; }
.sectionTitle { font-size:16px;font-weight:700;color:#1a1a2e;margin:0 0 16px; }
.sectionHeader .sectionTitle { margin:0; }
.selectedCount { background:#f0f0ff;color:#667eea;padding:3px 10px;border-radius:20px;font-size:12px;font-weight:600; }
.field { display:flex;flex-direction:column;gap:6px;margin-bottom:16px; }
.field:last-child { margin-bottom:0; }
.field label { font-size:13px;font-weight:500;color:#555; }
.field input,.field textarea { padding:10px 12px;border:2px solid #e8e8f0;border-radius:8px;font-size:14px;outline:none;transition:border-color 0.2s;resize:vertical;font-family:inherit; }
.field input:focus,.field textarea:focus { border-color:#667eea; }
.msgMeta { display:flex;justify-content:space-between;font-size:12px;color:#aaa;margin-top:4px; }
.preview { background:#fff;border-radius:12px;padding:24px;box-shadow:0 2px 8px rgba(0,0,0,0.06); }
.previewTitle { font-size:14px;font-weight:600;color:#555;margin:0 0 16px; }
.phone { background:#f0f0f5;border-radius:16px;padding:20px;min-height:80px;display:flex;align-items:flex-end; }
.bubble { background:#667eea;color:#fff;padding:10px 14px;border-radius:16px 16px 4px 16px;font-size:14px;line-height:1.5;max-width:80%;white-space:pre-wrap;word-break:break-word; }
.placeholder { opacity:0.7;font-style:italic; }
.filters { display:flex;gap:8px;margin-bottom:10px; }
.searchInput { flex:1;padding:8px 12px;border:2px solid #e8e8f0;border-radius:8px;font-size:13px;outline:none; }
.searchInput:focus { border-color:#667eea; }
.groupSelect { padding:8px 10px;border:2px solid #e8e8f0;border-radius:8px;font-size:13px;outline:none;cursor:pointer; }
.bulkBtns { display:flex;gap:8px;margin-bottom:12px; }
.bulkBtn { padding:5px 12px;background:#f0f0ff;color:#667eea;border:none;border-radius:6px;font-size:12px;cursor:pointer;transition:background 0.2s; }
.bulkBtn:hover { background:#e0e0ff; }
.contactList { max-height:400px;overflow-y:auto;display:flex;flex-direction:column;gap:6px; }
.contactRow { display:flex;align-items:center;gap:10px;padding:10px 12px;border-radius:8px;cursor:pointer;border:2px solid transparent;transition:all 0.15s;background:#f9f9fb; }
.contactRow:hover { background:#f0f0ff; }
.contactRow.checked { border-color:#667eea;background:#f0f0ff; }
.checkbox { display:none; }
.contactAvatar { width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;font-weight:700;font-size:13px;display:flex;align-items:center;justify-content:center;flex-shrink:0; }
.contactInfo { flex:1; }
.contactName { font-size:13px;font-weight:600;color:#1a1a2e;margin:0; }
.contactPhone { font-size:12px;color:#888;margin:2px 0 0; }
.checkIcon { color:#667eea;font-size:16px; }
.noContacts { text-align:center;color:#aaa;padding:20px;font-size:14px; }
.noContacts a { color:#667eea; }
.footer { grid-column:1/-1;display:flex;justify-content:flex-end;gap:12px; }
.cancelBtn { padding:12px 24px;border:2px solid #e8e8f0;background:#fff;border-radius:10px;cursor:pointer;font-size:14px;font-weight:500;color:#555; }
.submitBtn { padding:12px 28px;background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;border:none;border-radius:10px;font-size:14px;font-weight:600;cursor:pointer;transition:opacity 0.2s; }
.submitBtn:disabled { opacity:0.7;cursor:not-allowed; }
EOF

echo "✅ Все файлы созданы!"
