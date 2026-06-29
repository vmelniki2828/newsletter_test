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
