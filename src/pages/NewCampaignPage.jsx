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
