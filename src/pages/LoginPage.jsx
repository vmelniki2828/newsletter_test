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
