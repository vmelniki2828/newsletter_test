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
