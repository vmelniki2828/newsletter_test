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
