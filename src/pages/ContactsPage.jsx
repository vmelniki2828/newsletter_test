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
