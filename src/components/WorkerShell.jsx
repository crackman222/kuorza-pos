import { useEffect, useState } from 'react'
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'
import { logout } from '../api'
import { initials } from '../lib/format'
import { useAuth } from '../context/useAuth'
import { useTheme } from '../context/useTheme'
import { useLanguage } from '../context/useLanguage'
import { LanguageToggle } from './LanguageToggle'
import { Icon } from './Icon'

// The phone shell for role='staff' — the people on the floor, who work off a
// handset rather than the counter machine. Same routes and same pages as the
// desk shell (AppShell); what changes is the chrome: no sidebar, no
// hamburger, and a thumb-reachable bottom tab bar instead.
//
// Styling follows `design/Worker View Standalone.html` — see the Worker UI
// section of App.css for what was and wasn't taken from it.
//
// Only the two destinations a worker starts from get a tab. Detail Treatment
// and Struk are reached by tapping a ticket, exactly as on the desk shell, so
// they stay out of the nav — see the comment on the routes in App.jsx.
const WORKER_NAV = [
  {
    to: '/',
    label: 'Antrian',
    title: 'Antrian Kerja',
    end: true,
    icon: 'queue',
  },
  {
    to: '/transaksi-baru',
    label: 'Transaksi',
    title: 'Transaksi Baru',
    end: false,
    icon: 'plus',
  },
]

// The mockup names the screen in its header. Detail and Struk have no tab, so
// they fall through to a label of their own rather than inheriting 'Antrian'.
function screenTitle(pathname) {
  if (pathname.startsWith('/treatment/')) return 'Detail Transaksi'
  if (pathname.startsWith('/struk/')) return 'Struk'
  const tab = WORKER_NAV.find((item) => (item.end ? pathname === item.to : pathname.startsWith(item.to)))
  return tab ? tab.title : 'Kuorza'
}

export function WorkerShell() {
  const { profile, setProfile } = useAuth()
  const { theme, toggleTheme } = useTheme()
  const { t } = useLanguage()
  const navigate = useNavigate()
  const { pathname } = useLocation()
  const [menuOpen, setMenuOpen] = useState(false)

  useEffect(() => {
    if (!menuOpen) return
    function handleKeyDown(e) {
      if (e.key === 'Escape') setMenuOpen(false)
    }
    window.addEventListener('keydown', handleKeyDown)
    return () => window.removeEventListener('keydown', handleKeyDown)
  }, [menuOpen])

  async function handleLogout() {
    await logout()
    setProfile(null)
    navigate('/login', { replace: true })
  }

  return (
    // `worker-ui` is the style namespace for the whole phone treatment: the
    // shared pages underneath are restyled through it rather than forked, so
    // Antrian/Detail/Struk stay single components. See App.css.
    <div className="worker-ui worker-shell">
      <header className="worker-topbar">
        <div className="worker-topbar-left">
          <img src="/favicon.png" alt="" className="app-sidebar-brand-mark" />
          <span className="worker-topbar-title">{t(screenTitle(pathname))}</span>
        </div>
        <div className="worker-topbar-right">
          <LanguageToggle className="language-toggle-compact" />
          <button
            type="button"
            className="theme-toggle-btn"
            onClick={toggleTheme}
            title={theme === 'dark' ? t('Mode Terang') : t('Mode Gelap')}
            aria-label={theme === 'dark' ? t('Aktifkan mode terang') : t('Aktifkan mode gelap')}
          >
            <Icon name={theme === 'dark' ? 'sun' : 'moon'} />
          </button>
          {profile && (
            // Opens the account menu. It used to sign out on a single tap,
            // which was easy to hit by accident mid-job.
            <button
              type="button"
              className="worker-avatar"
              onClick={() => setMenuOpen((open) => !open)}
              aria-expanded={menuOpen}
              aria-label={t('Menu akun {name}', { name: profile.full_name })}
            >
              {initials(profile.full_name)}
            </button>
          )}
        </div>
      </header>

      {menuOpen && profile && (
        <div className="worker-menu-backdrop" onClick={() => setMenuOpen(false)}>
          <div className="worker-menu" onClick={(e) => e.stopPropagation()}>
            <span className="worker-menu-name">{profile.full_name}</span>
            <button type="button" className="worker-menu-item worker-menu-logout" onClick={handleLogout}>
              <Icon name="logout" />
              {t('Keluar')}
            </button>
          </div>
        </div>
      )}

      <main className="worker-content">
        <Outlet />
      </main>

      <nav className="worker-tabbar">
        {WORKER_NAV.map((item) => (
          <NavLink
            key={item.to}
            to={item.to}
            end={item.end}
            className={({ isActive }) => `worker-tab ${isActive ? 'active' : ''}`}
          >
            <span className="worker-tab-icon">
              <Icon name={item.icon} />
            </span>
            <span className="worker-tab-label">{t(item.label)}</span>
          </NavLink>
        ))}
      </nav>
    </div>
  )
}
